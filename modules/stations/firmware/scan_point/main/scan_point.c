// HorseBenchSuite scan point (ESP32, ESP-IDF 5.x), slice 6.2.
//
// Loop: scan a badge (barcode/QR scanner on UART1, one code per line), scan the work order, press
// Start or Stop; the device sends one stations_scan call and shows the answer (message, then
// warnings) with a green (ok) or red (anything else) light. Nothing else: the device key can only
// add scan records (modules/stations/SPEC.md).
//
// The device key is set once over the USB serial console:   key hbs_st_...
// and kept in flash (NVS), never printed back. "key clear" removes it.
// Wi-Fi, the API address and the public anon key come from menuconfig (Kconfig.projbuild).
//
// The screen in 6.2 is the serial console plus the two lights; a small display driver comes with
// the hardware choice. show_line() is the one place to change.
#include <stdio.h>
#include <string.h>
#include <time.h>

#include "driver/gpio.h"
#include "driver/uart.h"
#include "esp_crt_bundle.h"
#include "esp_event.h"
#include "esp_http_client.h"
#include "esp_log.h"
#include "esp_netif.h"
#include "esp_netif_sntp.h"
#include "esp_wifi.h"
#include "freertos/FreeRTOS.h"
#include "freertos/event_groups.h"
#include "freertos/task.h"
#include "nvs.h"
#include "nvs_flash.h"
#include "scan_logic.h"

static const char *TAG = "scan_point";

#define SCANNER_UART UART_NUM_1
#define CONSOLE_UART UART_NUM_0
#define KEY_MAX 96
#define ANSWER_MAX 1024

static char device_key[KEY_MAX];
static EventGroupHandle_t wifi_events;
#define WIFI_UP BIT0

static void show_line(const char *line) { printf("SCREEN> %s\n", line); }

static void light(bool ok) {
  gpio_set_level(CONFIG_HBS_LED_OK_GPIO, ok ? 1 : 0);
  gpio_set_level(CONFIG_HBS_LED_BAD_GPIO, ok ? 0 : 1);
}

static void lights_off(void) {
  gpio_set_level(CONFIG_HBS_LED_OK_GPIO, 0);
  gpio_set_level(CONFIG_HBS_LED_BAD_GPIO, 0);
}

// ---- the device key, in NVS ----------------------------------------------------------------

static void key_load(void) {
  nvs_handle_t h;
  size_t n = sizeof device_key;
  device_key[0] = '\0';
  if (nvs_open("hbs", NVS_READONLY, &h) == ESP_OK) {
    if (nvs_get_str(h, "device_key", device_key, &n) != ESP_OK) device_key[0] = '\0';
    nvs_close(h);
  }
}

static void key_save(const char *k) {
  nvs_handle_t h;
  if (nvs_open("hbs", NVS_READWRITE, &h) != ESP_OK) return;
  if (k[0]) nvs_set_str(h, "device_key", k);
  else nvs_erase_key(h, "device_key");
  nvs_commit(h);
  nvs_close(h);
  snprintf(device_key, sizeof device_key, "%s", k);
}

// Reads console lines; "key <value>" sets the key, "key clear" removes it. Never echoes the key.
static void console_task(void *arg) {
  char line[KEY_MAX + 8];
  size_t len = 0;
  for (;;) {
    uint8_t c;
    if (uart_read_bytes(CONSOLE_UART, &c, 1, portMAX_DELAY) != 1) continue;
    if (c != '\n' && c != '\r') {
      if (len < sizeof line - 1) line[len++] = (char)c;
      continue;
    }
    line[len] = '\0';
    len = 0;
    if (strncmp(line, "key ", 4) == 0) {
      const char *k = line + 4;
      if (strcmp(k, "clear") == 0) {
        key_save("");
        show_line("Key removed. Set a key: key <value>");
      } else if (strncmp(k, "hbs_st_", 7) == 0 && strlen(k) < KEY_MAX) {
        key_save(k);
        show_line("Key saved.");
      } else {
        show_line("That isn't a station key. It starts with hbs_st_.");
      }
    }
  }
}

// ---- Wi-Fi and the clock -------------------------------------------------------------------

static void on_wifi(void *arg, esp_event_base_t base, int32_t id, void *data) {
  if (base == WIFI_EVENT && (id == WIFI_EVENT_STA_START || id == WIFI_EVENT_STA_DISCONNECTED)) {
    xEventGroupClearBits(wifi_events, WIFI_UP);
    esp_wifi_connect();
  } else if (base == IP_EVENT && id == IP_EVENT_STA_GOT_IP) {
    xEventGroupSetBits(wifi_events, WIFI_UP);
  }
}

static void wifi_start(void) {
  wifi_events = xEventGroupCreate();
  ESP_ERROR_CHECK(esp_netif_init());
  ESP_ERROR_CHECK(esp_event_loop_create_default());
  esp_netif_create_default_wifi_sta();
  wifi_init_config_t cfg = WIFI_INIT_CONFIG_DEFAULT();
  ESP_ERROR_CHECK(esp_wifi_init(&cfg));
  ESP_ERROR_CHECK(esp_event_handler_register(WIFI_EVENT, ESP_EVENT_ANY_ID, on_wifi, NULL));
  ESP_ERROR_CHECK(esp_event_handler_register(IP_EVENT, IP_EVENT_STA_GOT_IP, on_wifi, NULL));
  wifi_config_t wc = {0};
  snprintf((char *)wc.sta.ssid, sizeof wc.sta.ssid, "%s", CONFIG_HBS_WIFI_SSID);
  snprintf((char *)wc.sta.password, sizeof wc.sta.password, "%s", CONFIG_HBS_WIFI_PASSWORD);
  ESP_ERROR_CHECK(esp_wifi_set_mode(WIFI_MODE_STA));
  ESP_ERROR_CHECK(esp_wifi_set_config(WIFI_IF_STA, &wc));
  ESP_ERROR_CHECK(esp_wifi_start());
  esp_sntp_config_t sc = ESP_NETIF_SNTP_DEFAULT_CONFIG("pool.ntp.org");
  esp_netif_sntp_init(&sc);
}

static void now_iso(char *out, size_t n) {
  time_t t = time(NULL);
  struct tm tm;
  gmtime_r(&t, &tm);
  strftime(out, n, "%Y-%m-%dT%H:%M:%SZ", &tm);
}

// ---- one scan ------------------------------------------------------------------------------

typedef struct {
  char buf[ANSWER_MAX];
  int len;
} answer_buf_t;

static esp_err_t on_http(esp_http_client_event_t *e) {
  answer_buf_t *b = (answer_buf_t *)e->user_data;
  if (e->event_id == HTTP_EVENT_ON_DATA && b->len + e->data_len < ANSWER_MAX) {
    memcpy(b->buf + b->len, e->data, e->data_len);
    b->len += e->data_len;
    b->buf[b->len] = '\0';
  }
  return ESP_OK;
}

static void send_scan(const scan_state_t *s, scan_answer_t *a) {
  char body[512], when[32];
  now_iso(when, sizeof when);
  if (scan_body(s, device_key, when, body, sizeof body) < 0) {
    scan_read_answer(0, NULL, a);
    return;
  }
  answer_buf_t b = {.len = 0};
  b.buf[0] = '\0';
  esp_http_client_config_t cfg = {
      .url = CONFIG_HBS_API_URL "/rest/v1/rpc/stations_scan",
      .method = HTTP_METHOD_POST,
      .timeout_ms = 10000,
      .event_handler = on_http,
      .user_data = &b,
      // https: check the server's certificate against ESP-IDF's bundle of public roots (audit E5).
      // Plain http (the simulator, a shop's own test network) doesn't use it.
      .crt_bundle_attach = esp_crt_bundle_attach,
  };
  esp_http_client_handle_t c = esp_http_client_init(&cfg);
  esp_http_client_set_header(c, "apikey", CONFIG_HBS_ANON_KEY);
  esp_http_client_set_header(c, "Content-Type", "application/json");
  esp_http_client_set_post_field(c, body, strlen(body));
  int status = 0;
  if (esp_http_client_perform(c) == ESP_OK) status = esp_http_client_get_status_code(c);
  esp_http_client_cleanup(c);
  scan_read_answer(status, status ? b.buf : NULL, a);
}

// ---- the scanner and the buttons -----------------------------------------------------------

static bool button_down(int gpio) { return gpio_get_level(gpio) == 0; }  // pulled up, to ground

static void scan_task(void *arg) {
  scan_state_t s;
  scan_reset(&s);
  char code[SCAN_FIELD_MAX];
  size_t len = 0;
  show_line(scan_prompt(&s));
  for (;;) {
    if (!device_key[0]) {
      show_line("No key yet. Ask the office for this station's key.");
      vTaskDelay(pdMS_TO_TICKS(5000));
      continue;
    }
    uint8_t c;
    while (uart_read_bytes(SCANNER_UART, &c, 1, pdMS_TO_TICKS(20)) == 1) {
      if (c == '\n' || c == '\r') {
        code[len] = '\0';
        len = 0;
        if (scan_on_code(&s, code)) {
          lights_off();
          show_line(scan_prompt(&s));
        }
      } else if (len < sizeof code - 1) {
        code[len++] = (char)c;
      }
    }
    bool start = button_down(CONFIG_HBS_START_GPIO), stop = button_down(CONFIG_HBS_STOP_GPIO);
    if ((start || stop) && scan_on_button(&s, start)) {
      show_line(scan_prompt(&s));
      scan_answer_t a;
      if (xEventGroupGetBits(wifi_events) & WIFI_UP) send_scan(&s, &a);
      else scan_read_answer(0, NULL, &a);
      light(a.ok);
      for (int i = 0; i < a.line_count; i++) show_line(a.lines[i]);
      s.step = STEP_SHOW_ANSWER;
      vTaskDelay(pdMS_TO_TICKS(400));  // one press, one scan
    }
  }
}

void app_main(void) {
  esp_err_t err = nvs_flash_init();
  if (err == ESP_ERR_NVS_NO_FREE_PAGES || err == ESP_ERR_NVS_NEW_VERSION_FOUND) {
    ESP_ERROR_CHECK(nvs_flash_erase());
    err = nvs_flash_init();
  }
  ESP_ERROR_CHECK(err);
  key_load();

  gpio_config_t leds = {.pin_bit_mask = (1ULL << CONFIG_HBS_LED_OK_GPIO) | (1ULL << CONFIG_HBS_LED_BAD_GPIO),
                        .mode = GPIO_MODE_OUTPUT};
  gpio_config(&leds);
  gpio_config_t buttons = {.pin_bit_mask = (1ULL << CONFIG_HBS_START_GPIO) | (1ULL << CONFIG_HBS_STOP_GPIO),
                           .mode = GPIO_MODE_INPUT,
                           .pull_up_en = GPIO_PULLUP_ENABLE};
  gpio_config(&buttons);
  lights_off();

  uart_config_t uc = {.baud_rate = CONFIG_HBS_SCANNER_BAUD,
                      .data_bits = UART_DATA_8_BITS,
                      .parity = UART_PARITY_DISABLE,
                      .stop_bits = UART_STOP_BITS_1,
                      .flow_ctrl = UART_HW_FLOWCTRL_DISABLE};
  ESP_ERROR_CHECK(uart_driver_install(SCANNER_UART, 512, 0, 0, NULL, 0));
  ESP_ERROR_CHECK(uart_param_config(SCANNER_UART, &uc));
  ESP_ERROR_CHECK(uart_set_pin(SCANNER_UART, UART_PIN_NO_CHANGE, CONFIG_HBS_SCANNER_RX_GPIO,
                               UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE));
  ESP_ERROR_CHECK(uart_driver_install(CONSOLE_UART, 256, 0, 0, NULL, 0));

  ESP_LOGI(TAG, "scan point starting; key %s", device_key[0] ? "set" : "not set");
  wifi_start();
  xTaskCreate(console_task, "console", 3072, NULL, 4, NULL);
  xTaskCreate(scan_task, "scan", 8192, NULL, 5, NULL);
}

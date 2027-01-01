// See scan_logic.h. Uses cJSON (ESP-IDF's "json" component) so codes are escaped properly.
#include "scan_logic.h"

#include <stdio.h>
#include <string.h>

#include "cJSON.h"

static void copy_trimmed(char *dst, size_t n, const char *src) {
  while (*src == ' ' || *src == '\t') src++;
  size_t len = strlen(src);
  while (len > 0 && (src[len - 1] == ' ' || src[len - 1] == '\r' || src[len - 1] == '\n' ||
                     src[len - 1] == '\t'))
    len--;
  if (len >= n) len = n - 1;
  memcpy(dst, src, len);
  dst[len] = '\0';
}

void scan_reset(scan_state_t *s) {
  memset(s, 0, sizeof(*s));
  s->step = STEP_WAIT_BADGE;
}

bool scan_on_code(scan_state_t *s, const char *code) {
  char c[SCAN_FIELD_MAX];
  copy_trimmed(c, sizeof c, code);
  if (c[0] == '\0') return false;
  if (s->step == STEP_WAIT_BADGE || s->step == STEP_SHOW_ANSWER) {
    scan_reset(s);
    strcpy(s->badge, c);
    s->step = STEP_WAIT_WORK_ORDER;
    return true;
  }
  if (s->step == STEP_WAIT_WORK_ORDER) {
    strcpy(s->work_order, c);
    s->step = STEP_WAIT_ACTION;
    return true;
  }
  return false;
}

bool scan_on_button(scan_state_t *s, bool start) {
  if (s->step != STEP_WAIT_ACTION) return false;
  strcpy(s->action, start ? "start" : "stop");
  s->step = STEP_SENDING;
  return true;
}

const char *scan_prompt(const scan_state_t *s) {
  switch (s->step) {
    case STEP_WAIT_BADGE: return "Scan your badge";
    case STEP_WAIT_WORK_ORDER: return "Scan the work order";
    case STEP_WAIT_ACTION: return "Press Start or Stop";
    case STEP_SENDING: return "Sending...";
    default: return "";
  }
}

int scan_body(const scan_state_t *s, const char *device_key, const char *scanned_at_iso,
              char *out, size_t out_size) {
  cJSON *o = cJSON_CreateObject();
  if (!o) return -1;
  cJSON_AddStringToObject(o, "key", device_key);
  cJSON_AddStringToObject(o, "badge", s->badge);
  cJSON_AddStringToObject(o, "work_order", s->work_order);
  cJSON_AddStringToObject(o, "action", s->action);
  cJSON_AddStringToObject(o, "scanned_at", scanned_at_iso);
  bool fits = cJSON_PrintPreallocated(o, out, (int)out_size, false);
  cJSON_Delete(o);
  return fits ? (int)strlen(out) : -1;
}

static void add_line(scan_answer_t *a, const char *text) {
  if (!text || a->line_count >= SCAN_LINES_MAX) return;
  snprintf(a->lines[a->line_count++], SCAN_LINE_MAX, "%s", text);
}

void scan_read_answer(int http_status, const char *json, scan_answer_t *a) {
  memset(a, 0, sizeof(*a));
  strcpy(a->result, "error");
  cJSON *j = json ? cJSON_Parse(json) : NULL;
  if (!j || !cJSON_IsObject(j)) {
    add_line(a, SCAN_NO_ANSWER);
    cJSON_Delete(j);
    return;
  }
  cJSON *result = cJSON_GetObjectItemCaseSensitive(j, "result");
  cJSON *message = cJSON_GetObjectItemCaseSensitive(j, "message");
  if (http_status != 200 || !cJSON_IsString(result)) {
    // A refused call: show its words, never "OK".
    add_line(a, cJSON_IsString(message) ? message->valuestring : SCAN_NO_ANSWER);
    cJSON_Delete(j);
    return;
  }
  snprintf(a->result, sizeof a->result, "%s", result->valuestring);
  a->ok = strcmp(a->result, "ok") == 0;
  add_line(a, cJSON_IsString(message) ? message->valuestring : (a->ok ? "OK" : SCAN_NO_ANSWER));
  cJSON *w;
  cJSON_ArrayForEach(w, cJSON_GetObjectItemCaseSensitive(j, "warnings")) {
    if (cJSON_IsString(w)) add_line(a, w->valuestring);
  }
  cJSON_Delete(j);
}

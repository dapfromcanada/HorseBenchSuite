// Scan-point logic with no hardware in it (slice 6.2): the scan steps, the request body and the
// answer. scan_point.c wires it to Wi-Fi, the scanner, the buttons and the screen. The simulator
// (../../sim/sim.py) makes the same request and reads the same answer.
#pragma once

#include <stdbool.h>
#include <stddef.h>

#define SCAN_FIELD_MAX 48
#define SCAN_LINES_MAX 4
#define SCAN_LINE_MAX 96

typedef enum {
  STEP_WAIT_BADGE = 0,   // "Scan your badge"
  STEP_WAIT_WORK_ORDER,  // "Scan the work order"
  STEP_WAIT_ACTION,      // "Press Start or Stop"
  STEP_SENDING,
  STEP_SHOW_ANSWER
} scan_step_t;

typedef struct {
  scan_step_t step;
  char badge[SCAN_FIELD_MAX];
  char work_order[SCAN_FIELD_MAX];
  char action[8];        // "start" or "stop"
} scan_state_t;

typedef struct {
  bool ok;                                   // result == "ok"
  char result[24];
  char lines[SCAN_LINES_MAX][SCAN_LINE_MAX];  // message, then warnings
  int line_count;
} scan_answer_t;

// The words shown when the answer can't be read. Same text as NO_ANSWER in sim.py.
#define SCAN_NO_ANSWER "No answer from the office. Try again."

void scan_reset(scan_state_t *s);
// A line from the scanner. Returns true when it was taken (badge, then work order).
bool scan_on_code(scan_state_t *s, const char *code);
// A button. Returns true when the scan is ready to send.
bool scan_on_button(scan_state_t *s, bool start);
// The prompt for the current step.
const char *scan_prompt(const scan_state_t *s);
// Writes the JSON body for stations_scan into out. Returns its length, or -1 if it doesn't fit.
int scan_body(const scan_state_t *s, const char *device_key, const char *scanned_at_iso,
              char *out, size_t out_size);
// Reads the JSON answer (or a refused call) into a. Never sets ok unless result is "ok".
void scan_read_answer(int http_status, const char *json, scan_answer_t *a);

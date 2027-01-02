# modules/stations/firmware

The ESP32 scan point (C, ESP-IDF 5.x) and its simulator. Slice 6.2. A Linux kiosk tablet needs no
firmware: it opens the web app at `/kiosk` (see "Kiosk" below).

| Path | What it is |
| --- | --- |
| `scan_point/` | the ESP-IDF project: `main/scan_point.c` (Wi-Fi, scanner, buttons, lights, the one HTTP call), `main/scan_logic.c` (the scan steps, the request body, reading the answer; no hardware) |
| `sim/sim.py` | the simulator: makes the same HTTP call and shows the same lines |
| `sim/test_sim.py` | the simulator against the local stack (run by `run_all` through `tests/test_firmware_sim.py`) |
| `build_check.py` | compiles the firmware in the ESP-IDF container if the image is on the machine; otherwise "skipped" with the reason |

## What a scan point does

1. Scan a badge (barcode or QR scanner on UART1, one code per line).
2. Scan the work order: `<job number>-<work order number>`, for example `1352-2` (a bare job number means work order 1).
3. Press Start or Stop.
4. It sends one call and shows the answer's message and each warning; green light only for OK.

The call (the only thing a device key can do):

```
POST <API address>/rest/v1/rpc/stations_scan
apikey: <the project's public anon key>
Content-Type: application/json
{"key": "<device key>", "badge": "GR0003", "work_order": "1352-2", "action": "start", "scanned_at": "2026-12-31T14:05:00Z"}
```

Answers: `ok` (with warnings: missing certification, not on the crew, the station's clock off by more
than 5 minutes, or over a day and replaced by the office's time),
`unknown_badge`, `unknown_work_order`, `not_allowed` (done or cancelled work order, turned-off person),
`bad_key` ("This station's key isn't working. Ask the office."), `off`, `too_many` (over 30 a minute).

## The API address: https

Use https for a real scan point. The firmware checks the server's certificate against ESP-IDF's
bundle of public root certificates (`esp_crt_bundle_attach`, `CONFIG_MBEDTLS_CERTIFICATE_BUNDLE` in
`scan_point/sdkconfig.defaults`). Plain http is for the simulator and a shop's own test network only:
over http the device key and every badge code cross the Wi-Fi unencrypted. The default address in
menuconfig (`http://192.168.1.10:54321`) is a test address. Not compiled on this machine (no ESP-IDF
image here), so the bundle setting is checked by reading the source (`tests/firmware.test.ts`).

## Flash a scan point and set its key

1. Install ESP-IDF 5.3 (or use the container: `docker run --rm -it -v ${PWD}:/project -w /project espressif/idf:v5.3`).
2. In `scan_point/`: `idf.py set-target esp32`, then `idf.py menuconfig` → "HorseBenchSuite scan point":
   Wi-Fi name and password, the API address, the project's **public anon key**, and the GPIO pins
   (scanner RX 16, Start 25, Stop 26, green light 32, red light 33 by default).
3. `idf.py -p COM5 flash monitor` (your port).
4. In the office: Stations → the station → **Make key**. The key is shown once; copy it.
5. In the serial monitor type `key hbs_st_...` and Enter. The device answers "Key saved." It keeps
   the key in flash and never prints it back. `key clear` removes it.
6. Scan a badge and a work order and press Start: the screen line shows "Started: ...".

A lost or stolen device: Stations → the station → **Revoke key**. It stops at once ("This station's
key isn't working. Ask the office."), and each refused try is counted on the key.

## Kiosk

A tablet in kiosk mode opens `/kiosk`, enters the station's key once (kept on that tablet only) and
then works like a scan point. Same call, same answers. "Forget key" clears the tablet.

## Tests

- `python modules/stations/firmware/sim/test_sim.py` (local stack running, migrated and seeded).
- `python modules/stations/firmware/build_check.py --json`: `pass`, or `skipped` with the reason.

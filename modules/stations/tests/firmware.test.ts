// The scan-point firmware checks the server's certificate over https (audit E5, 2027-01-01).
// The firmware isn't compiled on this machine (no ESP-IDF image), so these read its source.
// Run: node --test modules/stations/tests/firmware.test.ts
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const fw = join(dirname(fileURLToPath(import.meta.url)), "..", "firmware");
const read = (p: string) => readFileSync(join(fw, p), "utf8");

test("the HTTP call is given ESP-IDF's certificate bundle", () => {
  const c = read("scan_point/main/scan_point.c");
  assert.ok(c.includes('#include "esp_crt_bundle.h"'), "includes esp_crt_bundle.h");
  assert.ok(c.includes(".crt_bundle_attach = esp_crt_bundle_attach,"), "the client config attaches the bundle");
  assert.ok(/REQUIRES[^)]*\bmbedtls\b/.test(read("scan_point/main/CMakeLists.txt")), "the component requires mbedtls");
  assert.ok(read("scan_point/sdkconfig.defaults").includes("CONFIG_MBEDTLS_CERTIFICATE_BUNDLE=y"), "the bundle is on");
});

test("the README says plain http is for the simulator and a shop's own test network only", () => {
  const r = read("README.md");
  assert.ok(r.includes("Use https for a real scan point."), "https for a real one");
  assert.ok(r.includes("Plain http is for the simulator and a shop's own test network only"), "http only for tests");
});

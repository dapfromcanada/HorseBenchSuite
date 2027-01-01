import { expect, test } from "@playwright/test";
import { manualsPorts } from "./ports";

/**
 * The manuals converter's test copy (slice 6.1): its own port per test slot, next to the AI
 * service's and never the same. No browser and no database needed.
 */

test("nothing set: the converter is on 8788", () => {
  expect(manualsPorts({})).toEqual({ manualsPort: 8788, manuals: "http://127.0.0.1:8788" });
});

test("slot 2 (web 3020): the converter moves with it, one past the AI service's 8807", () => {
  expect(manualsPorts({ HBS_WEB_PORT: "3020", HBS_WEB_PORT_SELFHOSTED: "3021" })).toEqual({
    manualsPort: 8808,
    manuals: "http://127.0.0.1:8808",
  });
});

test("HBS_MANUALS_PORT wins, and a port already used stops the run", () => {
  expect(manualsPorts({ HBS_MANUALS_PORT: "9100" }).manualsPort).toBe(9100);
  expect(() => manualsPorts({ HBS_MANUALS_PORT: "8787" })).toThrow(/already used/);
  expect(() => manualsPorts({ HBS_MANUALS_PORT: "3001" })).toThrow(/already used/);
  expect(() => manualsPorts({ HBS_MANUALS_PORT: "80" })).toThrow(/1024 to 65535/);
});

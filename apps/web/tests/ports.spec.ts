import { expect, test } from "@playwright/test";
import { HOSTED, MAILPIT, SELF_HOSTED } from "./local";
import { testPorts } from "./ports";

/**
 * Test slots (tools/slots.py, tools/run_all.ps1 -Slot): with nothing set, every address is
 * today's; a slot's settings move the two app copies and the mail catcher; a bad setting stops
 * the run instead of quietly testing the wrong copy. No browser and no database needed.
 */

test("nothing set: hosted 3000, self-hosted 3001, mail catcher 54324, as always", () => {
  expect(testPorts({})).toEqual({
    webPort: 3000,
    selfHostedPort: 3001,
    hosted: "http://127.0.0.1:3000",
    selfHosted: "http://127.0.0.1:3001",
    mailpit: "http://127.0.0.1:54324",
    aiPort: 8787,
    ai: "http://127.0.0.1:8787",
  });
  // Set but empty counts as not set.
  expect(testPorts({ HBS_WEB_PORT: "", HBS_WEB_PORT_SELFHOSTED: " ", HBS_MAILPIT_URL: "" })).toEqual(testPorts({}));
});

test("slot 2's settings move both app copies and the mail catcher", () => {
  expect(
    testPorts({ HBS_WEB_PORT: "3020", HBS_WEB_PORT_SELFHOSTED: "3021", HBS_MAILPIT_URL: "http://127.0.0.1:56324/" }),
  ).toEqual({
    webPort: 3020,
    selfHostedPort: 3021,
    hosted: "http://127.0.0.1:3020",
    selfHosted: "http://127.0.0.1:3021",
    mailpit: "http://127.0.0.1:56324",
    aiPort: 8807,
    ai: "http://127.0.0.1:8807",
  });
  // HBS_AI_PORT, when set, wins.
  expect(testPorts({ HBS_AI_PORT: "9100" }).ai).toBe("http://127.0.0.1:9100");
});

test("a bad setting stops the run", () => {
  expect(() => testPorts({ HBS_WEB_PORT: "abc" })).toThrow(/HBS_WEB_PORT must be a port/);
  expect(() => testPorts({ HBS_WEB_PORT: "80" })).toThrow(/HBS_WEB_PORT must be a port/);
  expect(() => testPorts({ HBS_WEB_PORT_SELFHOSTED: "3011.5" })).toThrow(/HBS_WEB_PORT_SELFHOSTED must be a port/);
  expect(() => testPorts({ HBS_WEB_PORT: "3001" })).toThrow(/two ports/);
  expect(() => testPorts({ HBS_MAILPIT_URL: "http://mail.example.com:54324" })).toThrow(/non-local mail catcher/);
  expect(() => testPorts({ HBS_MAILPIT_URL: "not an address" })).toThrow(/isn't an address/);
  expect(() => testPorts({ HBS_AI_PORT: "3000" })).toThrow(/one of the app copies' ports/);
  expect(() => testPorts({ HBS_AI_PORT: "x" })).toThrow(/HBS_AI_PORT must be a port/);
});

test("this run's helpers and app copy use this run's ports", async ({ page, baseURL }) => {
  const ports = testPorts(process.env);
  expect(HOSTED).toBe(ports.hosted);
  expect(SELF_HOSTED).toBe(ports.selfHosted);
  expect(MAILPIT).toBe(ports.mailpit);
  expect(baseURL).toBe(ports.hosted);
  // The hosted copy really answers there.
  await page.goto("/sign-in");
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  expect(new URL(page.url()).port).toBe(String(ports.webPort));
});

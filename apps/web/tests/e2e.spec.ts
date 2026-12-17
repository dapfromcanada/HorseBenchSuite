/**
 * End to end on the seeded LOCAL stack (modules/foundation/SPEC.md, "Screens" and "Rules"):
 * sign in and out; Forgot password with the link taken from the mail catcher; a new password;
 * wrong passwords; a disabled person; Other Shop never seeing Grand River; and the Auth rules
 * (no public sign-up, 10-character passwords). The database is reset after the run.
 */
import { expect, test, type Page } from "@playwright/test";
import { randomBytes } from "node:crypto";
import { api, clearMail, GRAND_RIVER, linkFromMail, OTHER_SHOP, PEOPLE, testPassword, tokenFor } from "./local";

test.describe.configure({ mode: "serial" });

async function signIn(page: Page, email: string, password: string) {
  await page.goto("/sign-in");
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(password);
  await page.getByRole("button", { name: "Sign in" }).click();
}

async function signOut(page: Page) {
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
}

// Made fresh each run, used once, never stored.
const newPassword = `Np-${randomBytes(9).toString("base64url")}`;
let usedResetLink = "";

test("a Grand River person signs in, sees Grand River, and signs out", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email, testPassword());
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("business-name")).toHaveText(GRAND_RIVER);
  await expect(page.getByTestId("home-business")).toHaveText(GRAND_RIVER);
  await expect(page.getByTestId("home-name")).toHaveText(PEOPLE.priya.name);
  await expect(page.getByTestId("home-role")).toHaveText(PEOPLE.priya.role);
  await expect(page.getByTestId("user-name-role")).toHaveText(`${PEOPLE.priya.name} · ${PEOPLE.priya.role}`);
  await signOut(page);
  // Signed out means signed out: Home sends you back to Sign in.
  await page.goto("/");
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
});

test("forgot password: the link from the mail catcher sets a new password", async ({ page }) => {
  await clearMail();
  await page.goto("/sign-in");
  await page.getByRole("button", { name: "Forgot password?" }).click();
  await expect(page.getByTestId("screen-forgot-password")).toBeVisible();
  await page.getByLabel("Email").fill(PEOPLE.marcus.email);
  await page.getByRole("button", { name: "Send reset link" }).click();
  await expect(page.getByText("If that email has an account, we sent a reset link.")).toBeVisible();

  usedResetLink = await linkFromMail(PEOPLE.marcus.email);
  expect(usedResetLink).toContain("type=recovery");
  await page.goto(usedResetLink);
  await expect(page.getByTestId("screen-set-password")).toBeVisible();

  // 9 characters: refused on the screen before anything is sent.
  await page.getByLabel("New password", { exact: true }).fill("abcdefgh9");
  await page.getByLabel("New password again").fill("abcdefgh9");
  await page.getByRole("button", { name: "Save password" }).click();
  await expect(page.getByText("Use 10 characters or more.")).toBeVisible();

  // Two different passwords: refused.
  await page.getByLabel("New password", { exact: true }).fill(newPassword);
  await page.getByLabel("New password again").fill(`${newPassword}x`);
  await page.getByRole("button", { name: "Save password" }).click();
  await expect(page.getByText("The two passwords don't match.")).toBeVisible();

  await page.getByLabel("New password again").fill(newPassword);
  await page.getByRole("button", { name: "Save password" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("home-name")).toHaveText(PEOPLE.marcus.name);
  await signOut(page);

  // The new password works; the old one doesn't.
  await signIn(page, PEOPLE.marcus.email, newPassword);
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("business-name")).toHaveText(GRAND_RIVER);
  await signOut(page);
  await signIn(page, PEOPLE.marcus.email, testPassword());
  await expect(page.getByTestId("error-message")).toHaveText("Email or password is wrong.");
});

test("a used reset link says it has expired", async ({ page }) => {
  expect(usedResetLink).not.toBe("");
  await page.goto(usedResetLink);
  await expect(page.getByTestId("screen-set-password")).toBeVisible();
  await expect(page.getByTestId("error-message")).toHaveText("This link has expired. Ask for a new one.");
  await expect(page.getByRole("button", { name: "Copy details" })).toBeVisible();
});

test("a wrong password says 'Email or password is wrong.' with copyable details", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  await signIn(page, PEOPLE.priya.email, "not-the-password-123");
  await expect(page.getByTestId("error-message")).toHaveText("Email or password is wrong.");
  const details = page.getByTestId("error-details");
  await expect(details).toContainText("Error code: SIGNIN-WRONG");
  await expect(details).toContainText("Screen: Sign in");
  await expect(details).toContainText("Business: Not signed in");
  await page.getByRole("button", { name: "Copy details" }).click();
  const copied = await page.evaluate(() => navigator.clipboard.readText());
  expect(copied).toContain("Email or password is wrong.");
  expect(copied).toContain("Error code: SIGNIN-WRONG");
  // §5: never the password.
  expect(copied).not.toContain("not-the-password-123");
  // An unknown email gets the very same answer.
  await signIn(page, "nobody@nowhere.test", "whatever-1234");
  await expect(page.getByTestId("error-message")).toHaveText("Email or password is wrong.");
});

test("forgot password says the same thing for an unknown email", async ({ page }) => {
  await page.goto("/forgot-password");
  await page.getByLabel("Email").fill("nobody@nowhere.test");
  await page.getByRole("button", { name: "Send reset link" }).click();
  await expect(page.getByText("If that email has an account, we sent a reset link.")).toBeVisible();
});

test("an Other Shop person sees Other Shop, never Grand River", async ({ page }) => {
  await signIn(page, PEOPLE.olive.email, testPassword());
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("business-name")).toHaveText(OTHER_SHOP);
  await expect(page.getByTestId("home-business")).toHaveText(OTHER_SHOP);
  await expect(page.locator("body")).not.toContainText("Grand River");
  // The top role reads "Admin" (roles.name), never the code "owner".
  await expect(page.getByTestId("home-role")).toHaveText("Admin");
  await expect(page.locator("body")).not.toContainText(/owner/i);

  // And underneath the screen: her sign-in reads only Other Shop's rows.
  const token = await tokenFor(PEOPLE.olive.email, testPassword());
  const clients = await api("/rest/v1/clients?select=name", { bearer: token });
  expect(clients.body).toEqual([{ name: OTHER_SHOP }]);
  const users = (await api("/rest/v1/users?select=email", { bearer: token })).body as { email: string }[];
  expect(users.map((u) => u.email).sort()).toEqual([PEOPLE.olive.email, PEOPLE.otto.email]);
  await signOut(page);
});

test("a disabled person is signed out with the spec's message", async ({ page }) => {
  const off = await api(`/rest/v1/users?id=eq.${PEOPLE.otto.id}`, {
    method: "PATCH",
    key: "service",
    body: { status: "disabled" },
  });
  expect(off.status).toBe(200);
  await signIn(page, PEOPLE.otto.email, testPassword());
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await expect(page.getByTestId("error-message")).toHaveText("This account is turned off. Ask your admin.");
  await page.goto("/");
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
});

test("Auth refuses a public sign-up", async () => {
  const r = await api("/auth/v1/signup", {
    method: "POST",
    body: { email: "new.person@nowhere.test", password: "a-long-enough-password" },
  });
  expect(r.status).toBe(422);
  expect((r.body as { error_code?: string }).error_code).toBe("signup_disabled");
});

test("Auth refuses a 9-character password", async () => {
  const token = await tokenFor(PEOPLE.aaron.email, testPassword());
  const r = await api("/auth/v1/user", { method: "PUT", bearer: token, body: { password: "abcdefgh9" } });
  expect(r.status).toBe(422);
  expect((r.body as { error_code?: string }).error_code).toBe("weak_password");
});

test("there is no Create account page", async ({ page }) => {
  for (const path of ["/sign-up", "/signup", "/create-account", "/register"]) {
    await page.goto(path);
    await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  }
  await expect(page.getByText(/create account/i)).toHaveCount(0);
});

test("a dropped connection while loading keeps the person signed in for the next try", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email, testPassword());
  await expect(page.getByTestId("screen-home")).toBeVisible();
  // The next load can't reach the database: every request after sign-in fails at the network.
  await page.route("**/rest/v1/rpc/foundation_my_status", (route) => route.abort("internetdisconnected"));
  await page.reload();
  // Exploratory pass 2026-12-12, E4: the device says "online" but the server can't be reached, so
  // the app opens from the copy saved here, as with no signal (it used to go to Sign in).
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("home-name")).toHaveText(PEOPLE.priya.name);
  await expect(page.getByTestId("screen-sign-in")).toHaveCount(0);
  // Back online: a reload finds the saved session; no need to sign in again.
  await page.unroute("**/rest/v1/rpc/foundation_my_status");
  await page.reload();
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("home-name")).toHaveText(PEOPLE.priya.name);
});

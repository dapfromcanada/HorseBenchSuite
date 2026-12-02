/**
 * Light, dark and skin (GUI_Standards.md §7).
 *
 * Each person picks Match my computer (the default), Light or Dark. Saved per browser for now
 * (no settings screen yet). "Match my computer" is turned into light or dark here and kept up
 * to date when the computer changes, so tokens.css only ever sees data-theme="light|dark".
 * Only the Standard skin exists so far; a skin is just another data-skin value.
 */

export type ThemeChoice = "system" | "light" | "dark";
export type Skin = "standard";

const CHOICE_KEY = "hbs.theme";
const DARK_QUERY = "(prefers-color-scheme: dark)";

function readChoice(): ThemeChoice {
  try {
    const v = window.localStorage.getItem(CHOICE_KEY);
    return v === "light" || v === "dark" ? v : "system";
  } catch {
    return "system";
  }
}

export function resolveTheme(choice: ThemeChoice): "light" | "dark" {
  if (choice !== "system") return choice;
  return window.matchMedia(DARK_QUERY).matches ? "dark" : "light";
}

function apply(choice: ThemeChoice, skin: Skin = "standard"): void {
  const html = document.documentElement;
  html.dataset.skin = skin;
  html.dataset.theme = resolveTheme(choice);
  html.dataset.themeChoice = choice;
}

export function getThemeChoice(): ThemeChoice {
  return readChoice();
}

export function setThemeChoice(choice: ThemeChoice): void {
  try {
    if (choice === "system") window.localStorage.removeItem(CHOICE_KEY);
    else window.localStorage.setItem(CHOICE_KEY, choice);
  } catch {
    // Storage blocked: the choice lasts until the page closes.
  }
  apply(choice);
}

/** Call once at start-up. */
export function startTheme(): void {
  apply(readChoice());
  window.matchMedia(DARK_QUERY).addEventListener("change", () => apply(readChoice()));
}

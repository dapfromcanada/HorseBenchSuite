/**
 * ESLint rule hbs/no-raw-styles (GUI_Standards.md §3): looks come from tokens only.
 *
 * Fails on, in any string or template in a component:
 *   - a raw colour: #3a7, #1f5f99, rgb(...), rgba(...), hsl(...), oklch(...)
 *   - a Tailwind arbitrary value: bg-[#...], text-[13px], mt-[7px], w-[200px], [color:red]
 *   - Tailwind's own palette or scales, which are not our tokens: bg-red-500, text-lg,
 *     rounded-md, shadow, p-5 (spacing steps are 0, 1, 2, 3, 4, 6, 8, 12 = 0..48 px)
 * and on any `style={...}` prop (inline styles get round the tokens).
 *
 * Only src/styles/tokens.css may hold raw values; CSS files are checked by scripts/check-css.mjs.
 */

const PALETTE =
  "slate|gray|zinc|neutral|stone|red|orange|amber|yellow|lime|green|emerald|teal|cyan|sky|blue|indigo|violet|purple|fuchsia|pink|rose|black|white";
const COLOR_UTIL =
  "bg|text|border|border-[trblxyse]|ring|ring-offset|outline|fill|stroke|divide|from|via|to|placeholder|caret|accent|decoration|shadow";
const SPACING_UTIL =
  "-?(?:p|px|py|pt|pr|pb|pl|ps|pe|m|mx|my|mt|mr|mb|ml|ms|me|gap|gap-x|gap-y|space-x|space-y|inset|inset-x|inset-y|top|right|bottom|left|start|end|w|h|min-w|min-h|max-w|max-h|size|translate-x|translate-y|scroll-m|scroll-p|basis|indent)";
const STEPS = new Set(["0", "1", "2", "3", "4", "6", "8", "12", "px", "touch", "menu", "form",
  "full", "auto", "screen", "dvh", "svh", "lvh", "min", "max", "fit", "none"]);

const CHECKS = [
  { re: /#[0-9a-fA-F]{3,8}\b/, why: "a raw colour (use a token class such as bg-surface)" },
  { re: /\b(?:rgba?|hsla?|oklch|oklab|lab|lch|color-mix)\(/, why: "a raw colour function (use a token)" },
  { re: /(?:^|[\s:"'`])!?-?[a-z][\w-]*-\[[^\]]+\]/, why: "a Tailwind arbitrary value like text-[13px] (use a token)" },
  { re: /(?:^|[\s:"'`])\[[a-z-]+:[^\]]+\]/, why: "a Tailwind arbitrary property (use a token)" },
  { re: new RegExp(`(?:^|[\\s:"'\`])(?:${COLOR_UTIL})-(?:${PALETTE})(?:-\\d{2,3})?(?:/\\d+)?\\b`), why: "a Tailwind palette colour (use a meaning token: text, surface, primary, danger-text...)" },
  { re: /(?:^|[\s:"'`])text-(?:xs|sm|base|lg|xl|[2-9]xl)\b/, why: "a Tailwind font size (use text-note, text-body, text-emphasis, text-section or text-title)" },
  { re: /(?:^|[\s:"'`])rounded(?:-[trblse]{1,2})?(?:-(?:xs|sm|md|lg|xl|2xl|3xl|4xl))?(?=[\s"'`]|$)/, why: "a Tailwind radius (use rounded-control or rounded-card)" },
  { re: /(?:^|[\s:"'`])(?:shadow|drop-shadow)(?:-[a-z0-9]+)?(?=[\s"'`]|$)/, why: "a shadow (§2: no shadows)" },
  { re: /(?:^|[\s:"'`])bg-gradient-|(?:^|[\s:"'`])bg-linear-/, why: "a gradient (§2: no gradients)" },
];

const SPACING_RE = new RegExp(`(?:^|[\\s:"'\`])(${SPACING_UTIL})-([\\w./]+)(?=[\\s"'\`]|$)`, "g");

function problems(text) {
  const found = [];
  for (const { re, why } of CHECKS) {
    const m = re.exec(text);
    if (m) found.push(`${why}: "${m[0].trim()}"`);
  }
  for (const m of text.matchAll(SPACING_RE)) {
    const value = m[2];
    if (!STEPS.has(value) && !/^\d+\/\d+$/.test(value)) {
      found.push(`a size off the spacing steps (4, 8, 12, 16, 24, 32, 48 px = 1, 2, 3, 4, 6, 8, 12): "${m[0].trim()}"`);
    }
  }
  return found;
}

/** @type {import('eslint').Rule.RuleModule} */
const rule = {
  meta: {
    type: "problem",
    docs: { description: "Looks come from tokens only (GUI_Standards.md §3)" },
    schema: [],
    messages: {
      raw: "GUI_Standards §3: {{what}}.",
      style: "GUI_Standards §3: no inline style props; use token classes.",
    },
  },
  create(context) {
    const report = (node, text) => {
      for (const what of problems(text)) context.report({ node, messageId: "raw", data: { what } });
    };
    return {
      Literal(node) {
        if (typeof node.value === "string") report(node, node.value);
      },
      TemplateElement(node) {
        report(node, node.value.cooked ?? node.value.raw);
      },
      JSXAttribute(node) {
        if (node.name && node.name.name === "style") context.report({ node, messageId: "style" });
      },
    };
  },
};

export const _problems = problems;
export default { rules: { "no-raw-styles": rule } };

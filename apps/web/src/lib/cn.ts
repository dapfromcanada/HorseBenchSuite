import { clsx, type ClassValue } from "clsx";
import { extendTailwindMerge } from "tailwind-merge";

// tailwind-merge must know our token names (text-note is a size, text-text is a colour).
const twMerge = extendTailwindMerge({
  extend: {
    theme: {
      text: ["note", "body", "emphasis", "section", "title"],
      radius: ["control", "card"],
      spacing: ["0", "1", "2", "3", "4", "6", "8", "12", "touch", "menu", "form"],
    },
  },
});

export function cn(...inputs: ClassValue[]): string {
  return twMerge(clsx(inputs));
}

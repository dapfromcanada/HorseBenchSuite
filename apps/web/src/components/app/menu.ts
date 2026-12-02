import { House, type LucideIcon } from "lucide-react";

/**
 * The menu: the same items, order and words on every device (GUI_Standards.md §6).
 * Phase 0 has Home only. From slice (d) the list comes from foundation_my_modules(): one item
 * per module that is on, never a fixed list (modules/foundation/SPEC.md, "Screens").
 */
export type MenuItem = { label: string; to: string; icon: LucideIcon };

export const MENU: MenuItem[] = [{ label: "Home", to: "/", icon: House }];

/** §6: at most 5 items on the bottom bar; the rest go under "More". */
export const BOTTOM_BAR_MAX = 5;

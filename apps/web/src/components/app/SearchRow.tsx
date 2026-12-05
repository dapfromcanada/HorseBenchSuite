import type { ReactNode } from "react";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

/**
 * The list page's search and filter row (GUI_Standards.md §4): one search box and at most three
 * filters. Goes in ListPage's `search` slot.
 *
 * The filters are the list's own fields (CheckboxField, SelectField from ChoiceFields), passed as
 * children, e.g. "Show archived". The label says what can be searched.
 */
export function SearchRow({
  value,
  onChange,
  label,
  id = "search",
  children,
}: {
  value: string;
  onChange: (value: string) => void;
  /** Says what can be searched, e.g. "Search by name, contact, phone, site or serial". */
  label: string;
  /** The search box's id (for its label and for tests). */
  id?: string;
  /** Up to three filters (§4). */
  children?: ReactNode;
}) {
  return (
    <div data-testid="search-row" className="flex flex-wrap items-end gap-4">
      <div className="flex min-w-0 flex-1 flex-col gap-2">
        <Label htmlFor={id}>{label}</Label>
        <Input id={id} type="search" value={value} onChange={(e) => onChange(e.target.value)} />
      </div>
      {children}
    </div>
  );
}

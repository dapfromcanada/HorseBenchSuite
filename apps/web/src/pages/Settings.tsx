import { ROLE_PERMISSIONS_ROUTE } from "@modules/foundation/ui";
import { VENDORS_ROUTE } from "@modules/customers/ui";
import { Link } from "react-router";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { HomeLink } from "@/components/app/NotFound";
import type { SettingsOffer } from "@/lib/settings";
import { WORK_ORDERS_SETTING_ROUTE } from "@/pages/WorkOrdersSetting";

export const SETTINGS_ROUTE = "/settings";

/**
 * Settings (slice 5.4; the overseer's choice B, 2026-12-21): a short list of links, only the ones
 * this person may use. Vendors (customers' screen) with `vendors` while work orders are on;
 * Permissions and Work orders for an admin, the same pages the Setup page links to. Someone with
 * none of them is told "Only an admin can change settings." with a link Home (explore phase 5 #19,
 * words approved by the overseer 2026-12-27; it used to jump Home with no message). The menu
 * doesn't offer Settings to them either.
 */
export const SETTINGS_REFUSED = "Only an admin can change settings.";

export function Settings({ offer }: { offer: SettingsOffer }) {
  if (!offer.any)
    return (
      <FormPage title="Settings" testId="screen-settings-refused">
        <FormMessage>{SETTINGS_REFUSED}</FormMessage>
        <HomeLink />
      </FormPage>
    );
  const links: { to: string; label: string; testId: string }[] = [
    ...(offer.vendors ? [{ to: VENDORS_ROUTE, label: "Vendors", testId: "settings-vendors-link" }] : []),
    ...(offer.admin
      ? [
          { to: ROLE_PERMISSIONS_ROUTE, label: "Permissions", testId: "settings-permissions-link" },
          { to: WORK_ORDERS_SETTING_ROUTE, label: "Work orders", testId: "settings-work-orders-link" },
        ]
      : []),
  ];
  return (
    <FormPage title="Settings" testId="screen-settings">
      <ul className="m-0 flex list-none flex-col gap-4 p-0 text-body">
        {links.map((l) => (
          <li key={l.to}>
            <Link to={l.to} className="text-text underline underline-offset-4" data-testid={l.testId}>
              {l.label}
            </Link>
          </li>
        ))}
      </ul>
    </FormPage>
  );
}

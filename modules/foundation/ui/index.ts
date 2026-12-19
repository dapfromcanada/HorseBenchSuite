/**
 * Foundation's screens, for the app shell (apps/web) to import as "@modules/foundation/ui".
 *
 *   BusinessDetails             the "Business details" screen (Form layout, admin only)
 *   BUSINESS_DETAILS_ROUTE      its route, the same as setup_steps.screen for module foundation
 *   RolePermissions             Settings, Permissions: the shop's defaults per role (admin only)
 *   ROLE_PERMISSIONS_ROUTE      its route (foundation's suggestion; the shell decides)
 */
export { BusinessDetails } from "./BusinessDetails";
export const BUSINESS_DETAILS_ROUTE = "/setup/business-details";
export { RolePermissions } from "./RolePermissions";
export const ROLE_PERMISSIONS_ROUTE = "/settings/permissions";

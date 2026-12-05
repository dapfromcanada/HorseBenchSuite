/**
 * customers' screens, for the app shell (apps/web) to import as "@modules/customers/ui".
 *
 *   customersRoutes   one entry per screen: the shell adds <Route path={r.path} element={r.element} />
 *                     for each, signed in only. Every screen checks the role itself (a tech sees
 *                     read-only pages, and the forms say who may change); the database is the real lock.
 *   CUSTOMERS_ROUTE   the list, the same as setup_steps.screen for module customers ("/customers")
 *   ROUTES, paths     the route patterns and the links the screens use
 *
 *   /customers                           Customers (List page; also the setup step's screen)
 *   /customers/new                       Add customer (Form: the customer and its first site)
 *   /customers/import                    Import customers (Form, then a preview list)
 *   /customers/:customerId               Customer (Detail page: Sites, Jobs, Notes)
 *   /customers/:customerId/edit          Edit customer
 *   /customers/:customerId/sites/new     Add site
 *   /sites/:siteId                       Site (Detail page: Equipment, Jobs, Notes)
 *   /sites/:siteId/edit                  Edit site
 *   /sites/:siteId/equipment/new         Add equipment
 *   /equipment/:equipmentId              Equipment (Detail page: Jobs, Notes)
 *   /equipment/:equipmentId/edit         Edit equipment (and move it between the customer's sites)
 */
import { createElement, type ReactNode } from "react";
import { CustomersList } from "./CustomersList";
import { CustomerDetail, EquipmentDetail, SiteDetail } from "./Details";
import { CustomerForm, EquipmentForm, SiteForm } from "./Forms";
import { ImportCustomers } from "./ImportCustomers";
import { ROUTES } from "./paths";

export { CustomersList, CustomerDetail, SiteDetail, EquipmentDetail, CustomerForm, SiteForm, EquipmentForm, ImportCustomers };
export { ROUTES, paths } from "./paths";
export const CUSTOMERS_ROUTE = ROUTES.customers;

export const customersRoutes: ReadonlyArray<{ path: string; element: ReactNode }> = [
  { path: ROUTES.customers, element: createElement(CustomersList) },
  { path: ROUTES.addCustomer, element: createElement(CustomerForm) },
  { path: ROUTES.importCustomers, element: createElement(ImportCustomers) },
  { path: ROUTES.customer, element: createElement(CustomerDetail) },
  { path: ROUTES.editCustomer, element: createElement(CustomerForm) },
  { path: ROUTES.addSite, element: createElement(SiteForm) },
  { path: ROUTES.site, element: createElement(SiteDetail) },
  { path: ROUTES.editSite, element: createElement(SiteForm) },
  { path: ROUTES.addEquipment, element: createElement(EquipmentForm) },
  { path: ROUTES.equipment, element: createElement(EquipmentDetail) },
  { path: ROUTES.editEquipment, element: createElement(EquipmentForm) },
];

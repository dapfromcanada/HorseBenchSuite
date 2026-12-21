/**
 * customers' routes. The shell owns routing: it adds one <Route> per entry of `customersRoutes`
 * (index.ts). The screens read their ids from these parameter names.
 */
export const ROUTES = {
  customers: "/customers",
  addCustomer: "/customers/new",
  importCustomers: "/customers/import",
  customer: "/customers/:customerId",
  editCustomer: "/customers/:customerId/edit",
  addSite: "/customers/:customerId/sites/new",
  site: "/sites/:siteId",
  editSite: "/sites/:siteId/edit",
  addEquipment: "/sites/:siteId/equipment/new",
  equipment: "/equipment/:equipmentId",
  editEquipment: "/equipment/:equipmentId/edit",
  vendors: "/settings/vendors",
  addVendor: "/settings/vendors/new",
  vendor: "/settings/vendors/:vendorId",
} as const;

const e = encodeURIComponent;

export const paths = {
  customers: () => ROUTES.customers,
  addCustomer: () => ROUTES.addCustomer,
  importCustomers: () => ROUTES.importCustomers,
  customer: (id: string) => `/customers/${e(id)}`,
  editCustomer: (id: string) => `/customers/${e(id)}/edit`,
  addSite: (customerId: string) => `/customers/${e(customerId)}/sites/new`,
  site: (id: string) => `/sites/${e(id)}`,
  editSite: (id: string) => `/sites/${e(id)}/edit`,
  addEquipment: (siteId: string) => `/sites/${e(siteId)}/equipment/new`,
  equipment: (id: string) => `/equipment/${e(id)}`,
  editEquipment: (id: string) => `/equipment/${e(id)}/edit`,
  vendors: () => ROUTES.vendors,
  addVendor: () => ROUTES.addVendor,
  vendor: (id: string) => `/settings/vendors/${e(id)}`,
};

/**
 * Manufacturing's addresses. All live under the module's own page, /m/manufacturing (the menu item
 * the shell builds from foundation_my_modules()), so the shell wires one route:
 * /m/manufacturing/* -> ManufacturingRoutes. MANUFACTURING_SETUP_ROUTE is the setup step's screen
 * (setup_steps.screen for module manufacturing): the Products list.
 */
export const MANUFACTURING_BASE = "/m/manufacturing";
export const MANUFACTURING_SETUP_ROUTE = MANUFACTURING_BASE;

export const paths = {
  products: MANUFACTURING_BASE,
  addProduct: `${MANUFACTURING_BASE}/new`,
  product: (id: string) => `${MANUFACTURING_BASE}/product/${encodeURIComponent(id)}`,
  orders: `${MANUFACTURING_BASE}/orders`,
  newOrder: (productId: string) => `${MANUFACTURING_BASE}/orders/new?product=${encodeURIComponent(productId)}`,
  order: (id: string) => `${MANUFACTURING_BASE}/order/${encodeURIComponent(id)}`,
  /** jobs' Job page (jobs' own address; not imported, so no loop). */
  job: (id: string) => `/m/jobs/job/${encodeURIComponent(id)}`,
  /** inventory's Part page (inventory's own address). */
  part: (id: string) => `/m/inventory/part/${encodeURIComponent(id)}`,
};

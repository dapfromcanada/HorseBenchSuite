import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { OrderForm } from "./OrderForm";
import { OrderPage } from "./OrderPage";
import { OrdersList } from "./OrdersList";
import { ProductForm } from "./ProductForm";
import { ProductPage } from "./ProductPage";
import { ProductsList } from "./ProductsList";

/**
 * Manufacturing's screens (slice 6.3), for the app shell (apps/web) to import as
 * "@modules/manufacturing/ui". The shell wires
 * <Route path="/m/manufacturing/*" element={<ManufacturingRoutes />} /> (signed in, module on).
 * Each screen hides what the person may not do; the database is the real lock.
 *
 *   /m/manufacturing                  Products (List page; also the setup step's screen)
 *   /m/manufacturing/new              Add product (Form; planners)
 *   /m/manufacturing/product/:id      Product (Detail page): bill, routing, orders, New order
 *   /m/manufacturing/orders           Production orders (List page)
 *   /m/manufacturing/orders/new       New production order (Form; ?product=<id>)
 *   /m/manufacturing/order/:id        Production order (Detail page): material, steps, Start, Finish, Cancel
 *   anything else under it            the shared "We couldn't find that page."
 */
export function ManufacturingRoutes() {
  return (
    <Routes>
      <Route index element={<ProductsList />} />
      <Route path="new" element={<ProductForm />} />
      <Route path="product/:productId" element={<ProductPage />} />
      <Route path="orders" element={<OrdersList />} />
      <Route path="orders/new" element={<OrderForm />} />
      <Route path="order/:orderId" element={<OrderPage />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { MANUFACTURING_BASE, MANUFACTURING_SETUP_ROUTE, paths } from "./paths";
export { ProductsList } from "./ProductsList";
export { ProductPage } from "./ProductPage";
export { ProductForm } from "./ProductForm";
export { OrdersList } from "./OrdersList";
export { OrderForm } from "./OrderForm";
export { OrderPage } from "./OrderPage";

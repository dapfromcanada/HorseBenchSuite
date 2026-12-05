import { Navigate, useParams } from "react-router";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { menuModules, type MyModule } from "@/components/app/menu";

export const NOT_BUILT = "This part of HorseBenchSuite isn't built yet.";

/**
 * A module's own page, opened from its menu item (/m/<code>). Only modules that are on for this
 * business (foundation_my_modules()) and have a menu item (so not foundation) have one; any other
 * code goes back to Home. Until a module
 * has screens, its page says so.
 */
export function ModulePage({
  modules,
  homes = {},
}: {
  modules: readonly MyModule[];
  /** A module whose list lives elsewhere (customers: /customers): /m/<code> goes there. */
  homes?: Readonly<Record<string, string>>;
}) {
  const { code } = useParams();
  const mod = menuModules(modules).find((m) => m.code === code);
  if (!mod) return <Navigate to="/" replace />;
  const home = homes[mod.code];
  if (home) return <Navigate to={home} replace />;
  return (
    <FormPage title={mod.name} testId="screen-module">
      <FormMessage>{NOT_BUILT}</FormMessage>
    </FormPage>
  );
}

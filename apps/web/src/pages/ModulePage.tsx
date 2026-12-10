import { Navigate, useParams } from "react-router";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { pageModules, type MyModule } from "@/components/app/menu";

export const NOT_BUILT = "This part of HorseBenchSuite isn't built yet.";

/**
 * A module's own page, opened from its menu item or a link (/m/<code>). Every module that's on for
 * this business (foundation_my_modules()) has one, except foundation, even if it isn't in this
 * person's menu (the menu is tidiness, not a lock); any other code goes back to Home. Until a module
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
  const mod = pageModules(modules).find((m) => m.code === code);
  if (!mod) return <Navigate to="/" replace />;
  const home = homes[mod.code];
  if (home) return <Navigate to={home} replace />;
  return (
    <FormPage title={mod.name} testId="screen-module">
      <FormMessage>{NOT_BUILT}</FormMessage>
    </FormPage>
  );
}

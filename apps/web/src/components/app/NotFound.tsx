import { Link } from "react-router";
import { FormMessage, FormPage } from "@/components/app/FormPage";

export const NOT_FOUND = "We couldn't find that page.";

/**
 * An address the app doesn't know, signed in (explore phase 5 #19, words approved by the overseer
 * 2026-12-27). It used to jump Home with no message; now it says so and links Home. The address
 * stays as typed, so the person can see what was wrong. Signed out, every address still goes to
 * Sign in (App.tsx). Shared: a module's own fallback route under /m/<code>/... can use it too
 * (`<Route path="*" element={<NotFound />} />`), so every wrong address reads the same.
 */
export function NotFound() {
  return (
    <FormPage title="Page not found" testId="screen-not-found">
      <FormMessage>{NOT_FOUND}</FormMessage>
      <HomeLink />
    </FormPage>
  );
}

/** A plain link Home, for a page that can't show what was asked. */
export function HomeLink() {
  return (
    <p className="m-0 text-body">
      <Link to="/" className="text-text underline underline-offset-4">
        Home
      </Link>
    </p>
  );
}

import { resetDatabase } from "./local";

// The end-to-end tests changed a password and turned a person off: reset so other tests start
// clean (the task's rule: "Reset the database afterwards"). No photo files: the database ends as
// a plain `supabase db reset` leaves it.
export default function globalTeardown(): void {
  resetDatabase({ photoFiles: false });
}

import { resetDatabase, stack, testPassword } from "./local";

// Start from the seeded fake shop with known passwords. Refuses a non-local stack (stack()).
export default function globalSetup(): void {
  stack();
  testPassword();
  resetDatabase();
}

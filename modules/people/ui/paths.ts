/**
 * People's addresses. All live under the module's own page, /m/people (the menu item the shell
 * builds from foundation_my_modules()), so the shell wires one route: /m/people/* → PeopleRoutes.
 * CERTIFICATIONS_ROUTE is also the setup step's screen (setup_steps.screen for module people).
 */
export const PEOPLE_BASE = "/m/people";
export const CERTIFICATIONS_ROUTE = `${PEOPLE_BASE}/certifications`;

export const paths = {
  people: PEOPLE_BASE,
  invite: `${PEOPLE_BASE}/invite`,
  person: (id: string) => `${PEOPLE_BASE}/person/${encodeURIComponent(id)}`,
  addCert: (personId: string) => `${PEOPLE_BASE}/person/${encodeURIComponent(personId)}/add`,
  changeCert: (personId: string, certId: string) =>
    `${PEOPLE_BASE}/person/${encodeURIComponent(personId)}/certification/${encodeURIComponent(certId)}`,
  kinds: CERTIFICATIONS_ROUTE,
  addKind: `${CERTIFICATIONS_ROUTE}/add`,
  matrix: `${PEOPLE_BASE}/matrix`,
};

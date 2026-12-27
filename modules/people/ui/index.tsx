import { Route, Routes } from "react-router";
import { NotFound } from "@/components/app/NotFound";
import { CertificationForm } from "./CertificationForm";
import { CertificationKindForm, Certifications } from "./Certifications";
import { InvitePerson } from "./InvitePerson";
import { PeopleList, PersonPage, TrainingMatrix } from "./PeopleScreens";

/**
 * People's screens, for the app shell (apps/web) to import as "@modules/people/ui".
 *
 *   PeopleRoutes          every people screen, under /m/people (the shell wires
 *                         <Route path="/m/people/*" element={<PeopleRoutes />} />)
 *   PEOPLE_BASE           "/m/people"
 *   CERTIFICATIONS_ROUTE  "/m/people/certifications", the setup step's screen
 *
 *   /m/people                                   People (list)
 *   /m/people/invite                            Invite person (admin)
 *   /m/people/person/:personId                  Person (certifications, permissions, menu)
 *   /m/people/person/:personId/add              Certification form, add (admin, office)
 *   /m/people/person/:personId/certification/:certId   Certification form, change (admin, office)
 *   /m/people/certifications                    Certification types (+ "We don't track certifications")
 *   /m/people/certifications/add                Add certification type (admin, office)
 *   /m/people/matrix                            Training matrix
 *   anything else under /m/people/              "We couldn't find that page." (shell's NotFound)
 */
export function PeopleRoutes() {
  return (
    <Routes>
      <Route index element={<PeopleList />} />
      <Route path="invite" element={<InvitePerson />} />
      <Route path="person/:personId" element={<PersonPage />} />
      <Route path="person/:personId/add" element={<CertificationForm />} />
      <Route path="person/:personId/certification/:certId" element={<CertificationForm />} />
      <Route path="certifications" element={<Certifications />} />
      <Route path="certifications/add" element={<CertificationKindForm />} />
      <Route path="matrix" element={<TrainingMatrix />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

export { CERTIFICATIONS_ROUTE, PEOPLE_BASE } from "./paths";
export { PeopleList, PersonPage, TrainingMatrix } from "./PeopleScreens";
export { CertificationForm } from "./CertificationForm";
export { InvitePerson } from "./InvitePerson";
export { Certifications, CertificationKindForm } from "./Certifications";

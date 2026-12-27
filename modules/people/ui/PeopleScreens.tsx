import { useMemo, useState } from "react";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { useFrame } from "@/components/app/AppFrame";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FormMessage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { missingPersonWords } from "./cancelledInvites";
import { deleteCert, Refused, type Cert, type Person } from "./data";
import { PersonMenu } from "./PersonMenu";
import { usePersonActions } from "./PersonActions";
import { PersonPermissions } from "./PersonPermissions";
import { canInvite } from "./permissionsRules";
import {
  canChangeCertsOf,
  canEdit,
  canReadCertsOf,
  canSetMenu,
  certBadge,
  certState,
  certSummary,
  hiddenCertsMessage,
  matrixBadge,
  noProblemsMessage,
  personBadge,
  roleWords,
  showDay,
  visiblePeople,
} from "./peopleRules";
import { paths } from "./paths";
import { NotReady, useMatrix, useMe } from "./useMatrix";

/**
 * People (List page): everyone in the business, with a count of their certifications. Admin and
 * office see everyone; a tech sees only their own row (SPEC: "A tech sees their own page").
 * Search by name. The name opens the Person page.
 */
export function PeopleList() {
  const { me } = useMe();
  const { loaded, reload } = useMatrix("People", "PEOPLE-LOAD");
  const [search, setSearch] = useState("");
  const navigate = useNavigate();
  const editor = canEdit(me?.role);
  // A line from the page that sent us here (Cancel invite, slice 5.10: the person is gone).
  const state: unknown = useLocation().state;
  const notice = typeof (state as { notice?: unknown } | null)?.notice === "string" ? (state as { notice: string }).notice : null;

  const rows = useMemo(() => {
    if (loaded.status !== "ready" || !me) return [];
    const q = search.trim().toLowerCase();
    return visiblePeople(loaded.m.people, me.role, me.userId)
      .filter((p) => !q || p.fullName.toLowerCase().includes(q))
      .map((p) => ({
        p,
        summary: certSummary(
          canReadCertsOf(me, p.id, loaded.m.certsOn),
          loaded.m.certs.filter((c) => c.userId === p.id),
          loaded.today,
        ),
      }));
  }, [loaded, me, search]);

  const notReady = NotReady({ loaded, retry: () => void reload() });
  const empty = notReady ?? (rows.length === 0 ? <FormMessage>{search.trim() ? "No one matches that name." : "No people yet."}</FormMessage> : undefined);

  return (
    <ListPage
      title="People"
      testId="screen-people"
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.matrix)}>
            View training matrix
          </Button>
          {editor ? (
            <Button variant="neutral" onClick={() => void navigate(paths.kinds)}>
              View certification types
            </Button>
          ) : null}
          {canInvite(me?.role) ? (
            <Button variant="main" onClick={() => void navigate(paths.invite)}>
              Invite person
            </Button>
          ) : null}
        </>
      }
      search={
        // Not in the intro: that is a <p>, and a search box is a block.
        <div className="text-body text-text-muted">
          {notice ? (
            <span role="status" data-testid="people-notice" className="mb-4 block text-text">
              {notice}
            </span>
          ) : null}
          <Field id="people-search" label="Search by name" type="search" value={search} onChange={(e) => setSearch(e.target.value)} />
        </div>
      }
      empty={empty}
      table={
        <ListTable head={["Name", "Status", "Role", "Certifications"]}>
          {rows.map(({ p, summary }) => {
            const b = personBadge(p.status);
            return (
              <tr key={p.id} data-testid="person-row">
                <ListCell>
                  <Link to={paths.person(p.id)} className="text-text underline underline-offset-4">
                    {p.fullName}
                  </Link>
                </ListCell>
                <ListCell>
                  <StatusBadge tone={b.tone} label={b.label} />
                </ListCell>
                <ListCell>{roleWords(p.role)}</ListCell>
                <ListCell>{summary}</ListCell>
              </tr>
            );
          })}
        </ListTable>
      }
      cards={
        <ListCards>
          {rows.map(({ p, summary }) => {
            const b = personBadge(p.status);
            return (
              <ListCard
                key={p.id}
                testId="person-card"
                title={
                  <Link to={paths.person(p.id)} className="text-text underline underline-offset-4">
                    {p.fullName}
                  </Link>
                }
                badge={<StatusBadge tone={b.tone} label={b.label} />}
                facts={`${roleWords(p.role)} · ${summary}`}
              />
            );
          })}
        </ListCards>
      }
    />
  );
}

/**
 * Person (Detail page, SPEC "Person | Detail page"): name with their status badge, a side panel
 * (role, how many certifications), and a "Certifications" tab listing each with kind, status
 * badge (Valid / Expires in N days / Expired), issued and expires. Admin and office get "Add
 * certification", and "Change" and "Delete" on each row (Delete asks first, naming the person and
 * the certification); a tech sees their own page, read-only, and no one else's.
 *
 * Loading, error and "not yours" states have nothing to show in a side panel, so they are a page
 * with just the title and the message.
 */
export function PersonPage() {
  const { personId = "" } = useParams();
  const { me, business } = useMe();
  const { loaded, reload } = useMatrix("Person", "PERSON-LOAD");
  const { layout } = useFrame();
  const navigate = useNavigate();
  const editor = canEdit(me?.role);
  const [asking, setAsking] = useState<Cert | null>(null);
  const [busy, setBusy] = useState(false);
  const [deleteError, setDeleteError] = useState<AppError | null>(null);
  const found =
    loaded.status === "ready" && me ? visiblePeople(loaded.m.people, me.role, me.userId).find((p) => p.id === personId) : undefined;
  const personActs = usePersonActions({ person: found, me, business, reload });

  const notReady = NotReady({ loaded, retry: () => void reload() });
  if (notReady || loaded.status !== "ready" || !me) {
    return <ListPage title="Person" testId="screen-person" empty={notReady ?? <></>} table={null} cards={null} />;
  }
  const person: Person | undefined = found;
  if (!person) {
    return (
      <ListPage
        title="Person"
        testId="screen-person"
        empty={<FormMessage>{editor ? missingPersonWords(me.userId, personId) : "You can only see your own certifications."}</FormMessage>}
        table={null}
        cards={null}
      />
    );
  }
  const kindName = (id: string) => loaded.m.kinds.find((k) => k.id === id)?.name ?? "";
  const certs: Cert[] = loaded.m.certs
    .filter((c) => c.userId === person.id)
    .sort((a, b) => kindName(a.kindId).localeCompare(kindName(b.kindId)));
  const pb = personBadge(person.status);
  const expires = (c: Cert) => (c.expiresOn ? showDay(c.expiresOn) : "Never");

  const remove = async (c: Cert) => {
    if (busy) return;
    setBusy(true);
    setDeleteError(null);
    try {
      await deleteCert(c.id);
      await reload();
      setAsking(null);
    } catch (e) {
      setDeleteError(
        e instanceof Refused
          ? makeError(e.message, "CERT-DELETE-REFUSED", "Person", business)
          : makeError(CANT_REACH_MESSAGE, "CERT-DELETE", "Person", business),
      );
    } finally {
      setBusy(false);
    }
  };
  // Whoever may record certifications (the `certifications` permission), but not on their own
  // page (the database refuses it), except an admin (Derek, 2026-12-24, audit D9).
  const changer = canChangeCertsOf(me, person.id, loaded.m.people, loaded.m.certsOn);
  const rowButtons = (c: Cert) =>
    changer ? (
      <span className="inline-flex flex-wrap justify-end gap-3">
        <Button variant="neutral" onClick={() => void navigate(paths.changeCert(person.id, c.id))}>
          Change
        </Button>
        <Button
          variant="neutral"
          onClick={() => {
            setDeleteError(null);
            setAsking(c);
          }}
        >
          Delete
        </Button>
      </span>
    ) : null;
  const dialog = asking ? (
    <ConfirmDialog
      title={`Delete ${person.fullName}'s ${kindName(asking.kindId)}?`}
      message={`${person.fullName}'s ${kindName(asking.kindId)} certification is deleted for good. To show it ran out, change its expiry date instead.`}
      confirmLabel="Delete certification"
      busy={busy}
      onConfirm={() => void remove(asking)}
      onCancel={() => setAsking(null)}
    >
      {deleteError ? <ErrorBox error={deleteError} /> : null}
    </ConfirmDialog>
  ) : null;

  const readable = canReadCertsOf(me, person.id, loaded.m.certsOn);
  const list =
    !readable ? (
      <FormMessage>{hiddenCertsMessage(person.fullName)}</FormMessage>
    ) : certs.length === 0 ? (
      <FormMessage>
        {changer
          ? `${person.fullName} holds no certifications yet. Add the first one.`
          : editor
            ? `${person.fullName} holds no certifications yet.`
            : "You hold no certifications yet."}
      </FormMessage>
    ) : layout === "touch" ? (
      <ListCards>
        {certs.map((c) => {
          const b = certBadge(c.issuedOn, c.expiresOn, loaded.today);
          return (
            <ListCard
              key={c.id}
              testId="cert-card"
              title={<span className="[overflow-wrap:anywhere]">{kindName(c.kindId)}</span>}
              badge={<StatusBadge tone={b.tone} label={b.label} />}
              facts={`Issued ${showDay(c.issuedOn)} · Expires ${expires(c)}`}
              actions={rowButtons(c)}
            />
          );
        })}
      </ListCards>
    ) : (
      <ListTable head={changer ? ["Certification", "Status", "Issued", "Expires", ""] : ["Certification", "Status", "Issued", "Expires"]}>
        {certs.map((c) => {
          const b = certBadge(c.issuedOn, c.expiresOn, loaded.today);
          return (
            <tr key={c.id} data-testid="cert-row">
              <ListCell className="[overflow-wrap:anywhere]">{kindName(c.kindId)}</ListCell>
              <ListCell>
                <StatusBadge tone={b.tone} label={b.label} />
              </ListCell>
              <ListCell>{showDay(c.issuedOn)}</ListCell>
              <ListCell>{expires(c)}</ListCell>
              {changer ? <ListCell className="text-right">{rowButtons(c)}</ListCell> : null}
            </tr>
          );
        })}
      </ListTable>
    );

  return (
    <>
      {personActs.notice}
      <DetailPage
        title={person.fullName}
        badge={<StatusBadge tone={pb.tone} label={pb.label} testId="person-status" />}
        testId="screen-person"
        actions={
          <>
            {personActs.buttons}
            {changer ? (
              <Button variant="main" onClick={() => void navigate(paths.addCert(person.id))}>
                Add certification
              </Button>
            ) : null}
          </>
        }
        facts={[
          { label: "Role", value: roleWords(person.role) },
          { label: "Certifications", value: certSummary(readable, certs, loaded.today) },
        ]}
        tabs={[
          { id: "certifications", label: "Certifications", content: list },
          { id: "permissions", label: "Permissions", content: <PersonPermissions person={person} myRole={me.role} business={business} /> },
          ...(canSetMenu(me.role) ? [{ id: "menu", label: "Menu", content: <PersonMenu person={person} business={business} /> }] : []),
        ]}
      />
      {dialog}
      {personActs.dialog}
    </>
  );
}
/**
 * Training matrix (List page): one row per person, one column per kind in use, each cell Valid /
 * Expires soon / Expired, blank when not held. On touch, one card per person listing what they
 * hold. Filter: show only expired or expiring. Someone who can't see other people's certifications
 * (a tech, or an office person with the permission off; audit D5) sees only their own row.
 */
export function TrainingMatrix() {
  const { me } = useMe();
  const { loaded, reload } = useMatrix("Training matrix", "MATRIX-LOAD");
  const [onlyProblems, setOnlyProblems] = useState(false);

  const notReady = NotReady({ loaded, retry: () => void reload() });
  const ready = loaded.status === "ready" && me ? loaded : null;
  const kinds = ready ? ready.m.kinds.filter((k) => !k.archived) : [];
  const problem = (c: Cert) => {
    const s = ready ? certState(c.issuedOn, c.expiresOn, ready.today) : "valid";
    return s === "expired" || s === "soon";
  };
  const people = ready && me
    ? visiblePeople(ready.m.people, me.role, me.userId)
        .filter((p) => canReadCertsOf(me, p.id, ready.m.certsOn))
        .map((p) => ({
          p,
          certs: ready.m.certs.filter((c) => c.userId === p.id && kinds.some((k) => k.id === c.kindId)),
        }))
        .filter((r) => !onlyProblems || r.certs.some(problem))
    : [];
  const cell = (r: { certs: Cert[] }, kindId: string) => {
    const c = r.certs.find((x) => x.kindId === kindId);
    if (!c || !ready || (onlyProblems && !problem(c))) return null;
    const b = matrixBadge(c.issuedOn, c.expiresOn, ready.today);
    return <StatusBadge tone={b.tone} label={b.label} />;
  };

  const empty =
    notReady ??
    (kinds.length === 0 ? (
      <FormMessage>No certification types yet. Add them under Certification types.</FormMessage>
    ) : people.length === 0 ? (
      <FormMessage>{onlyProblems ? noProblemsMessage(ready?.m.certsOn ?? false) : "No people yet."}</FormMessage>
    ) : undefined);

  return (
    <ListPage
      title="Training matrix"
      testId="screen-matrix"
      search={
        // Not in the intro: that is a <p>, and a tick box is a block.
        <div className="text-body text-text-muted">
          <CheckboxField
            id="matrix-only-problems"
            label="Show only expired or expiring"
            checked={onlyProblems}
            onChange={(e) => setOnlyProblems(e.target.checked)}
          />
        </div>
      }
      empty={empty}
      table={
        <ListTable head={["Name", ...kinds.map((k) => k.name)]}>
          {people.map((r) => (
            <tr key={r.p.id} data-testid="matrix-row">
              <ListCell>
                <Link to={paths.person(r.p.id)} className="text-text underline underline-offset-4">
                  {r.p.fullName}
                </Link>
              </ListCell>
              {kinds.map((k) => (
                <ListCell key={k.id}>{cell(r, k.id)}</ListCell>
              ))}
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {people.map((r) => (
            <ListCard
              key={r.p.id}
              testId="matrix-card"
              title={
                <Link to={paths.person(r.p.id)} className="text-text underline underline-offset-4">
                  {r.p.fullName}
                </Link>
              }
              facts={
                r.certs.length === 0 ? (
                  "No certifications"
                ) : (
                  <ul className="m-0 flex list-none flex-col gap-2 p-0">
                    {kinds
                      .filter((k) => r.certs.some((c) => c.kindId === k.id && (!onlyProblems || problem(c))))
                      .map((k) => (
                        <li key={k.id} className="flex flex-wrap items-center justify-between gap-2">
                          <span>{k.name}</span>
                          {cell(r, k.id)}
                        </li>
                      ))}
                  </ul>
                )
              }
            />
          ))}
        </ListCards>
      }
    />
  );
}

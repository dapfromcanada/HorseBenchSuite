import { useCallback } from "react";
import { Link, useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { loadBadges, loadKeys, loadPeople, loadScans, loadStations, useCanManage, useLoad } from "./data";
import { paths } from "./paths";
import { kindWords, SCREEN_WORDS, whenWords } from "./rules";

export function Note({ children, testId }: { children: React.ReactNode; testId?: string }) {
  return (
    <p data-testid={testId} className="m-0 text-body text-text-muted">
      {children}
    </p>
  );
}

/**
 * Stations (SPEC "Screens": List page): name, status, place, kind, live keys, last scan; then the
 * Badges list (person, code). Add station (main button) and Set badge only for people who may
 * manage stations; a tech sees the list only (the database is the real lock).
 */
export function StationsList() {
  const can = useCanManage();
  const navigate = useNavigate();
  const load = useCallback(async () => {
    const [stations, keys, badges, people, scans] = await Promise.all([loadStations(), loadKeys(), loadBadges(), loadPeople(), loadScans({ limit: 200 })]);
    return { stations, keys, badges, people, scans };
  }, []);
  const { state, reload } = useLoad(load, "STATIONS-LIST", "Stations", "We couldn't find the stations.", 15000);

  const actions = (
    <>
      <Button variant="neutral" onClick={() => void navigate(paths.live)}>
        Open live board
      </Button>
      {can ? (
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.setBadge)}>
            Set badge
          </Button>
          <Button variant="main" onClick={() => void navigate(paths.addStation)}>
            Add station
          </Button>
        </>
      ) : null}
    </>
  );

  if (state.status !== "ready") {
    return (
      <ListPage
        title="Stations"
        testId="screen-stations"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : null}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }
  const { stations, keys, badges, people, scans } = state.data;
  const liveKeys = (id: string) => keys.filter((k) => k.station_id === id && !k.revoked_at).length;
  const lastScan = (id: string) => scans.find((s) => s.station_id === id)?.scanned_at ?? null;
  const name = (id: string) => people.find((p) => p.user_id === id)?.full_name ?? "";
  const badge = (archived: string | null) =>
    archived ? <StatusBadge tone="neutral" label="Archived" /> : <StatusBadge tone="done" label="In use" />;
  const link = (id: string, n: string) => (
    <Link to={paths.station(id)} className="text-text underline underline-offset-4">
      {n}
    </Link>
  );

  const badgeList = (
    <section className="flex flex-col gap-4" data-testid="badges">
      <h2 className="m-0 text-section font-semibold text-text">Badges</h2>
      {badges.length === 0 ? (
        <Note testId="badges-empty">{SCREEN_WORDS.noBadges}</Note>
      ) : (
        <ListTable head={["Person", "Code"]}>
          {badges.map((b) => (
            <tr key={b.id} data-testid="badge-row">
              <ListCell>{name(b.person_id)}</ListCell>
              <ListCell>{b.code}</ListCell>
            </tr>
          ))}
        </ListTable>
      )}
    </section>
  );

  return (
    <ListPage
      title="Stations"
      testId="screen-stations"
      actions={actions}
      empty={stations.length === 0 ? <Note testId="stations-empty">{SCREEN_WORDS.noStations}</Note> : undefined}
      footer={badgeList}
      table={
        <ListTable head={["Name", "Status", "Place", "Kind", "Live keys", "Last scan"]}>
          {stations.map((s) => (
            <tr key={s.id} data-testid="station-row">
              <ListCell>{link(s.id, s.name)}</ListCell>
              <ListCell>{badge(s.archived_at)}</ListCell>
              <ListCell>{s.place ?? ""}</ListCell>
              <ListCell>{kindWords(s.kind)}</ListCell>
              <ListCell className="text-right">{can ? liveKeys(s.id) : ""}</ListCell>
              <ListCell>{whenWords(lastScan(s.id))}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {stations.map((s) => (
            <ListCard
              key={s.id}
              testId="station-card"
              title={link(s.id, s.name)}
              badge={badge(s.archived_at)}
              facts={[kindWords(s.kind), s.place ?? "", lastScan(s.id) ? `Last scan ${whenWords(lastScan(s.id))}` : ""].filter(Boolean).join(" · ")}
            />
          ))}
        </ListCards>
      }
    />
  );
}

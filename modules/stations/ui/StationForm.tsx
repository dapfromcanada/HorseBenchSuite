import { useState } from "react";
import { useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { addStation, saveError, useMe } from "./data";
import { paths } from "./paths";
import { stationProblems } from "./rules";

/** Add station (Form): name, place, kind. Admin, or the stations switch; the database checks again. */
export function StationForm() {
  const { business } = useMe();
  const navigate = useNavigate();
  const [name, setName] = useState("");
  const [place, setPlace] = useState("");
  const [kind, setKind] = useState("scan_point");
  const [touched, setTouched] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const problems = stationProblems(name, place);

  const save = async () => {
    setTouched(true);
    if (problems.name || problems.place) return;
    setSaving(true);
    setError(null);
    const { id, error: e } = await addStation(name, place, kind);
    setSaving(false);
    if (e || !id) {
      setError(saveError(e, "station", "STATION-ADD", "Add station", business));
      return;
    }
    void navigate(paths.station(id));
  };

  return (
    <FormPage
      title="Add station"
      testId="screen-add-station"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.stations)}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={saving}>
            {saving ? "Saving…" : "Save station"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Field id="station-name" label="Name (required)" value={name} maxLength={60} onChange={(e) => setName(e.target.value)}
        onBlur={() => setTouched(true)} error={touched ? problems.name : null} />
      <Field id="station-place" label="Place" value={place} maxLength={60} onChange={(e) => setPlace(e.target.value)}
        error={touched ? problems.place : null} />
      <SelectField id="station-kind" label="Kind" placeholder="Choose a kind" value={kind} onChange={(e) => setKind(e.target.value)}
        options={[{ value: "scan_point", label: "Scan point" }, { value: "kiosk", label: "Kiosk" }]} />
    </FormPage>
  );
}

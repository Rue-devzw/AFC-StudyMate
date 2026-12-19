import { useEffect, useState, type FormEvent } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";
import { series, labels, monday, localDate, type Unit } from "./domain";
type Church = { id: string; name: string; location: string; timezone: string };
type Class = {
  id: string;
  church_id: string;
  name: string;
  series: string;
  description: string;
  meeting_day: number;
  meeting_time: string;
};
export function Staff({
  cloud,
  index,
  run,
}: {
  cloud: SupabaseClient;
  index: { units: Unit[] };
  run: (fn: () => Promise<void>) => Promise<void>;
}) {
  const [churches, setChurches] = useState<Church[]>([]);
  const [classes, setClasses] = useState<Class[]>([]);
  const [regional, setRegional] = useState(false);
  const [adminChurches, setAdminChurches] = useState<string[]>([]);
  const [summaries, setSummaries] = useState<Record<string, string>>({});
  const [userId, setUserId] = useState("");
  const [revision, setRevision] = useState(0);
  const [lessonId, setLessonId] = useState("");
  const [notes, setNotes] = useState("");
  const [classId, setClassId] = useState("");
  const [classSeries, setClassSeries] = useState("search");
  useEffect(() => {
    void run(async () => {
      const {
        data: { user },
      } = await cloud.auth.getUser();
      if (!user) throw Error("Sign in to use staff tools");
      setUserId(user.id);
      const regionalRow = await cloud
        .from("regional_staff")
        .select("role")
        .eq("user_id", user.id);
      if (regionalRow.error) throw regionalRow.error;
      const isRegional = (regionalRow.data ?? []).some(
        (x) => x.role === "administrator",
      );
      setRegional(isRegional);
      const c = await cloud.from("churches").select("*");
      if (c.error) throw c.error;
      setChurches(c.data ?? []);
      const a = await cloud
        .from("church_administrators")
        .select("church_id")
        .eq("user_id", user.id);
      setAdminChurches((a.data ?? []).map((r) => r.church_id));
      const t = await cloud
        .from("class_teachers")
        .select("class_id")
        .eq("user_id", user.id);
      const g = await cloud.from("classes").select("*");
      if (g.error) throw g.error;
      const allowed = (g.data ?? []).filter(
        (x) =>
          isRegional ||
          (a.data ?? []).some((r) => r.church_id === x.church_id) ||
          (t.data ?? []).some((r) => r.class_id === x.id),
      );
      setClasses(allowed);
    });
  }, [cloud, revision]);
  async function create(
    e: FormEvent<HTMLFormElement>,
    table: string,
    fields: string[],
  ) {
    e.preventDefault();
    const form = e.currentTarget;
    const fd = new FormData(form);
    await run(async () => {
      const row = Object.fromEntries(fields.map((k) => [k, fd.get(k)]));
      const { error } = await cloud.from(table).insert(row);
      if (error) throw error;
      form.reset();
      setRevision((x) => x + 1);
    });
  }
  return (
    <>
      <h1>Staff workspace</h1>
      <p>
        Shared schedules, preparation, and private class summaries. No
        attendance, assignments, or named study reports.
      </p>
      <div className="grid">
        {classes.map((c) => (
          <section className="card" key={c.id}>
            <h2>{c.name}</h2>
            <p>
              {churches.find((x) => x.id === c.church_id)?.name} ·{" "}
              {labels[c.series as keyof typeof labels]}
            </p>
            <form
              onSubmit={(e) => {
                e.preventDefault();
                const fd = new FormData(e.currentTarget);
                void run(async () => {
                  const { error } = await cloud.rpc("update_class_details", {
                    class_id: c.id,
                    description: fd.get("description"),
                    meeting_day: Number(fd.get("meeting_day")),
                    meeting_time: fd.get("meeting_time"),
                  });
                  if (error) throw error;
                  setRevision((x) => x + 1);
                });
              }}
            >
              <label>
                Public description
                <textarea name="description" defaultValue={c.description} />
              </label>
              <p>
                Meeting day: {c.series === "discovery" ? "Wednesday" : "Sunday"}
              </p>
              <input type="hidden" name="meeting_day" value={c.meeting_day} />
              <label>
                Meeting time
                <input
                  name="meeting_time"
                  type="time"
                  defaultValue={c.meeting_time.slice(0, 5)}
                  required
                />
              </label>
              <button>Save class details</button>
            </form>
            <button
              className="secondary"
              onClick={() =>
                void run(async () => {
                  const { data, error } = await cloud.rpc(
                    "class_study_summary",
                    { class_id: c.id, study_date: monday() },
                  );
                  if (error) throw error;
                  setSummaries((x) => ({ ...x, [c.id]: data }));
                })
              }
            >
              View current class summary
            </button>
            {summaries[c.id] && <p role="status">{summaries[c.id]}</p>}
          </section>
        ))}
      </div>
      <section className="card">
        <h2>Teacher preparation</h2>
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void run(async () => {
              const { error } = await cloud.from("teacher_preparation").upsert({
                class_id: classId,
                lesson_id: lessonId,
                author_id: userId,
                notes,
              });
              if (error) throw error;
            });
          }}
        >
          <label>
            Class
            <select
              value={classId}
              required
              onChange={(e) => setClassId(e.target.value)}
            >
              <option value="">Choose class</option>
              {classes.map((c) => (
                <option value={c.id} key={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </label>
          <label>
            Lesson
            <select
              value={lessonId}
              required
              onChange={(e) => setLessonId(e.target.value)}
            >
              <option value="">Choose lesson</option>
              {index.units
                .flatMap((u) => u.lessons)
                .map((l) => (
                  <option value={l.id} key={l.id}>
                    {l.title}
                  </option>
                ))}
            </select>
          </label>
          <button
            type="button"
            className="secondary"
            onClick={() =>
              void run(async () => {
                const { data, error } = await cloud
                  .from("teacher_preparation")
                  .select("notes")
                  .eq("class_id", classId)
                  .eq("lesson_id", lessonId)
                  .eq("author_id", userId)
                  .maybeSingle();
                if (error) throw error;
                setNotes(data?.notes ?? "");
              })
            }
          >
            Load my preparation
          </button>
          <label>
            Preparation notes
            <textarea
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
            />
          </label>
          <button>Save preparation</button>
        </form>
      </section>
      {adminChurches.length > 0 && (
        <section className="card">
          <h2>Create a class</h2>
          <p>
            Church administrators create classes within churches they manage.
          </p>
          <form
            onSubmit={(e) =>
              void create(e, "classes", [
                "church_id",
                "name",
                "series",
                "meeting_day",
                "meeting_time",
              ])
            }
          >
            <label>
              Church
              <select name="church_id" required>
                {churches
                  .filter((c) => adminChurches.includes(c.id))
                  .map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
              </select>
            </label>
            <label>
              Class name
              <input name="name" required />
            </label>
            <label>
              Series
              <select
                name="series"
                value={classSeries}
                onChange={(e) => setClassSeries(e.target.value)}
              >
                {series
                  .filter((s) => s !== "daybreak")
                  .map((s) => (
                    <option key={s} value={s}>
                      {labels[s]}
                    </option>
                  ))}
              </select>
            </label>
            <p>
              Meeting day:{" "}
              {classSeries === "discovery" ? "Wednesday" : "Sunday"}
            </p>
            <input
              type="hidden"
              name="meeting_day"
              value={classSeries === "discovery" ? 3 : 7}
            />
            <label>
              Meeting time
              <input
                name="meeting_time"
                type="time"
                required
                defaultValue="09:00"
              />
            </label>
            <button>Create class</button>
          </form>
          <h3>Assign a teacher</h3>
          <form
            onSubmit={(e) =>
              void create(e, "class_teachers", ["class_id", "user_id"])
            }
          >
            <label>
              Class
              <select name="class_id">
                {classes
                  .filter((c) => adminChurches.includes(c.church_id))
                  .map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
              </select>
            </label>
            <label>
              Teacher account ID
              <input name="user_id" required />
            </label>
            <button>Assign teacher</button>
          </form>
        </section>
      )}
      {regional && (
        <>
          <section className="card">
            <h2>Official church directory</h2>
            <form
              onSubmit={(e) =>
                void create(e, "churches", ["name", "location", "timezone"])
              }
            >
              <label>
                Church name
                <input name="name" required />
              </label>
              <label>
                Location
                <input name="location" required />
              </label>
              <label>
                Timezone
                <input name="timezone" defaultValue="Africa/Harare" required />
              </label>
              <button>Create official listing</button>
            </form>
            <h3>Appoint church administrator</h3>
            <form
              onSubmit={(e) =>
                void create(e, "church_administrators", [
                  "church_id",
                  "user_id",
                ])
              }
            >
              <label>
                Church
                <select name="church_id">
                  {churches.map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Administrator account ID
                <input name="user_id" required />
              </label>
              <button>Appoint administrator</button>
            </form>
          </section>
          <section className="card">
            <h2>Publish SEAR calendar</h2>
            <p>
              Weekly lesson dates use Monday as the week key. Daybreak uses its
              actual date. Every church receives the same lessons.
            </p>
            <form
              onSubmit={(e) => {
                e.preventDefault();
                const fd = new FormData(e.currentTarget);
                void run(async () => {
                  const s = String(fd.get("series"));
                  let date = String(fd.get("study_date"));
                  if (s !== "daybreak")
                    date = monday(new Date(`${date}T12:00:00`));
                  const { error } = await cloud.from("sear_schedule").upsert({
                    series: s,
                    study_date: date,
                    lesson_id: fd.get("lesson_id"),
                  });
                  if (error) throw error;
                });
              }}
            >
              <label>
                Series
                <select name="series">
                  {series.map((s) => (
                    <option key={s} value={s}>
                      {labels[s]}
                    </option>
                  ))}
                </select>
              </label>
              <label>
                Date
                <input
                  name="study_date"
                  type="date"
                  required
                  defaultValue={localDate()}
                />
              </label>
              <label>
                Lesson
                <select name="lesson_id">
                  {index.units
                    .flatMap((u) => u.lessons)
                    .map((l) => (
                      <option key={l.id} value={l.id}>
                        {l.title}
                      </option>
                    ))}
                </select>
              </label>
              <button>Publish current lesson</button>
            </form>
          </section>
          <section className="card">
            <h2>Approved curriculum import</h2>
            <p>
              Import reviewed JSON curriculum units. Source wording is
              preserved; regional staff publish the approved version.
            </p>
            <form
              onSubmit={(e) => {
                e.preventDefault();
                const form = e.currentTarget;
                const file = (
                  form.elements.namedItem("file") as HTMLInputElement
                ).files?.[0];
                void run(async () => {
                  if (!file) throw Error("Choose a curriculum unit JSON file");
                  const lessons = JSON.parse(await file.text());
                  if (!Array.isArray(lessons) || !lessons.length)
                    throw Error("Expected a non-empty lesson array");
                  const u = lessons[0];
                  const { error: unitError } = await cloud
                    .from("curriculum_units")
                    .upsert({
                      id: u.unitId,
                      series: u.series,
                      title: u.unitId,
                      source_url: u.sourceUrl,
                      published: true,
                    });
                  if (unitError) throw unitError;
                  const { error } = await cloud.from("lessons").upsert(
                    lessons.map((l) => ({
                      id: l.id,
                      unit_id: l.unitId,
                      series: l.series,
                      title: l.title,
                      source_url: l.sourceUrl,
                      content: l,
                      published: true,
                    })),
                  );
                  if (error) throw error;
                });
              }}
            >
              <label>
                Reviewed unit file
                <input
                  name="file"
                  type="file"
                  accept="application/json"
                  required
                />
              </label>
              <button>Import and publish reviewed unit</button>
            </form>
          </section>
          <section className="card">
            <h2>Publish English narration</h2>
            <form
              onSubmit={(e) => {
                e.preventDefault();
                const form = e.currentTarget;
                const fd = new FormData(form);
                const file = (
                  form.elements.namedItem("audio") as HTMLInputElement
                ).files?.[0];
                void run(async () => {
                  if (!file) throw Error("Choose an audio file");
                  const id = String(fd.get("lesson_id"));
                  const path = `${id}/${crypto.randomUUID()}.${file.name.split(".").pop()}`;
                  const { error: uploadError } = await cloud.storage
                    .from("study-audio")
                    .upload(path, file);
                  if (uploadError) throw uploadError;
                  const { error } = await cloud.from("narrations").upsert({
                    lesson_id: id,
                    storage_path: path,
                    language: "en",
                    published: true,
                  });
                  if (error) throw error;
                });
              }}
            >
              <label>
                Lesson
                <select name="lesson_id">
                  {index.units
                    .flatMap((u) => u.lessons)
                    .map((l) => (
                      <option key={l.id} value={l.id}>
                        {l.title}
                      </option>
                    ))}
                </select>
              </label>
              <label>
                English recording
                <input name="audio" type="file" accept="audio/*" required />
              </label>
              <button>Publish narration</button>
            </form>
          </section>
        </>
      )}
    </>
  );
}

import { Settings, type Section } from "./Settings";
import { Today, BookMark, Icon } from "./Today";
import { Scripture, PassageReader } from "./PassageReader";
import { citations, label, type Passage } from "./scripture";
import { useEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { type SupabaseClient } from "@supabase/supabase-js";
import {
  series,
  labels,
  createProfile,
  follow,
  catchUp,
  localDate,
  scheduledDate,
  effectiveSchedule,
  type Profile,
  type Lesson,
  type Unit,
  type Schedule,
} from "./domain";
import {
  Vault,
  meta,
  setMeta,
  packs,
  loadUnit,
  download,
  downloadBible,
  removePack,
} from "./storage";
import {
  client,
  configured,
  sync,
  calendar,
  remoteProfiles,
  publishedLessons,
} from "./cloud";
import { Staff } from "./Staff";
import { Bible } from "./Bible";
import { Reader, numberOf } from "./LessonReader";
export type Index = {
  units: Unit[];
  bibles: {
    id: string;
    title: string;
    path: string;
    sha256: string;
    bytes: number;
  }[];
};
const tabs = [
  "Today",
  "Study",
  "Catch-up",
  "Bible",
  "My Study",
  "Churches",
  "Settings",
] as const;
export function App() {
  const [section, setSection] = useState<Section>();
  const [vault, setVault] = useState<Vault>();
  const [profiles, setProfiles] = useState<
    Awaited<ReturnType<typeof Vault.list>>
  >([]);
  const [version, setVersion] = useState(0);
  const [index, setIndex] = useState<Index>({ units: [], bibles: [] });
  const [published, setSchedule] = useState<Schedule[]>([]);
  const schedule = useMemo(() => effectiveSchedule(published), [published]);
  const [day, setDay] = useState(localDate());
  useEffect(() => {
    const update = () => setDay(localDate());
    const timer = window.setInterval(update, 60000);
    document.addEventListener("visibilitychange", update);
    return () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", update);
    };
  }, []);
  const [tab, setTab] = useState<string>(
    new URLSearchParams(location.search).has("class") ? "Churches" : "Today",
  );
  const urlPassage = () =>
    citations(new URLSearchParams(location.search).get("passage") ?? "")[0];
  const [passage, setPassage] = useState<Passage | undefined>(urlPassage);
  const [downloadFiles, setDownloadFiles] = useState<Record<string, string[]>>(
    {},
  );
  const [guides, setGuides] = useState(false);
  const [initialGuide, setInitialGuide] = useState(false);
  const [lesson, setLesson] = useState<Lesson>();
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [busy, setBusy] = useState(false);
  const [downloaded, setDownloaded] = useState<string[]>([]);
  const [online, setOnline] = useState(navigator.onLine);
  const [staff, setStaff] = useState(false);
  const active = useRef<Vault | undefined>(vault);
  active.current = vault;
  const cloud = useMemo(
    () => client(vault?.data.profile.id ?? "public"),
    [vault?.data.profile.id],
  );
  const p = vault?.data.profile;
  const redraw = () => setVersion((n) => n + 1);
  async function run(action: () => Promise<void>) {
    setError("");
    setBusy(true);
    try {
      await action();
      redraw();
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    } finally {
      setBusy(false);
    }
  }
  async function save() {
    if (vault) {
      await vault.save();
      redraw();
    }
  }
  async function refreshPacks() {
    const ids = await packs();
    setDownloadFiles(
      Object.fromEntries(
        await Promise.all(
          ids.map(async (id) => [
            id,
            (await meta<string[]>("files:" + id)) ?? [],
          ]),
        ),
      ),
    );
    setDownloaded(ids);
  }
  useEffect(() => {
    let cancelled = false;
    void (async () => {
      try {
        const rows = await Vault.list();
        if (cancelled) return;
        setProfiles(rows);
        if (!rows.length) {
          const guest = new Vault({
            profile: createProfile("Guest"),
            records: [],
            memberships: [],
          });
          await guest.save();
          if (!cancelled) setVault(guest);
        }
        const cached = await meta<Index>("index");
        if (cached && !cancelled) setIndex(cached);
        const saved = await meta<Schedule[]>("schedule");
        if (saved && !cancelled) setSchedule(saved);
        try {
          if (cached && !navigator.onLine) {
            await refreshPacks();
            return;
          }
          const r = await fetch("/catalog/index.json");
          if (!r.ok)
            throw Error("Run the curriculum export before starting StudyMate");
          const data = await r.json();
          await setMeta("index", data);
          if (!cancelled) setIndex(data);
        } catch (e) {
          if (!cached && !cancelled) setError(String(e));
        }
        if (!cancelled) await refreshPacks();
      } catch (e) {
        if (!cancelled) setError(String(e));
      }
    })();
    return () => {
      cancelled = true;
    };
  }, []);
  useEffect(() => {
    const on = () => setOnline(navigator.onLine);
    window.addEventListener("online", on);
    window.addEventListener("offline", on);
    return () => {
      window.removeEventListener("online", on);
      window.removeEventListener("offline", on);
    };
  }, []);
  useEffect(() => {
    if (!cloud || !online) return;
    let cancelled = false;
    void calendar(cloud)
      .then(async (s) => {
        await setMeta("schedule", s);
        if (!cancelled) setSchedule(s);
      })
      .catch((e) => {
        if (!cancelled) setError(e.message);
      });
    return () => {
      cancelled = true;
    };
  }, [cloud, online, tab]);
  useEffect(() => {
    if (!cloud || !online) return;
    let cancelled = false;
    void (async () => {
      try {
        const published = await publishedLessons(cloud);
        if (!published?.length) return;
        const grouped = new Map<string, Lesson[]>();
        for (const row of published) {
          const l = row.content as Lesson;
          (
            grouped.get(row.unit_id) ??
            (grouped.set(row.unit_id, []), grouped.get(row.unit_id)!)
          ).push(l);
        }
        const remote: Unit[] = [];
        for (const [id, lessons] of grouped) {
          lessons.sort((a, b) => a.order - b.order);
          const bytes = new TextEncoder().encode(JSON.stringify(lessons));
          const hash = Array.from(
            new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
          )
            .map((x) => x.toString(16).padStart(2, "0"))
            .join("");
          await setMeta(`published:${id}`, lessons);
          remote.push({
            id,
            series: lessons[0].series,
            title: id,
            path: `published:${id}`,
            sha256: hash,
            bytes: bytes.length,
            lessons: lessons.map((l) => ({
              id: l.id,
              title: l.title,
              order: l.order,
              reading: l.references.join("; "),
              guide: l.guide,
              studentPdf: l.studentPdf,
            })),
            files: [],
          });
        }
        if (cancelled) return;
        setIndex((previous) => {
          const updated = {
            ...previous,
            units: [
              ...previous.units.filter((u) => !grouped.has(u.id)),
              ...remote.map((u) => ({
                ...u,
                title:
                  previous.units.find((x) => x.id === u.id)?.title ?? u.title,
                files:
                  previous.units.find((x) => x.id === u.id)?.files ?? u.files,
              })),
            ],
          };
          void setMeta("index", updated);
          return updated;
        });
      } catch (e) {
        if (!cancelled) setError(String(e));
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [cloud, online, tab]);
  useEffect(() => {
    if (!vault || !cloud) return;
    let cancelled = false;
    const {
      data: { subscription },
    } = cloud.auth.onAuthStateChange(() => {
      if (!cancelled) redraw();
    });
    void (async () => {
      const user = (await cloud.auth.getUser()).data.user;
      if (!user) return;
      const [regional, admins, teachers] = await Promise.all(
        ["regional_staff", "church_administrators", "class_teachers"].map((t) =>
          cloud.from(t).select("*").eq("user_id", user.id),
        ),
      );
      if (!cancelled) {
        const authorised = [regional, admins, teachers].some(
          (r) => (r.data ?? []).length > 0,
        );
        setStaff(authorised);
        if (
          authorised &&
          !vault.data.profile.guidePreferenceSet &&
          !vault.data.profile.showGuides
        ) {
          vault.data.profile.showGuides = true;
          await vault.save();
          redraw();
        }
      }
    })();
    return () => {
      cancelled = true;
      subscription.unsubscribe();
      setStaff(false);
    };
  }, [cloud, vault, version]);
  useEffect(() => {
    const id = new URLSearchParams(location.search).get("lesson");
    if (id && index.units.length && vault && lesson?.id !== id)
      void run(async () => {
        await openLesson(id, false);
      });
  }, [index.units, vault?.data.profile.id]);
  useEffect(() => {
    if (!p) return;
    document.documentElement.dataset.theme = p.theme;
    document.documentElement.dataset.colour = p.colour;
    // Keep navigation and controls usable while scaling the reading text fully.
    document.documentElement.style.setProperty(
      "--reading-scale",
      String(p.textSize),
    );
  }, [p?.theme, p?.colour, p?.textSize, version]);
  useEffect(() => {
    if (!vault) return;
    const lock = async () => {
      if (
        document.visibilityState === "hidden" &&
        (await Vault.list()).find((x) => x.id === vault.data.profile.id)?.locked
      ) {
        window.speechSynthesis?.cancel();
        setLesson(undefined);
        setVault(undefined);
        setProfiles(await Vault.list());
      }
    };
    document.addEventListener("visibilitychange", lock);
    return () => document.removeEventListener("visibilitychange", lock);
  }, [vault]);
  // Browser reminders run only while the app is open; mobile schedules system notifications.
  useEffect(() => {
    if (!p) return;
    const timer = window.setInterval(() => {
      if (!("Notification" in window) || Notification.permission !== "granted")
        return;
      const now = new Date();
      const hhmm = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`;
      for (const s of series) {
        if (
          p.reminders[s] !== hhmm ||
          !p.following[s] ||
          (s !== "daybreak" && now.getDay() !== (s === "discovery" ? 3 : 0))
        )
          continue;
        const key = `reminder:${p.id}:${s}:${localDate()}`;
        void meta<boolean>(key).then((done) => {
          if (done) return;
          const entry = schedule.find(
            (x) => x.series === s && x.study_date === scheduledDate(s),
          );
          const title =
            index.units
              .flatMap((u) => u.lessons)
              .find((l) => l.id === entry?.lesson_id)?.title ?? labels[s];
          new Notification(`${p.name} · ${title}`, {
            body: "Your study reminder",
          });
          void setMeta(key, true);
        });
      }
    }, 15000);
    return () => clearInterval(timer);
  }, [p, version, schedule, index]);
  const returnY = useRef(0);
  const request = useRef(0);
  function showPassage(p: Passage, translation?: string) {
    const url = new URL(location.href);
    url.searchParams.set("passage", label(p));
    if (translation) url.searchParams.set("translation", translation);
    history.pushState({ preview: true }, "", url);
    setPassage(p);
  }
  function dismissPassage() {
    if (!passage) return;
    setPassage(undefined);
    if (history.state?.preview) history.back();
    else {
      const url = new URL(location.href);
      url.searchParams.delete("passage");
      url.searchParams.delete("translation");
      history.replaceState(history.state, "", url);
    }
  }
  useEffect(() => {
    const onPop = () => {
      setPassage(urlPassage());
      const id = new URLSearchParams(location.search).get("lesson");
      if (id && lesson?.id !== id && vault)
        void run(() => openLesson(id, false));
      else if (!id && lesson) {
        setLesson(undefined);
        window.requestAnimationFrame(() => window.scrollTo(0, returnY.current));
      }
    };
    window.addEventListener("popstate", onPop);
    return () => window.removeEventListener("popstate", onPop);
  }, [vault, lesson, index]);
  async function openLesson(id: string, push = true, guide = false) {
    const token = ++request.current;
    const unit = index.units.find((u) => u.lessons.some((l) => l.id === id));
    if (!unit) throw Error("This lesson is not in the published library");
    const data = await loadUnit(unit, online);
    if (!data)
      throw Error("Download this curriculum unit before studying offline");
    const found = data.find((l) => l.id === id);
    if (!found) throw Error("Lesson not found");
    if (cloud && online) {
      const { data: r } = await cloud
        .from("narrations")
        .select("storage_path")
        .eq("lesson_id", id)
        .maybeSingle();
      if (r)
        found.audio = cloud.storage
          .from("study-audio")
          .getPublicUrl(r.storage_path).data.publicUrl;
    }
    if (request.current !== token || active.current !== vault) return;
    if (!lesson) returnY.current = window.scrollY;
    setNotice("");
    setInitialGuide(guide);
    setLesson(found);
    if (push && lesson)
      history.replaceState(
        history.state,
        "",
        "?lesson=" + encodeURIComponent(id),
      );
    else if (push)
      history.pushState(
        { reader: true },
        "",
        "?lesson=" + encodeURIComponent(id),
      );
    if (!urlPassage()) window.scrollTo(0, 0);
  }
  function closeLesson() {
    ++request.current;
    window.speechSynthesis?.cancel();
    setPassage(undefined);
    window.scrollTo(0, 0);
    setLesson(undefined);
    history.replaceState(null, "", "/");
  }
  const completion = new Set(
    vault?.data.records
      .filter((r) => r.kind === "completion" && !r.deleted)
      .map((r) => r.id),
  );
  const metadata = index.units.flatMap((u) =>
    u.lessons.map((l) => ({ ...l, series: u.series })),
  );
  const currentIds = useMemo(() => {
    const monday = scheduledDate("search", new Date(day + "T12:00:00"));
    return new Set(
      schedule
        .filter(
          (r) => r.study_date === (r.series === "daybreak" ? day : monday),
        )
        .map((r) => r.lesson_id),
    );
  }, [schedule, day]);
  const unitPriority = (unit: Unit) =>
    unit.lessons.some((l) => currentIds.has(l.id))
      ? unit.series === p?.main
        ? 3
        : p?.following[unit.series]
          ? 2
          : 1
      : 0;
  const missing = p ? catchUp(schedule, p, completion) : [];
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<Lesson[]>([]);
  const [filter, setFilter] = useState<string>("all");
  const missingGuide = (u: Unit) =>
    downloaded.includes(u.id) &&
    (guides || !!p?.showGuides) &&
    u.files.some(
      (f) => f.type === "guide" && !downloadFiles[u.id]?.includes(f.path),
    );
  const guideMatches = (l: Unit["lessons"][number]) =>
    !!l.guide &&
    [numberOf(l.id), l.title, l.reading]
      .join(" ")
      .toLowerCase()
      .includes(query.trim().toLowerCase());
  async function searchLessons(e: FormEvent) {
    e.preventDefault();
    await run(async () => {
      const out: Lesson[] = [];
      for (const unit of index.units.filter(
        (u) => filter === "all" || u.series === filter,
      )) {
        const rows = (await loadUnit(unit, online)) ?? [];
        out.push(
          ...rows.filter((l) =>
            `${l.title} ${l.references.join(" ")} ${l.sections.map((s) => s.text).join(" ")} ${l.questions.join(" ")}`
              .toLowerCase()
              .includes(query.toLowerCase()),
          ),
        );
      }
      setResults(out.slice(0, 100));
      setNotice(
        !out.length
          ? online
            ? "No lessons found. Try a shorter phrase or choose another series."
            : "No matching lessons in your downloads."
          : `Search covers ${online ? "the full library" : "downloaded content only"}. Showing up to 100 matches.`,
      );
    });
  }
  if (!vault)
    return (
      <div className="welcome">
        <Brand />
        <h1>Your space to study</h1>
        <p>
          Choose a profile. Private journals and study history stay separate.
        </p>
        {error && (
          <p role="alert" className="error">
            {error}
          </p>
        )}
        {profiles.map((row) => (
          <form
            className="card"
            key={row.id}
            onSubmit={(e) => {
              e.preventDefault();
              const fd = new FormData(e.currentTarget);
              void run(async () => {
                setVault(await Vault.open(row.id, String(fd.get("pin") ?? "")));
              });
            }}
          >
            <h2>{row.name}</h2>
            {row.locked && (
              <label>
                Profile PIN
                <input
                  name="pin"
                  type="password"
                  inputMode="numeric"
                  autoComplete="off"
                  required
                />
              </label>
            )}
            <button disabled={busy}>Open {row.name}</button>
          </form>
        ))}
        <NewProfile
          busy={busy}
          onCreate={(name) =>
            run(async () => {
              const v = new Vault({
                profile: createProfile(name),
                records: [],
                memberships: [],
              });
              await v.save();
              setVault(v);
            })
          }
        />
      </div>
    );
  return (
    <div
      className={
        lesson ? "app lesson-open" : tab === "Bible" ? "app bible-open" : "app"
      }
    >
      <aside>
        <Brand />
        <nav aria-label="Main navigation">
          {tabs.map((t) => (
            <button
              key={t}
              aria-current={!lesson && tab === t ? "page" : undefined}
              onClick={() => {
                closeLesson();
                setTab(t);
                setSection(undefined);
                setError("");
                setNotice("");
              }}
            >
              <Icon name={t} />
              {t === "Catch-up"
                ? `Catch-up${missing.length ? ` (${missing.length})` : ""}`
                : t}
            </button>
          ))}
          {staff && (
            <button
              aria-current={tab === "Staff" ? "page" : undefined}
              onClick={() => {
                closeLesson();
                setTab("Staff");
              }}
            >
              Staff workspace
            </button>
          )}
        </nav>
        <div className="profile-switch">
          <span className="person">
            <Icon name="profile" />
            {p!.name}
          </span>
          <button
            className="secondary"
            onClick={() =>
              void run(async () => {
                closeLesson();
                setProfiles(await Vault.list());
                setVault(undefined);
              })
            }
          >
            Switch profile
          </button>
          <small>{online ? "Online" : "Offline · downloaded content"}</small>
        </div>
      </aside>
      <main>
        <header>
          <div className="eyebrow">
            Apostolic Faith Mission · Southern &amp; Eastern Africa
          </div>
          <span className="date">
            <Icon name="calendar" />
            {new Date().toLocaleDateString("en-GB", {
              weekday: "long",
              day: "numeric",
              month: "long",
            })}
          </span>
        </header>
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
        {notice && (
          <p className="notice" role="status">
            {notice}
          </p>
        )}
        {busy && tab !== "Settings" && <p role="status">Working…</p>}
        {passage && index.bibles.length > 0 && (
          <PassageReader
            packs={index.bibles}
            translation={
              index.bibles.find(
                (b) =>
                  b.id ===
                  new URLSearchParams(location.search).get("translation"),
              )?.id ?? p!.translation
            }
            passage={passage}
            onClose={dismissPassage}
          />
        )}
        {lesson ? (
          <Reader
            key={`${p!.id}:${lesson.id}`}
            lesson={lesson}
            initialGuide={initialGuide}
            units={index.units}
            navigate={(id) => run(() => openLesson(id))}
            busy={busy}
            vault={vault}
            onPassage={showPassage}
            onClose={() => {
              if (history.state?.reader) history.back();
              else {
                closeLesson();
                setTab("Study");
                setFilter(lesson.series);
              }
            }}
            onChange={redraw}
          />
        ) : (
          <>
            {tab === "Today" && (
              <Today
                onPassage={showPassage}
                profile={p!}
                units={index.units}
                schedule={schedule}
                completed={completion}
                missing={missing.length}
                downloaded={downloaded}
                online={online}
                open={(id) => void run(() => openLesson(id))}
                browse={(series) => {
                  setGuides(false);
                  setFilter(series ?? "all");
                  setQuery("");
                  setResults([]);
                  setTab("Study");
                  window.scrollTo(0, 0);
                }}
                navigate={(section) => {
                  if (section === "Settings") setSection("series");
                  setTab(section);
                  window.scrollTo(0, 0);
                }}
              />
            )}
            {tab === "Study" && (
              <>
                <h1>Study library</h1>
                <div className="library-views">
                  {[false, true].map((mode) => (
                    <button
                      key={String(mode)}
                      className={mode === guides ? "" : "secondary"}
                      aria-pressed={mode === guides}
                      onClick={() => {
                        setGuides(mode);
                        setResults([]);
                        setQuery("");
                        setFilter("all");
                      }}
                    >
                      <Icon name={mode ? "file" : "Bible"} />
                      {mode ? "Teacher guides" : "Lessons"}
                    </button>
                  ))}
                </div>
                <p>
                  {guides
                    ? "Search and Answer share a teacher guide. Unit downloads here include the guide."
                    : "Past, current, and future lessons are open to everyone."}
                </p>
                <form
                  className="search"
                  onSubmit={guides ? (e) => e.preventDefault() : searchLessons}
                >
                  <label>
                    {guides
                      ? "Find by lesson number, title or Scripture"
                      : "Search lesson text or Scripture reference"}
                    <input
                      value={query}
                      onChange={(e) => setQuery(e.target.value)}
                      required
                      type="search"
                    />
                  </label>
                  <label>
                    Series
                    <select
                      value={filter}
                      onChange={(e) => {
                        setFilter(e.target.value);
                        setResults([]);
                      }}
                    >
                      <option value="all">All series</option>
                      {series
                        .filter(
                          (s) =>
                            !guides ||
                            metadata.some((l) => l.series === s && l.guide),
                        )
                        .map((s) => (
                          <option key={s} value={s}>
                            {labels[s]}
                          </option>
                        ))}
                    </select>
                  </label>
                  {!guides && (
                    <button disabled={busy}>
                      <Icon name="search" />
                      Search
                    </button>
                  )}
                </form>
                {results.length > 0 && (
                  <section>
                    <h2>Search results</h2>
                    {results.map((l) => (
                      <button
                        className="lesson-link"
                        key={l.id}
                        onClick={() =>
                          void run(async () => {
                            await openLesson(l.id);
                          })
                        }
                      >
                        {l.title} <small>{labels[l.series]}</small>
                      </button>
                    ))}
                  </section>
                )}
                {guides &&
                  !metadata.some(
                    (l) =>
                      (filter === "all" || filter === l.series) &&
                      guideMatches(l),
                  ) && <p role="status">No matching guides.</p>}
                <div className="grid">
                  {index.units
                    .filter(
                      (u) =>
                        (filter === "all" || u.series === filter) &&
                        (!guides || u.lessons.some(guideMatches)),
                    )
                    .sort((a, b) => unitPriority(b) - unitPriority(a))
                    .map((unit) => (
                      <article className="card" key={unit.id}>
                        <span className="eyebrow">
                          {labels[unit.series]}
                          {unit.lessons.some((l) => currentIds.has(l.id)) &&
                            " · This week"}
                        </span>
                        <h2>{unit.title}</h2>
                        <p>
                          {unit.lessons.length} lessons ·{" "}
                          {Math.max(
                            0.1,
                            (unit.bytes -
                              unit.files
                                .filter(
                                  (f) =>
                                    !guides &&
                                    !p!.showGuides &&
                                    f.type === "guide",
                                )
                                .reduce((sum, f) => sum + f.bytes, 0)) /
                              1024 /
                              1024,
                          ).toFixed(1)}{" "}
                          MB
                          {!downloaded.includes("bible:" + p!.translation) &&
                          !downloaded.includes(unit.id)
                            ? " + Bible"
                            : ""}
                        </p>
                        <button
                          disabled={busy}
                          onClick={() =>
                            void run(async () => {
                              if (
                                downloaded.includes(unit.id) &&
                                !missingGuide(unit)
                              )
                                await removePack(unit.id);
                              else {
                                const bible = index.bibles.find(
                                  (b) => b.id === p!.translation,
                                );
                                if (
                                  bible &&
                                  !downloaded.includes("bible:" + bible.id)
                                )
                                  await downloadBible(bible);
                                await download(
                                  unit,
                                  guides || p!.showGuides,
                                  cloud,
                                );
                              }
                              await refreshPacks();
                            })
                          }
                        >
                          {missingGuide(unit)
                            ? "Add guides to download"
                            : downloaded.includes(unit.id)
                              ? "Remove download"
                              : downloaded.includes("bible:" + p!.translation)
                                ? "Download unit"
                                : "Download unit + " +
                                  p!.translation.toUpperCase()}
                        </button>
                        <details
                          open={
                            (guides && !!query) ||
                            unit.lessons.some((l) => currentIds.has(l.id))
                          }
                        >
                          <summary>
                            {guides ? "Teacher guides" : "Browse lessons"}
                          </summary>
                          {unit.lessons
                            .filter((l) => !guides || guideMatches(l))
                            .map((l) => (
                              <button
                                key={l.id}
                                className="lesson-link"
                                aria-current={
                                  currentIds.has(l.id) ? "date" : undefined
                                }
                                onClick={() =>
                                  void run(async () => {
                                    await openLesson(l.id, true, guides);
                                  })
                                }
                              >
                                {completion.has(l.id) ? "✓ " : ""}
                                {currentIds.has(l.id) ? "This week · " : ""}
                                {/^(?:lesson|answer)_\d+$/.test(l.id)
                                  ? l.id.split("_")[1] + ". "
                                  : ""}
                                {l.title}
                              </button>
                            ))}
                        </details>
                      </article>
                    ))}
                </div>
              </>
            )}
            {tab === "Catch-up" && (
              <>
                <h1>Catch up at your pace</h1>
                <p>
                  Only scheduled readings since you began following each series
                  appear here.
                </p>
                {!missing.length && (
                  <p className="card">
                    {schedule.length
                      ? "You’re up to date with your followed studies."
                      : "Catch-up will appear when the SEAR calendar is published."}
                  </p>
                )}
                {missing
                  .sort((a, b) => b.study_date.localeCompare(a.study_date))
                  .map((s) => (
                    <button
                      className="lesson-link"
                      key={`${s.series}:${s.study_date}`}
                      onClick={() =>
                        void run(async () => {
                          await openLesson(s.lesson_id);
                        })
                      }
                    >
                      <span>
                        {metadata.find((l) => l.id === s.lesson_id)?.title ??
                          s.lesson_id}
                      </span>
                      <small>
                        {labels[s.series]} · {s.study_date}
                      </small>
                    </button>
                  ))}
              </>
            )}
            {tab === "Bible" && (
              <Bible
                key={p!.id}
                exit={() => setTab("Today")}
                index={index}
                onPassage={showPassage}
                profile={p!}
                online={online}
                onDownload={(pack) =>
                  run(async () => {
                    await downloadBible(pack);
                    await refreshPacks();
                    setNotice(
                      "Bible downloaded for offline reading and search.",
                    );
                  })
                }
                downloaded={downloaded}
                vault={vault}
                onChange={redraw}
              />
            )}
            {tab === "My Study" && (
              <>
                <h1>My private study</h1>
                <p>
                  Your answers, journals, and Bible notes are visible only in
                  your profile.
                </p>
                <h2>Studied lessons</h2>
                {Array.from(completion).map((id) => (
                  <button
                    className="lesson-link"
                    key={id}
                    onClick={() =>
                      void run(async () => {
                        await openLesson(id);
                      })
                    }
                  >
                    {metadata.find((l) => l.id === id)?.title ?? id}
                  </button>
                ))}
                <h2>Journal and notes</h2>
                {vault.data.records
                  .filter((r) => r.kind !== "completion" && !r.deleted)
                  .map((r) => (
                    <article className="card" key={`${r.kind}:${r.id}`}>
                      <h3>
                        <Scripture
                          text={String(r.data.title ?? r.id)}
                          onOpen={showPassage}
                        />
                      </h3>
                      <p className="prose">
                        <Scripture
                          text={String(r.data.text ?? "").replace(
                            /^\[(bookmark|highlight|note)\]\s*/,
                            (_, tag) =>
                              tag === "note"
                                ? ""
                                : tag === "bookmark"
                                  ? "Bookmark · "
                                  : "Highlight · ",
                          )}
                          onOpen={showPassage}
                        />
                      </p>
                      {r.conflict && (
                        <>
                          <p role="alert">
                            Another device has a different version. Both
                            versions are preserved.
                          </p>
                          <details>
                            <summary>Cloud version</summary>
                            <p>
                              {String(
                                r.conflict.text ?? JSON.stringify(r.conflict),
                              )}
                            </p>
                          </details>
                          <button
                            onClick={() =>
                              void run(async () => {
                                await vault.record(
                                  r.kind,
                                  crypto.randomUUID(),
                                  {
                                    ...r.conflict!,
                                    title: `${r.data.title ?? r.id} · cloud version`,
                                  },
                                );
                                delete r.conflict;
                                await vault.save();
                              })
                            }
                          >
                            Keep both versions
                          </button>
                        </>
                      )}
                      <button
                        className="secondary"
                        onClick={() =>
                          void run(async () => {
                            await vault.deleteRecord(r.kind, r.id);
                          })
                        }
                      >
                        Delete from my study
                      </button>
                    </article>
                  ))}
              </>
            )}
            {tab === "Churches" && (
              <Directory
                cloud={cloud}
                vault={vault}
                onChange={redraw}
                run={run}
              />
            )}
            {tab === "Settings" && (
              <Settings
                key={p!.id}
                profile={p!}
                selected={section}
                select={(key) => {
                  setSection(key);
                  setNotice("");
                  setError("");
                }}
                downloadCount={downloaded.length}
                panels={{
                  series: (
                    <>
                      <p>
                        Your main series appears first on Today. You can still
                        browse every lesson in the library.
                      </p>
                      <label>
                        Main Sunday School series
                        <select
                          value={p!.main}
                          onChange={(e) =>
                            void run(async () => {
                              p!.main = e.target.value as Profile["main"];
                              vault.data.profile = follow(p!, p!.main, true);
                              await save();
                            })
                          }
                        >
                          {series.slice(0, 4).map((s) => (
                            <option key={s} value={s}>
                              {labels[s]}
                            </option>
                          ))}
                        </select>
                      </label>
                      <fieldset className="follow-list">
                        <legend>Followed series</legend>
                        <div>
                          {series.map((s) => (
                            <label className="check" key={s}>
                              <input
                                type="checkbox"
                                checked={!!p!.following[s]}
                                disabled={s === p!.main}
                                onChange={(e) =>
                                  void run(async () => {
                                    vault.data.profile = follow(
                                      p!,
                                      s,
                                      e.target.checked,
                                    );
                                    await save();
                                  })
                                }
                              />
                              {labels[s]}
                              {s === p!.main && <small>Main</small>}
                            </label>
                          ))}
                        </div>
                      </fieldset>
                      <p className="settings-hint">
                        Catch-up includes missed readings from the dates you
                        follow each series.
                      </p>
                    </>
                  ),
                  reader: (
                    <>
                      <p>
                        Choose how to read and listen to lessons on this
                        profile.
                      </p>
                      <label className="check">
                        <input
                          type="checkbox"
                          checked={p!.showGuides}
                          onChange={(e) =>
                            void run(async () => {
                              p!.showGuides = e.target.checked;
                              p!.guidePreferenceSet = true;
                              await save();
                            })
                          }
                        />
                        Show teacher guides
                      </label>
                      <label>
                        Bible for lesson links and downloads
                        <select
                          value={p!.translation}
                          onChange={(e) => {
                            p!.translation = e.target
                              .value as Profile["translation"];
                            void run(save);
                          }}
                        >
                          <option value="kjv">King James Version</option>
                          <option value="shona">Shona</option>
                        </select>
                      </label>
                      <label>
                        Audio preference
                        <select
                          value={p!.audio}
                          onChange={(e) =>
                            void run(async () => {
                              p!.audio = e.target.value as Profile["audio"];
                              await save();
                            })
                          }
                        >
                          <option value="recorded">
                            Recorded narration, when available
                          </option>
                          <option value="device">Device text-to-speech</option>
                        </select>
                      </label>
                    </>
                  ),
                  appearance: (
                    <>
                      <blockquote className="reading-sample">
                        Thy word is a lamp unto my feet, and a light unto my
                        path.<cite>Psalm 119:105</cite>
                      </blockquote>
                      <label>
                        Light or dark mode
                        <select
                          value={p!.theme}
                          onChange={(e) =>
                            void run(async () => {
                              p!.theme = e.target.value as Profile["theme"];
                              await save();
                            })
                          }
                        >
                          <option value="system">Follow device</option>
                          <option value="light">Light</option>
                          <option value="dark">Dark</option>
                        </select>
                      </label>
                      <label>
                        Colour theme
                        <select
                          value={p!.colour}
                          onChange={(e) =>
                            void run(async () => {
                              p!.colour = e.target.value as Profile["colour"];
                              await save();
                            })
                          }
                        >
                          <option value="forest">Forest</option>
                          <option value="plum">Plum</option>
                          <option value="ocean">Ocean</option>
                        </select>
                      </label>
                      <label>
                        Reading text size · {Math.round(p!.textSize * 100)}%
                        <input
                          type="range"
                          min="1"
                          max="2"
                          step=".1"
                          value={p!.textSize}
                          onChange={(e) => {
                            p!.textSize = Number(e.target.value);
                            redraw();
                            void run(save);
                          }}
                        />
                      </label>
                    </>
                  ),
                  profiles: (
                    <>
                      <form
                        onSubmit={(e) => {
                          e.preventDefault();
                          const name = String(
                            new FormData(e.currentTarget).get("displayName"),
                          ).trim();
                          if (!name) return setError("Enter a profile name.");
                          p!.name = name;
                          void run(async () => {
                            await save();
                            setNotice("Profile name saved.");
                          });
                        }}
                      >
                        <label>
                          Profile name
                          <input
                            name="displayName"
                            defaultValue={p!.name}
                            required
                            maxLength={80}
                          />
                        </label>
                        <button disabled={busy}>Save name</button>
                      </form>
                      <h3>Profile lock</h3>
                      <form
                        onSubmit={(e) => {
                          e.preventDefault();
                          const form = e.currentTarget;
                          const pin = String(
                            new FormData(e.currentTarget).get("pin") ?? "",
                          );
                          void run(async () => {
                            await vault.setPin(pin);
                            form.reset();
                            setNotice(
                              pin
                                ? "PIN enabled. Your local private study is encrypted."
                                : "PIN removed.",
                            );
                          });
                        }}
                      >
                        <label>
                          Optional PIN · 4–12 digits
                          <input
                            name="pin"
                            type="password"
                            inputMode="numeric"
                            autoComplete="new-password"
                            pattern="[0-9]{4,12}"
                          />
                        </label>
                        <small>Leave blank and save to remove your PIN.</small>
                        <br />
                        <button disabled={busy}>Save PIN</button>
                      </form>
                      <h3>Add a profile</h3>
                      <NewProfile
                        busy={busy}
                        onCreate={(name) =>
                          run(async () => {
                            const v = new Vault({
                              profile: createProfile(name),
                              records: [],
                              memberships: [],
                            });
                            await v.save();
                            setVault(v);
                          })
                        }
                      />
                    </>
                  ),
                  reminders: (
                    <>
                      <p>
                        Off until you opt in. Browser notifications work while
                        StudyMate is open. Notifications show your profile name
                        and lesson title.
                      </p>
                      {series
                        .filter((s) => p!.following[s])
                        .map((s) => (
                          <div className="reminder-row" key={s}>
                            <label>
                              {labels[s]} reminder{" "}
                              <input
                                type="time"
                                value={p!.reminders[s] ?? ""}
                                onChange={(e) =>
                                  void run(async () => {
                                    const time = e.target.value;
                                    if (time) {
                                      if (!("Notification" in window))
                                        throw Error(
                                          "This browser does not support notifications",
                                        );
                                      if (
                                        (await Notification.requestPermission()) !==
                                        "granted"
                                      )
                                        throw Error(
                                          "Enable notifications in your browser to use reminders",
                                        );
                                      p!.reminders[s] = time;
                                    } else delete p!.reminders[s];
                                    await save();
                                  })
                                }
                              />
                            </label>
                            <button
                              disabled={!p!.reminders[s]}
                              aria-label={"Turn off " + labels[s] + " reminder"}
                              className="secondary"
                              onClick={() =>
                                void run(async () => {
                                  delete p!.reminders[s];
                                  await save();
                                })
                              }
                            >
                              Turn off
                            </button>
                          </div>
                        ))}
                    </>
                  ),
                  account: (
                    <Account
                      cloud={cloud}
                      vault={vault}
                      run={run}
                      onImported={(v) => {
                        setVault(v);
                        redraw();
                      }}
                    />
                  ),
                  downloads: (
                    <>
                      <p>
                        Downloads are shared on this device. Removing a download
                        keeps your study progress and notes.
                      </p>
                      <button
                        className="secondary"
                        onClick={() => {
                          setFilter("all");
                          setQuery("");
                          setResults([]);
                          setTab("Study");
                          window.scrollTo(0, 0);
                        }}
                      >
                        Browse units
                      </button>
                      <button
                        className="secondary"
                        onClick={() => {
                          setTab("Bible");
                          window.scrollTo(0, 0);
                        }}
                      >
                        Browse Bibles
                      </button>
                      {downloaded.length === 0 ? (
                        <p>No downloads yet.</p>
                      ) : (
                        downloaded.map((id) => {
                          const unit = index.units.find((u) => u.id === id);
                          const title = unit
                            ? labels[unit.series] + " · " + unit.title
                            : (index.bibles.find((b) => "bible:" + b.id === id)
                                ?.title ?? id);
                          return (
                            <div className="reminder-row" key={id}>
                              <span>{title}</span>
                              <button
                                className="secondary"
                                aria-label={"Remove " + title}
                                disabled={busy}
                                onClick={() =>
                                  void run(async () => {
                                    await removePack(id);
                                    await refreshPacks();
                                  })
                                }
                              >
                                Remove
                              </button>
                            </div>
                          );
                        })
                      )}
                    </>
                  ),
                }}
              />
            )}
            {tab === "Staff" && staff && cloud && (
              <Staff cloud={cloud} index={index} run={run} />
            )}
          </>
        )}
      </main>
    </div>
  );
}
function Brand() {
  return (
    <div className="brand">
      <BookMark />
      <div>
        AFM SEAR<strong>StudyMate</strong>
      </div>
    </div>
  );
}
function NewProfile({
  onCreate,
  busy,
}: {
  onCreate: (n: string) => Promise<void>;
  busy: boolean;
}) {
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        const name = String(
          new FormData(e.currentTarget).get("name") ?? "",
        ).trim();
        if (name) void onCreate(name);
      }}
    >
      <label>
        New profile name
        <input name="name" required maxLength={80} autoComplete="name" />
      </label>
      <button disabled={busy}>Create profile</button>
    </form>
  );
}
function Account({
  cloud,
  vault,
  run,
  onImported,
}: {
  cloud: SupabaseClient | null;
  vault: Vault;
  run: (fn: () => Promise<void>) => Promise<void>;
  onImported: (v: Vault) => void;
}) {
  const [email, setEmail] = useState("");
  const [sent, setSent] = useState(false);
  const [account, setAccount] = useState("");
  useEffect(() => {
    if (!cloud) return;
    void cloud.auth.getUser().then((r) => setAccount(r.data.user?.email ?? ""));
    const {
      data: { subscription },
    } = cloud.auth.onAuthStateChange((_e, s) =>
      setAccount(s?.user.email ?? ""),
    );
    return () => subscription.unsubscribe();
  }, [cloud]);
  return (
    <section>
      {!cloud ? (
        <p>
          Your personal study is saved on this device. Sign-in and sync are
          unavailable in this build.
        </p>
      ) : account ? (
        <>
          <p>Signed in as {account}</p>
          <button
            onClick={() =>
              void run(async () => {
                await sync(vault, cloud);
              })
            }
          >
            Sync this profile
          </button>
          <button
            className="secondary"
            onClick={() =>
              void run(async () => {
                const remote = await remoteProfiles(cloud);
                for (const p of remote) {
                  const local = (await Vault.list()).find((x) => x.id === p.id);
                  if (local) {
                    if (p.id === vault.data.profile.id) {
                      vault.data.profile = p;
                      await vault.save();
                      await sync(vault, cloud);
                      onImported(vault);
                    }
                    continue;
                  }
                  const v = new Vault({
                    profile: p,
                    records: [],
                    memberships: [],
                  });
                  await v.save();
                  await sync(v, cloud);
                }
              })
            }
          >
            Import my cloud profiles
          </button>
          <button
            className="secondary"
            onClick={() =>
              void run(async () => {
                const { error } = await cloud.auth.signOut();
                if (error) throw error;
              })
            }
          >
            Sign out
          </button>
        </>
      ) : (
        <>
          <form
            onSubmit={(e) => {
              e.preventDefault();
              void run(async () => {
                const { error } = await cloud.auth.signInWithOtp({ email });
                if (error) throw error;
                setSent(true);
              });
            }}
          >
            <label>
              Email
              <input
                type="email"
                required
                autoComplete="email"
                value={email}
                onChange={(e) => setEmail(e.target.value)}
              />
            </label>
            <button>Send sign-in code</button>
          </form>
          {sent && (
            <form
              onSubmit={(e) => {
                e.preventDefault();
                const token = String(new FormData(e.currentTarget).get("code"));
                void run(async () => {
                  const { error } = await cloud.auth.verifyOtp({
                    email,
                    token,
                    type: "email",
                  });
                  if (error) throw error;
                });
              }}
            >
              <label>
                Email code
                <input
                  name="code"
                  required
                  inputMode="numeric"
                  autoComplete="one-time-code"
                />
              </label>
              <button>Verify code</button>
            </form>
          )}
          <button
            className="secondary"
            onClick={() =>
              void run(async () => {
                const { error } = await cloud.auth.signInWithOAuth({
                  provider: "google",
                  options: { redirectTo: location.origin },
                });
                if (error) throw error;
              })
            }
          >
            Continue with Google
          </button>
        </>
      )}
    </section>
  );
}
function Directory({
  cloud,
  vault,
  onChange,
  run,
}: {
  cloud: SupabaseClient | null;
  vault: Vault;
  onChange: () => void;
  run: (fn: () => Promise<void>) => Promise<void>;
}) {
  const [churches, setChurches] = useState<
    { id: string; name: string; location: string; timezone: string }[]
  >([]);
  const [classes, setClasses] = useState<
    {
      id: string;
      church_id: string;
      name: string;
      series: Profile["main"];
      description: string;
      meeting_day: number;
      meeting_time: string;
    }[]
  >([]);
  const [query, setQuery] = useState("");
  useEffect(() => {
    if (!cloud) return;
    void run(async () => {
      const c = await cloud.from("churches").select("*");
      if (c.error) throw c.error;
      const groups = await cloud.from("classes").select("*");
      if (groups.error) throw groups.error;
      setChurches(c.data ?? []);
      setClasses(groups.data ?? []);
    });
  }, [cloud]);
  return (
    <>
      <h1>Find your church and classes</h1>
      <p>
        Membership is optional. Join and leave freely. Joining contributes study
        of the class’s current lesson to a private, broad class summary.
      </p>
      {!configured && (
        <p className="card">
          Church listings will appear when the regional system is connected.
        </p>
      )}
      <label>
        Search churches and locations
        <input
          type="search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
        />
      </label>
      {churches
        .filter((c) =>
          `${c.name} ${c.location}`.toLowerCase().includes(query.toLowerCase()),
        )
        .map((c) => (
          <section className="card" key={c.id}>
            <h2>{c.name}</h2>
            <p>
              {c.location} · {c.timezone}
            </p>
            {classes
              .filter((g) => g.church_id === c.id)
              .map((g) => (
                <article key={g.id}>
                  <h3>
                    {g.name} · {labels[g.series]}
                  </h3>
                  <p>{g.description}</p>
                  <p>
                    {
                      [
                        "",
                        "Monday",
                        "Tuesday",
                        "Wednesday",
                        "Thursday",
                        "Friday",
                        "Saturday",
                        "Sunday",
                      ][g.meeting_day]
                    }{" "}
                    · {g.meeting_time.slice(0, 5)}
                  </p>
                  <button
                    onClick={() =>
                      void run(async () => {
                        if (!cloud)
                          throw Error("Connect the regional system first");
                        const joined = vault.data.memberships.includes(g.id);
                        await sync(vault, cloud);
                        const result = joined
                          ? await cloud
                              .from("class_memberships")
                              .delete()
                              .eq("class_id", g.id)
                              .eq("profile_id", vault.data.profile.id)
                          : await cloud.from("class_memberships").insert({
                              class_id: g.id,
                              profile_id: vault.data.profile.id,
                            });
                        if (result.error) throw result.error;
                        vault.data.memberships = joined
                          ? vault.data.memberships.filter((id) => id !== g.id)
                          : [...vault.data.memberships, g.id];
                        await vault.save();
                        onChange();
                      })
                    }
                  >
                    {vault.data.memberships.includes(g.id)
                      ? "Leave class"
                      : "Join class"}
                  </button>
                  <button
                    className="secondary"
                    onClick={() => {
                      const url = `${location.origin}/?class=${g.id}`;
                      void (
                        navigator.share
                          ? navigator.share({ title: g.name, url })
                          : navigator.clipboard.writeText(url)
                      ).catch(() => {});
                    }}
                  >
                    Share class link
                  </button>
                </article>
              ))}
          </section>
        ))}
    </>
  );
}

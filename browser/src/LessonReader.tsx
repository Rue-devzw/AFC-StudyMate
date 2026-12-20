import {
  useEffect,
  useRef,
  useState,
  useMemo,
  useLayoutEffect,
  lazy,
  Suspense,
  type CSSProperties,
  type ReactNode,
} from "react";
import { Icon } from "./Today";
import { Scripture } from "./PassageReader";
import { citations, label, type Passage } from "./scripture";
import {
  discoveryOrder,
  labels,
  ReadingSession,
  type Lesson,
  type Unit,
} from "./domain";
import type { Vault } from "./storage";
const DocumentReader = lazy(() => import("./DocumentReader"));
type Tool = "contents" | "lessons" | "reading" | "options" | "display";
function Sheet({
  title,
  children,
  close,
}: {
  title: string;
  children: ReactNode;
  close: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const node = ref.current!;
    node.showModal();
    return () => node.close();
  }, []);
  return (
    <dialog
      ref={ref}
      className="lesson-sheet"
      aria-label={title}
      onCancel={(e) => {
        e.preventDefault();
        close();
      }}
      onClick={(e) => {
        if (e.target === ref.current) close();
      }}
    >
      <div className="sheet-head">
        <h2>{title}</h2>
        <button aria-label="Close tools" onClick={close}>
          <Icon name="close" />
        </button>
      </div>
      <div className="sheet-body">{children}</div>
    </dialog>
  );
}
export function numberOf(id: string) {
  return /^(lesson|answer|discovery|daybreak|beginners_lesson)_\d+$/.test(id)
    ? String(Number(id.split("_").at(-1)))
    : id;
}
export function Reader({
  units,
  navigate,
  busy,
  lesson,
  initialGuide,
  onPassage,
  vault,
  onClose,
  onChange,
}: {
  lesson: Lesson;
  initialGuide?: boolean;
  units: Unit[];
  navigate: (id: string) => Promise<void>;
  busy: boolean;
  onPassage: (p: Passage, translation?: string) => void;
  vault: Vault;
  onClose: () => void;
  onChange: () => void;
}) {
  const reading = citations(lesson.references.join("; "))[0];
  const linked = (text: string) => (
    <Scripture text={text} reading={reading} onOpen={onPassage} />
  );
  const text = [
    lesson.title,
    ...lesson.references,
    ...lesson.sections.map((s) => s.text),
    ...lesson.questions,
  ].join("\n\n");
  const session = useRef(new ReadingSession(text.split(/\s+/).length));
  const end = useRef<HTMLDivElement>(null);
  const saved = useRef(false);
  const [studied, setStudied] = useState(
    vault.data.records.some(
      (r) => r.kind === "completion" && r.id === lesson.id && !r.deleted,
    ),
  );
  const [playing, setPlaying] = useState(false);
  const [error, setError] = useState("");
  const [voice, setVoice] = useState("");
  const [voices, setVoices] = useState<SpeechSynthesisVoice[]>([]);
  const journal = vault.data.records.find(
    (r) => r.kind === "journal" && !r.deleted && r.id === lesson.id,
  );
  const [notes, setNotes] = useState(String(journal?.data.text ?? ""));

  const audio = useRef<HTMLAudioElement>(null);
  const [recording, setRecording] = useState(false);
  const [unavailable, setUnavailable] = useState(false);
  const preferRecording =
    !!lesson.audio &&
    !unavailable &&
    (vault.data.profile.audio === "recorded" || !window.speechSynthesis);
  const narration = useRef<SpeechSynthesisUtterance | null>(null);
  function stopNarration() {
    narration.current = null;
    window.speechSynthesis?.cancel();
    setPlaying(false);
  }
  async function complete() {
    if (!session.current.studied || saved.current) return;
    saved.current = true;
    try {
      await vault.record("completion", lesson.id, {
        completedAt: new Date().toISOString(),
        method: session.current.audioFinished ? "audio" : "reading",
      });
      setStudied(true);
      onChange();
    } catch (e) {
      saved.current = false;
      setError(String(e));
    }
  }
  useEffect(() => {
    const timer = window.setInterval(() => {
      session.current.tick(
        document.visibilityState === "visible" &&
          !document.querySelector("dialog[open]"),
      );
      void complete();
    }, 1000);
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((e) => e.isIntersecting)) {
          session.current.reachedEnd = true;
          void complete();
        }
      },
      { threshold: 0.5 },
    );
    if (end.current) observer.observe(end.current);
    const load = () =>
      setVoices(
        (window.speechSynthesis?.getVoices() ?? []).filter((v) =>
          v.lang.startsWith("en"),
        ),
      );
    load();
    window.speechSynthesis?.addEventListener("voiceschanged", load);
    return () => {
      clearInterval(timer);
      observer.disconnect();
      narration.current = null;
      window.speechSynthesis?.cancel();
      window.speechSynthesis?.removeEventListener("voiceschanged", load);
    };
  }, [lesson.id]);
  function listen() {
    if (recording) {
      audio.current?.pause();
      return;
    }
    if (preferRecording && audio.current) {
      void audio.current.play().catch(() => {
        setUnavailable(true);
        setError("Recorded audio is unavailable. Try device narration.");
      });
      return;
    }
    if (playing) {
      stopNarration();
      return;
    }
    audio.current?.pause();
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = "en-GB";
    utterance.voice =
      voices.find((v) => v.voiceURI === voice) ?? voices[0] ?? null;
    narration.current = utterance;
    utterance.onend = () => {
      if (narration.current !== utterance) return;
      narration.current = null;
      setPlaying(false);
      session.current.audioFinished = true;
      void complete();
    };
    utterance.onerror = () => {
      if (narration.current !== utterance) return;
      narration.current = null;
      setPlaying(false);
      setError(
        "Device narration could not finish. Try another installed voice.",
      );
    };
    setPlaying(true);
    speechSynthesis.speak(utterance);
  }
  async function share() {
    const url = new URL(location.href);
    url.search = `?lesson=${encodeURIComponent(lesson.id)}`;
    try {
      if (navigator.share)
        await navigator.share({ title: lesson.title, url: url.href });
      else {
        await navigator.clipboard.writeText(url.href);
        setError("Lesson link copied.");
      }
    } catch (e) {
      if ((e as DOMException).name !== "AbortError")
        setError("Could not share the link");
    }
  }
  function writeNotes(value: string) {
    setNotes(value);
    void vault
      .record("journal", lesson.id, {
        title: lesson.title,
        text: value,
        relatedLessonId: lesson.id,
        updatedAt: new Date().toISOString(),
      })
      .then(onChange)
      .catch((e) => setError(String(e)));
  }

  const [panel, setPanel] = useState<Tool>();
  type DocumentKind = "guide" | "studentPdf";
  function documentInHistory(): DocumentKind | undefined {
    const kind: unknown = history.state?.documentKind;
    if ((kind === "guide" || kind === "studentPdf") && lesson[kind])
      return kind;
  }
  const [doc, setDoc] = useState<DocumentKind | undefined>(
    () =>
      documentInHistory() ??
      (initialGuide && lesson.guide ? "guide" : undefined),
  );
  useEffect(() => {
    if (initialGuide && lesson.guide && !history.state?.documentKind)
      history.pushState({ ...history.state, documentKind: "guide" }, "");
    const onPop = () => {
      if (!history.state?.preview) setDoc(documentInHistory());
    };
    window.addEventListener("popstate", onPop);
    return () => window.removeEventListener("popstate", onPop);
  }, [lesson.id]);
  function closeDoc() {
    if (history.state?.documentKind) history.back();
    else setDoc(undefined);
  }
  const [filter, setFilter] = useState("");
  const [focus, setFocus] = useState(false);
  const scroll = useRef<HTMLDivElement>(null);
  const [part, setPart] = useState("start");
  const [percent, setPercent] = useState(0);
  const [display, setDisplay] = useState(
    vault.data.lessonDisplay ?? { size: 20, spacing: 1.68, serif: true },
  );
  const all = useMemo(
    () =>
      units
        .filter((u) => u.series === lesson.series)
        .flatMap((u) => u.lessons)
        .sort((a, b) =>
          lesson.series === "discovery"
            ? discoveryOrder(a.id) - discoveryOrder(b.id)
            : a.order - b.order,
        ),
    [units, lesson.series],
  );
  const pos = all.findIndex((l) => l.id === lesson.id);
  const previous = all[pos - 1],
    next = pos < 0 ? undefined : all[pos + 1];
  const sectionTitle = (title: string) => (title === "Text" ? "Lesson" : title);
  const links = [
    ["start", "Lesson start"],
    ...lesson.sections.map((s, i) => ["section" + i, sectionTitle(s.title)]),
    ...(lesson.questions.length ? [["questions", "Study questions"]] : []),
    ["notes", "Private reflection"],
  ];
  const passages = useMemo(() => {
    const refs = new Map<string, Passage>();
    for (const str of [
      lesson.references.join("; "),
      lesson.title,
      ...lesson.sections.flatMap((s) => [s.title, ...s.text.split(/\n\n+/)]),
      ...lesson.questions,
    ])
      for (const p of citations(str, reading)) refs.set(label(p), p);
    return [...refs.values()];
  }, [lesson]);
  const anchors = useRef(
    vault.data.lessonPlaces?.[lesson.id] ?? { part: "start", offset: 0 },
  );
  const syncPosition = () => {
    const el = scroll.current;
    if (!el) return;
    const y = el.getBoundingClientRect().top;
    const nodes = [...el.querySelectorAll<HTMLElement>("[data-part]")];
    const top =
      nodes.filter((n) => n.getBoundingClientRect().top <= y + 2).at(-1) ??
      nodes[0];
    if (!top) return;
    const box = top.getBoundingClientRect();
    anchors.current = {
      part: top.dataset.part!,
      offset: Math.max(0, (y - box.top) / Math.max(1, box.height)),
    };
    setPart(top.dataset.part!);
    const max = el.scrollHeight - el.clientHeight;
    setPercent(
      max ? Math.min(100, Math.round((el.scrollTop / max) * 100)) : 100,
    );
  };
  const store = () => {
    (vault.data.lessonPlaces ??= {})[lesson.id] = anchors.current;
    void vault
      .save()
      .catch(() => setError("Could not save your reading place."));
  };
  const restore = () => {
    const el = scroll.current;
    if (!el) return;
    const top = [...el.querySelectorAll<HTMLElement>("[data-part]")].find(
      (n) => n.dataset.part === anchors.current.part,
    );
    if (top) {
      const box = top.getBoundingClientRect();
      el.scrollTop +=
        box.top -
        el.getBoundingClientRect().top +
        box.height * anchors.current.offset;
    }
    syncPosition();
  };
  useLayoutEffect(() => {
    restore();
  }, [display, focus]);
  useEffect(() => {
    let timer: number | undefined;
    const el = scroll.current!;
    const handle = () => {
      syncPosition();
      clearTimeout(timer);
      timer = window.setTimeout(store, 600);
    };
    el.addEventListener("scroll", handle, { passive: true });
    window.addEventListener("pagehide", store);
    return () => {
      clearTimeout(timer);
      el.removeEventListener("scroll", handle);
      window.removeEventListener("pagehide", store);
      store();
    };
  }, [lesson.id]);
  function jump(name: string) {
    setPanel(undefined);
    anchors.current = { part: name, offset: 0 };
    restore();
    scroll.current?.focus({ preventScroll: true });
  }
  function move(id: string) {
    setPanel(undefined);
    if (!busy && id !== lesson.id) void navigate(id);
  }
  function style(d: typeof display) {
    vault.data.lessonDisplay = d;
    setDisplay(d);
    store();
  }
  function openDoc(kind: "guide" | "studentPdf") {
    stopNarration();
    audio.current?.pause();
    setPanel(undefined);
    history.pushState({ ...history.state, documentKind: kind }, "");
    setDoc(kind);
  }
  const panels = {
    contents: "In this lesson",
    reading: "Scripture",
    lessons: labels[lesson.series] + " lessons",
    options: "Lesson tools",
    display: "Reading appearance",
  };
  const toggle = (name: Tool) => {
    setFilter("");
    setPanel(name);
  };
  const tool = (name: Tool, icon: string) => (
    <button
      title={panels[name]}
      aria-label={panels[name]}
      onClick={() => toggle(name)}
    >
      {icon === "Aa" ? <span className="b-aa">Aa</span> : <Icon name={icon} />}
    </button>
  );
  const documents = (
    <>
      {lesson.guide && (
        <button className="l-guide" onClick={() => openDoc("guide")}>
          <Icon name="Study" />
          Teacher guide
          <Icon name="next" />
        </button>
      )}
      {lesson.studentPdf && (
        <button onClick={() => openDoc("studentPdf")}>
          <Icon name="file" />
          Student PDF
          <Icon name="next" />
        </button>
      )}
    </>
  );
  const contents = (
    <div className="l-list">
      {links.map(([id, name]) => (
        <button
          key={id}
          aria-current={part === id ? "location" : undefined}
          onClick={() => jump(id)}
        >
          {name}
        </button>
      ))}
    </div>
  );
  const matches = all.filter((l) =>
    (numberOf(l.id) + " " + l.title + " " + (l.reading ?? ""))
      .toLowerCase()
      .includes(filter.trim().toLowerCase()),
  );
  const listenLabel = recording
    ? "Pause recording"
    : playing
      ? "Stop audio"
      : "Listen";
  const progress = studied ? "✓ Studied" : percent + "% read";
  const css = {
    "--lesson-size": display.size + "px",
    "--lesson-height": display.spacing,
    "--lesson-face": display.serif ? "Georgia,serif" : "system-ui,sans-serif",
  } as CSSProperties;
  const rail = (l: typeof previous | undefined, back: boolean) => (
    <button
      disabled={!l || busy}
      aria-label={
        (back ? "Previous lesson" : "Next lesson") + (l ? ", " + l.title : "")
      }
      title={l?.title}
      onClick={() => l && move(l.id)}
    >
      {back && <Icon name="previous" />}
      <span>{l ? "Lesson " + numberOf(l.id) : back ? "Previous" : "Next"}</span>
      {!back && <Icon name="next" />}
    </button>
  );
  const mainReading = lesson.references.join("; ");
  return (
    <>
      <article
        className={"lesson-surface" + (focus ? " l-focus" : "")}
        style={css}
        inert={!!doc}
      >
        {!focus && (
          <div className="l-top">
            <button
              aria-label="Back to study"
              title="Back to study"
              onClick={onClose}
            >
              <Icon name="previous" />
            </button>
            <button className="l-crumb" onClick={() => toggle("lessons")}>
              <span>
                {labels[lesson.series]} · {numberOf(lesson.id)}
              </span>
              <Icon name="down" />
            </button>
            <div className="l-top-end">
              {(window.speechSynthesis || preferRecording) && (
                <button
                  aria-label={listenLabel}
                  title={listenLabel}
                  onClick={listen}
                >
                  <Icon name="listen" />
                  <span className="l-wide">{listenLabel}</span>
                </button>
              )}
              {tool("reading", "Bible")}
              {tool("display", "Aa")}
              {tool("options", "more")}
            </div>
          </div>
        )}
        <div className="l-progress">
          <div style={{ width: percent + "%" }} />
        </div>
        {error && (
          <button className="quiet" role="alert" onClick={() => setError("")}>
            {error} ×
          </button>
        )}
        <div className="l-main">
          <div
            className="l-scroll"
            tabIndex={0}
            ref={scroll}
            aria-label="Lesson text"
          >
            <div className="l-page">
              <div data-part="start" className="l-intro">
                <div className="l-caption">
                  {labels[lesson.series]} &nbsp; / &nbsp; Lesson{" "}
                  {numberOf(lesson.id)}
                </div>
                <h1>{linked(lesson.title)}</h1>
                {mainReading && lesson.title !== mainReading && (
                  <div className="reading-ref">
                    <Icon name="Bible" />
                    <div>{linked(mainReading)}</div>
                  </div>
                )}
                <div className="l-status">
                  <span>{progress}</span>
                  <span>·</span>
                  <span>
                    {Math.max(1, Math.ceil(text.split(/\s+/).length / 200))} min
                    read
                  </span>
                  {lesson.guide && vault.data.profile.showGuides && (
                    <button onClick={() => openDoc("guide")}>
                      <Icon name="Study" />
                      Teacher guide
                    </button>
                  )}
                </div>
              </div>
              {lesson.sections.map((s, i) => (
                <section
                  key={i}
                  data-part={"section" + i}
                  className={
                    /^(key|memory) verse$/i.test(s.title) ? "l-key" : ""
                  }
                >
                  <h2>{linked(sectionTitle(s.title))}</h2>
                  {s.text.split(/\n\n+/).map((p, j) => (
                    <p key={j}>{linked(p)}</p>
                  ))}
                </section>
              ))}
              {!!lesson.questions.length && (
                <section data-part="questions">
                  <h2>Study questions</h2>
                  {lesson.questions.map((q, i) => (
                    <div className="l-question" key={i}>
                      <span>{i + 1}</span>
                      <p>{linked(q)}</p>
                    </div>
                  ))}
                </section>
              )}
              <div className="l-done" ref={end}>
                {studied ? "✓ Studied" : "End of lesson"}
              </div>
              <div data-part="notes">
                <h2>Private reflection</h2>
                <textarea
                  rows={5}
                  aria-label="Your notes and answers"
                  placeholder="Write your notes and answers…"
                  value={notes}
                  onChange={(e) => writeNotes(e.target.value)}
                />
                <small>Saved automatically to this profile.</small>
                <div className="l-passages">
                  {citations(notes, reading).map((p) => (
                    <button key={p.start} onClick={() => onPassage(p)}>
                      {label(p)}
                    </button>
                  ))}
                </div>
                <div className="l-list l-mobile-docs">{documents}</div>
                <a href={lesson.sourceUrl} target="_blank" rel="noreferrer">
                  Official curriculum source
                </a>
              </div>
            </div>
          </div>
          {!focus && (
            <div className="l-side">
              <div className="l-caption">In this lesson</div>
              {contents}
              <div className="l-list l-study">
                {documents}
                <button onClick={() => toggle("reading")}>
                  <Icon name="Bible" />
                  Scripture ({passages.length})
                </button>
                <button onClick={() => void share()}>
                  <Icon name="share" />
                  Share lesson
                </button>
              </div>
            </div>
          )}
        </div>
        <div className="l-rail">
          {rail(previous, true)}
          <div>
            {focus && (
              <button
                onClick={() => setFocus(false)}
                aria-label="Exit focus mode"
              >
                <Icon name="focus" />
              </button>
            )}
            <button onClick={() => toggle("contents")}>
              <Icon name="list" />
              Sections
            </button>
          </div>
          {rail(next, false)}
        </div>
        {lesson.audio && (
          <audio
            hidden
            ref={audio}
            src={lesson.audio}
            onPlay={() => {
              stopNarration();
              setRecording(true);
            }}
            onPause={() => setRecording(false)}
            onEnded={() => {
              session.current.audioFinished = true;
              void complete();
            }}
          />
        )}
        {panel && (
          <Sheet
            key={panel}
            title={panels[panel]}
            close={() => setPanel(undefined)}
          >
            {panel === "contents" && contents}
            {panel === "lessons" && (
              <>
                <input
                  type="search"
                  placeholder="Lesson number, title or Scripture"
                  aria-label="Find lesson"
                  value={filter}
                  onChange={(e) => setFilter(e.target.value)}
                />
                <div className="l-list">
                  {matches.map((l) => (
                    <button
                      key={l.id}
                      aria-current={l.id === lesson.id ? "page" : undefined}
                      onClick={() => move(l.id)}
                    >
                      <b>{numberOf(l.id)}</b>
                      {l.title}
                    </button>
                  ))}
                  {!matches.length && <p>No matching lessons.</p>}
                </div>
              </>
            )}
            {panel === "reading" && (
              <div className="l-passages">
                {passages.map((p) => (
                  <button key={label(p)} onClick={() => onPassage(p)}>
                    {label(p)}
                  </button>
                ))}
                {!passages.length && (
                  <p>No Scripture references in this lesson.</p>
                )}
              </div>
            )}
            {panel === "options" && (
              <div className="l-list">
                {documents}
                <button onClick={() => jump("notes")}>
                  <Icon name="pen" />
                  Private reflection
                </button>
                <button onClick={() => toggle("display")}>
                  <span className="b-aa">Aa</span>Reading appearance
                </button>
                <button
                  onClick={() => {
                    setFocus(true);
                    setPanel(undefined);
                  }}
                >
                  <Icon name="focus" />
                  Focus mode
                </button>
                <button onClick={() => void share()}>
                  <Icon name="share" />
                  Share lesson
                </button>
                {!preferRecording && voices.length > 1 && (
                  <label>
                    Narration voice
                    <select
                      value={voice}
                      onChange={(e) => setVoice(e.target.value)}
                    >
                      {voices.map((v) => (
                        <option key={v.voiceURI} value={v.voiceURI}>
                          {v.name}
                        </option>
                      ))}
                    </select>
                  </label>
                )}
                {lesson.audio && (
                  <label>
                    Recorded narration
                    <audio
                      controls
                      src={lesson.audio}
                      onPlay={(e) => {
                        stopNarration();
                        audio.current?.pause();
                        e.currentTarget.currentTime =
                          audio.current?.currentTime ?? 0;
                      }}
                      onPause={(e) => {
                        if (audio.current)
                          audio.current.currentTime =
                            e.currentTarget.currentTime;
                      }}
                      onEnded={() => {
                        session.current.audioFinished = true;
                        void complete();
                      }}
                    />
                  </label>
                )}
              </div>
            )}
            {panel === "display" && (
              <div className="b-stack">
                <p className="l-sample">
                  {lesson.sections[0]?.text.slice(0, 150) ?? lesson.title}
                </p>
                <div className="b-group">
                  {[true, false].map((serif) => (
                    <button
                      key={String(serif)}
                      aria-pressed={display.serif === serif}
                      onClick={() => style({ ...display, serif })}
                    >
                      {serif ? "Serif" : "Sans serif"}
                    </button>
                  ))}
                </div>
                <label>
                  Text size · {display.size}
                  <input
                    type="range"
                    min="15"
                    max="30"
                    value={display.size}
                    onChange={(e) =>
                      style({ ...display, size: Number(e.target.value) })
                    }
                  />
                </label>
                <label>
                  Line spacing · {display.spacing.toFixed(2)}
                  <input
                    type="range"
                    min="1.3"
                    max="2"
                    step=".02"
                    value={display.spacing}
                    onChange={(e) =>
                      style({ ...display, spacing: Number(e.target.value) })
                    }
                  />
                </label>
                <div className="b-group">
                  <button
                    className="secondary"
                    onClick={() =>
                      style({ size: 20, spacing: 1.68, serif: true })
                    }
                  >
                    Reset
                  </button>
                  <button onClick={() => setPanel(undefined)}>Done</button>
                </div>
              </div>
            )}
          </Sheet>
        )}
      </article>
      {doc && lesson[doc] && (
        <Suspense fallback={<p role="status">Opening study document…</p>}>
          <DocumentReader
            source={lesson[doc]}
            kind={doc}
            lesson={lesson}
            vault={vault}
            passages={passages}
            onPassage={onPassage}
            close={closeDoc}
          />
        </Suspense>
      )}
    </>
  );
}

import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  useMemo,
  type ReactNode,
  type CSSProperties,
} from "react";
import { bibleRows } from "./PassageReader";
import {
  citations,
  includesVerse,
  label,
  type Passage,
  type Verse,
} from "./scripture";
import { Icon } from "./Today";
import { type Index } from "./App";
import { type Vault } from "./storage";
import { type Profile, type RecordData } from "./domain";
import { bookNamesInOrder as names, chapters, adjacent } from "./scripture";

type Props = {
  index: Index;
  onPassage: (p: Passage, translation?: string) => void;
  profile: Profile;
  online: boolean;
  onDownload: (pack: Index["bibles"][number]) => Promise<void>;
  downloaded: string[];
  vault: Vault;
  onChange: () => void;
  exit: () => void;
};
type Panel =
  | "books"
  | "chapters"
  | "verses"
  | "search"
  | "appearance"
  | "saved"
  | "actions"
  | "options";
type Location = {
  book: string;
  chapter: number;
  verse: number;
  selection?: Passage;
};
function PanelDialog({
  title,
  close,
  children,
}: {
  title: string;
  close: () => void;
  children: ReactNode;
}) {
  const node = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const el = node.current!;
    el.showModal();
    el.querySelector<HTMLInputElement>("input[type=search]")?.focus();
    return () => el.close();
  }, []);
  return (
    <dialog
      ref={node}
      className="b-panel"
      aria-labelledby="b-heading"
      onCancel={(e) => {
        e.preventDefault();
        close();
      }}
      onClick={(e) => {
        if (e.target === node.current) close();
      }}
    >
      <div className="b-panel-head">
        <h2 id="b-heading">{title}</h2>
        <button type="button" aria-label="Close" onClick={close}>
          <Icon name="close" />
        </button>
      </div>
      <div className="b-panel-body">{children}</div>
    </dialog>
  );
}

type Kind = "bookmark" | "highlight" | "note";
const noteKind = (record: RecordData): Kind =>
  String(record.data.text).startsWith("[bookmark]")
    ? "bookmark"
    : String(record.data.text).startsWith("[highlight]")
      ? "highlight"
      : "note";
const noteText = (record: RecordData) =>
  String(record.data.text ?? "").replace(
    /^\[(?:note|bookmark|highlight)\]\s*/,
    "",
  );
const refOf = (record: RecordData) => record.data.ref as Passage;
const cleanRef = (ref: Passage): Passage =>
  ref.verseStart === ref.verseEnd ? { ...ref, verseEnd: undefined } : ref;

export function Bible({
  profile,
  online,
  downloaded,
  onDownload,
  index,
  vault,
  onChange,
  onPassage,
  exit,
}: Props) {
  const saved = vault.data.reader;
  const [place, setPlace] = useState<Location>(() =>
    saved && chapters(saved.book) >= saved.chapter
      ? { book: saved.book, chapter: saved.chapter, verse: saved.verse }
      : { book: names[0], chapter: 1, verse: 1 },
  );
  const { book, chapter, selection } = place;
  const [appearance, setAppearance] = useState({
    serif: saved?.serif ?? true,
    size: saved?.size ?? 20,
    height: saved?.height ?? 1.65,
  });
  const [version, setVersion] = useState(profile.translation);
  const [panel, setPanel] = useState<Panel>();
  const [focus, setFocus] = useState(false);
  const [pick, setPick] = useState(book);
  const [rows, setRows] = useState<Verse[]>();
  const [query, setQuery] = useState("");
  const [limit, setLimit] = useState(30);
  const [filter, setFilter] = useState<Kind>("bookmark");
  const [verse, setVerse] = useState<Verse>();
  const [note, setNote] = useState("");
  const [status, setStatus] = useState("");
  const [error, setError] = useState(false);
  const [retry, setRetry] = useState(0);
  const [saving, setSaving] = useState(false);
  const body = useRef<HTMLDivElement>(null);
  const past = useRef<Location[]>([]),
    future = useRef<Location[]>([]);
  const touch = useRef<{ x: number; y: number }>(null);
  const position = useRef(place.verse);
  const pack = index.bibles.find((b) => b.id === version);
  const offline = downloaded.includes("bible:" + version);
  const chapterRef = { book, chapter };
  const before = adjacent(book, chapter, -1),
    after = adjacent(book, chapter, 1);
  const current = useMemo(
    () => rows?.filter((r) => r.book === book && r.chapter === chapter),
    [rows, book, chapter],
  );
  const savedNotes = vault.data.records.filter(
    (r) =>
      r.kind === "note" &&
      !r.deleted &&
      refOf(r)?.book &&
      chapters(refOf(r).book) >= refOf(r).chapter,
  );
  const chapterNotes = savedNotes.filter(
    (r) => refOf(r).book === book && refOf(r).chapter === chapter,
  );
  const atVerse = (n?: number) =>
    chapterNotes.filter((r) => (refOf(r).verseStart || undefined) === n);
  const chosen = verse
    ? { book, chapter, verseStart: verse.verse }
    : chapterRef;
  const existing = (kind: Kind) =>
    atVerse(verse?.verse).find((r) => noteKind(r) === kind);
  const readingAnchor = useRef<number | null>(null);
  const close = () => {
    readingAnchor.current = null;
    setPanel(undefined);
    setStatus("");
  };
  const show = (p: Panel) => {
    setQuery("");
    if (p === "appearance") {
      const el = body.current;
      const selected = el
        ?.querySelector(".b-selected")
        ?.getBoundingClientRect();
      const viewport = el?.getBoundingClientRect();
      readingAnchor.current =
        selected &&
        viewport &&
        selected.top < viewport.bottom &&
        selected.bottom > viewport.top
          ? place.verse
          : position.current;
    }
    setPanel(p);
    setStatus("");
    setLimit(30);
  };
  const scrollToVerse = (n: number, centered = false) => {
    const el = body.current;
    if (!el) return;
    const row = el.querySelector<HTMLElement>('[data-verse="' + n + '"]');
    el.scrollTop =
      n > 1 && row
        ? el.scrollTop +
          row.getBoundingClientRect().top -
          el.getBoundingClientRect().top -
          (centered ? el.clientHeight * 0.13 : 0)
        : 0;
  };
  useEffect(() => {
    let active = true;
    setRows(undefined);
    setError(false);
    if (pack && (online || offline))
      void bibleRows(pack)
        .then((data) => {
          if (active) setRows(data);
        })
        .catch(() => {
          if (active) setError(true);
        });
    return () => {
      active = false;
    };
  }, [pack, online, offline, retry]);
  useLayoutEffect(() => {
    position.current = place.verse;
    scrollToVerse(place.verse, !!place.selection);
  }, [place]);
  useLayoutEffect(() => {
    if (current)
      scrollToVerse(
        readingAnchor.current ?? position.current,
        !!place.selection &&
          (readingAnchor.current ?? position.current) === place.verse,
      );
  }, [current, appearance, focus]);
  useEffect(() => {
    if (!current?.length) return;
    const el = body.current!;
    let timer: number | undefined;
    const save = () => {
      vault.data.reader = {
        book,
        chapter,
        verse: position.current,
        ...appearance,
      };
      void vault
        .save()
        .catch(() => setStatus("Unable to save your reading position."));
    };
    const delay = () => {
      clearTimeout(timer);
      timer = window.setTimeout(save, 500);
    };
    const scroll = () => {
      const top = el.getBoundingClientRect().top + 6;
      for (const row of el.querySelectorAll<HTMLElement>("[data-verse]")) {
        if (row.getBoundingClientRect().bottom > top) {
          position.current = Number(row.dataset.verse);
          break;
        }
      }
      delay();
    };
    delay();
    el.addEventListener("scroll", scroll, { passive: true });
    window.addEventListener("pagehide", save);
    return () => {
      el.removeEventListener("scroll", scroll);
      window.removeEventListener("pagehide", save);
      clearTimeout(timer);
      save();
    };
  }, [current, book, chapter, appearance, vault]);
  const here = () => ({ ...place, verse: position.current });
  const go = (dest: Passage, highlight?: Passage) => {
    past.current = [...past.current.slice(-59), here()];
    future.current = [];
    setPlace({
      book: dest.book,
      chapter: dest.chapter,
      verse: dest.verseStart ?? 1,
      selection:
        highlight ?? (dest.verseStart || dest.chapterEnd ? dest : undefined),
    });
    close();
  };
  const turn = (step: number) => {
    const dest = step === 1 ? after : before;
    if (dest)
      go(
        dest,
        selection &&
          selection.book === dest.book &&
          dest.chapter >= selection.chapter &&
          dest.chapter <= (selection.chapterEnd ?? selection.chapter)
          ? selection
          : undefined,
      );
  };
  const moveHistory = (back: boolean) => {
    const last = (back ? past : future).current.pop();
    if (last) {
      (back ? future : past).current.push(here());
      setPlace(last);
      close();
    }
  };
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (
        panel ||
        document.querySelector("dialog[open]") ||
        e.altKey ||
        e.ctrlKey ||
        e.metaKey ||
        e.shiftKey ||
        (e.target as HTMLElement)?.closest(
          "input,textarea,select,[contenteditable=true]",
        )
      )
        return;
      if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
        e.preventDefault();
        turn(e.key === "ArrowLeft" ? -1 : 1);
      }
      if (e.key === "Escape") setFocus(false);
    };
    window.addEventListener("keydown", key);
    return () => window.removeEventListener("keydown", key);
  });
  const actions = (v?: Verse) => {
    setVerse(v);
    const r = atVerse(v?.verse).find((r) => noteKind(r) === "note");
    setNote(r ? noteText(r) : "");
    show("actions");
  };
  const saveNote = async (kind: Kind, remove = false) => {
    const prior = existing(kind);
    setSaving(true);
    try {
      if (prior && (remove || kind !== "note"))
        await vault.deleteRecord("note", prior.id);
      else
        await vault.record("note", prior?.id ?? crypto.randomUUID(), {
          title: label(chosen) + " (" + version.toUpperCase() + ")",
          text:
            "[" + kind + "] " + (kind === "note" ? note.trim() : verse?.text),
          ref: {
            book,
            chapter,
            verseStart: verse?.verse ?? null,
            verseEnd: verse?.verse ?? null,
          },
          createdAt: prior?.data.createdAt ?? new Date().toISOString(),
        });
      onChange();
      if (kind === "note") close();
    } catch {
      setStatus("Could not save your changes. Try again.");
    } finally {
      setSaving(false);
    }
  };
  const share = async (copy: boolean) => {
    if (!verse) return;
    const text =
      verse.text + "\n" + label(chosen) + " (" + version.toUpperCase() + ")";
    const url = new URL(location.pathname, location.origin);
    url.searchParams.set("passage", label(chosen));
    url.searchParams.set("translation", version);
    try {
      if (!copy && navigator.share)
        await navigator.share({ text, url: url.toString() });
      else {
        await navigator.clipboard.writeText(text + (copy ? "" : "\n" + url));
        setStatus(copy ? "Verse copied." : "Verse and link copied.");
      }
    } catch (e) {
      if ((e as Error).name !== "AbortError")
        setStatus("Unable to share. Select the text to copy it.");
    }
  };
  const search = query.trim();
  const found = panel === "search" ? citations(search) : [];
  const refs =
    found[0]?.start === 0 && found.at(-1)?.end === search.length ? found : [];
  const results = useMemo(
    () =>
      panel === "search" && !refs.length && search.length >= 3
        ? (rows?.filter((v) =>
            v.text.toLowerCase().includes(search.toLowerCase()),
          ) ?? [])
        : [],
    [panel, search, rows, refs.length],
  );
  const titles = {
    books: "Choose a book",
    chapters: pick + " · Chapter",
    verses: label(chapterRef) + " · Verse",
    search: "Search Bible",
    appearance: "Reading appearance",
    saved: "Saved verses & notes",
    actions: label(chosen),
    options: "Bible tools",
  };
  const theme = {
    "--verse-size": appearance.size + "px",
    "--verse-height": appearance.height,
    "--verse-face": appearance.serif
      ? "Georgia, 'Times New Roman', serif"
      : "system-ui, sans-serif",
  } as CSSProperties;
  const tools = (kind: Panel, icon: string) => (
    <button
      title={titles[kind]}
      aria-label={titles[kind]}
      onClick={() => show(kind)}
    >
      {icon === "Aa" ? <span className="b-aa">Aa</span> : <Icon name={icon} />}
    </button>
  );
  const focusButton = (
    <button
      title={focus ? "Exit focus mode" : "Focus mode"}
      aria-label={focus ? "Exit focus mode" : "Focus mode"}
      onClick={() => {
        setFocus(!focus);
        close();
      }}
    >
      <Icon name="focus" />
    </button>
  );
  const download = pack && (
    <button
      className="secondary"
      disabled={!online}
      onClick={() => {
        close();
        void onDownload(pack);
      }}
    >
      <Icon name="download" />
      {offline
        ? "Refresh downloaded Bible"
        : "Download " +
          pack.title +
          " · " +
          (pack.bytes / 1048576).toFixed(1) +
          " MB"}
    </button>
  );
  const historyButtons = (
    <>
      <button
        aria-label="Reading history back"
        title="Reading history back"
        disabled={!past.current.length}
        onClick={() => moveHistory(true)}
      >
        <Icon name="previous" />
      </button>
      <button
        aria-label="Reading history forward"
        title="Reading history forward"
        disabled={!future.current.length}
        onClick={() => moveHistory(false)}
      >
        <Icon name="next" />
      </button>
    </>
  );
  const savedRows = savedNotes.filter((r) => noteKind(r) === filter).reverse();
  return (
    <section
      className={"b-reader" + (focus ? " b-focus" : "")}
      style={theme}
      aria-label="Bible reader"
    >
      {!focus && (
        <div className="b-tools">
          <button className="b-home" aria-label="Back to Today" onClick={exit}>
            <Icon name="previous" />
          </button>
          <div className="b-extra">{historyButtons}</div>
          <button
            className="b-picker"
            onClick={() => show("books")}
            aria-label={"Choose book and chapter, " + label(chapterRef)}
          >
            <span>{label(chapterRef)}</span>
            <Icon name="down" />
          </button>
          <select
            aria-label="Translation"
            value={version}
            onChange={(e) =>
              setVersion(e.target.value as Profile["translation"])
            }
          >
            <option value="kjv">KJV</option>
            <option value="shona">Shona</option>
          </select>
          <div className="b-right">
            {tools("search", "search")}
            {tools("appearance", "Aa")}
            <div className="b-extra">
              {tools("saved", "bookmark")}
              {focusButton}
            </div>
            {tools("options", "more")}
          </div>
        </div>
      )}
      <div
        className="b-scroll"
        ref={body}
        tabIndex={0}
        aria-label={label(chapterRef)}
        onTouchStart={(e) => {
          const t = e.touches[0];
          touch.current =
            e.touches.length === 1 ? { x: t.clientX, y: t.clientY } : null;
        }}
        onTouchEnd={(e) => {
          const start = touch.current;
          touch.current = null;
          if (!start || start.x < 28 || start.x > window.innerWidth - 28)
            return;
          const end = e.changedTouches[0],
            dx = end.clientX - start.x;
          if (
            Math.abs(dx) > 72 &&
            Math.abs(dx) > 2 * Math.abs(end.clientY - start.y)
          )
            turn(dx < 0 ? 1 : -1);
        }}
      >
        <div className="b-page">
          <div className="b-title" aria-live="polite">
            <div className="b-overline">
              {names.indexOf(book) < 39 ? "Old Testament" : "New Testament"}
            </div>
            <h1>{label(chapterRef)}</h1>
            <div>
              {version === "kjv" ? "King James Version" : "Shona Bible"}
              {current?.length ? " · " + current.length + " verses" : ""}
            </div>
          </div>
          {!pack ? (
            <p role="status">
              Waiting for the Bible library. Check your connection if this is
              your first visit.
            </p>
          ) : !online && !offline ? (
            <p role="status">
              Choose a downloaded translation or reconnect to download this
              Bible.
            </p>
          ) : error ? (
            <p role="alert">
              Could not load this Bible.{" "}
              <button onClick={() => setRetry(retry + 1)}>Retry</button>
            </p>
          ) : !current ? (
            <p role="status">Loading Scripture…</p>
          ) : !current.length ? (
            <p>No verses found in this chapter.</p>
          ) : (
            current.map((r) => {
              const selected = selection && includesVerse(selection, r);
              const kinds = atVerse(r.verse).map(noteKind);
              return (
                <button
                  key={r.verse}
                  data-verse={r.verse}
                  aria-label={
                    "Verse " +
                    r.verse +
                    ". " +
                    r.text +
                    (kinds.length ? ". " + kinds.join(", ") : "")
                  }
                  className={
                    "b-verse" +
                    (selected ? " b-selected" : "") +
                    (kinds.includes("highlight") ? " b-marked" : "")
                  }
                  onClick={() => actions(r)}
                >
                  <span className="b-gutter">
                    {r.verse}
                    {kinds.includes("bookmark") && <Icon name="bookmark" />}
                    {kinds.includes("note") && <Icon name="My Study" />}
                  </span>
                  <span>{r.text}</span>
                </button>
              );
            })
          )}
          {!!current?.length && (
            <div className="b-end">
              <button className="quiet" onClick={() => actions()}>
                <Icon name="My Study" />
                {existingChapter(chapterNotes)
                  ? "Edit chapter note"
                  : "Add chapter note"}
              </button>
              <button className="quiet" onClick={() => scrollToVerse(1)}>
                Chapter start
              </button>
            </div>
          )}
        </div>
      </div>
      <div className="b-rail">
        <button
          aria-label={"Previous chapter" + (before ? ", " + label(before) : "")}
          disabled={!before}
          onClick={() => turn(-1)}
        >
          <Icon name="previous" />
          <span>{before ? label(before) : "Previous"}</span>
        </button>
        <div>
          {focus && focusButton}
          <button
            className="b-jump"
            disabled={!current?.length}
            onClick={() => show("verses")}
          >
            {focus ? label(chapterRef) : "Go to verse"}
            <Icon name="down" />
          </button>
        </div>
        <button
          aria-label={"Next chapter" + (after ? ", " + label(after) : "")}
          disabled={!after}
          onClick={() => turn(1)}
        >
          <span>{after ? label(after) : "Next"}</span>
          <Icon name="next" />
        </button>
      </div>

      {!panel && status && <p role="status">{status}</p>}
      {panel && (
        <PanelDialog key={panel} title={titles[panel]} close={close}>
          {panel === "books" && (
            <>
              <input
                type="search"
                aria-label="Find a book"
                placeholder="Find a book"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
              />
              {!search && (
                <button
                  className="quiet"
                  onClick={() => {
                    setPick(book);
                    show("chapters");
                  }}
                >
                  Chapters in {book}
                  <Icon name="next" />
                </button>
              )}
              {[names.slice(0, 39), names.slice(39)].map((list, i) => {
                const matching = list.filter((b) =>
                  b.toLowerCase().includes(search.toLowerCase()),
                );
                return matching.length ? (
                  <div key={i}>
                    <h3>{i ? "New Testament" : "Old Testament"}</h3>
                    <div className="b-books">
                      {matching.map((b) => (
                        <button
                          key={b}
                          aria-current={book === b}
                          onClick={() => {
                            setPick(b);
                            show("chapters");
                          }}
                        >
                          {b}
                        </button>
                      ))}
                    </div>
                  </div>
                ) : null;
              })}
              {!names.some((b) =>
                b.toLowerCase().includes(search.toLowerCase()),
              ) && <p>No books found.</p>}
            </>
          )}
          {panel === "chapters" && (
            <>
              <button className="quiet" onClick={() => show("books")}>
                <Icon name="previous" />
                All books
              </button>
              <div className="b-numbers">
                {Array.from({ length: chapters(pick) }, (_, i) => (
                  <button
                    key={i}
                    aria-label={"Chapter " + (i + 1)}
                    aria-current={book === pick && chapter === i + 1}
                    onClick={() => go({ book: pick, chapter: i + 1 })}
                  >
                    {i + 1}
                  </button>
                ))}
              </div>
            </>
          )}
          {panel === "verses" && (
            <div className="b-numbers">
              {current?.map((v) => (
                <button
                  key={v.verse}
                  aria-label={"Verse " + v.verse}
                  onClick={() => go({ ...chapterRef, verseStart: v.verse })}
                >
                  {v.verse}
                </button>
              ))}
            </div>
          )}
          {panel === "search" && (
            <>
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  if (refs.length === 1) go(refs[0]);
                  else if (results.length === 1)
                    go({ ...results[0], verseStart: results[0].verse });
                }}
              >
                <input
                  type="search"
                  placeholder="John 3:16 or a phrase"
                  aria-label="Search Bible text or open a passage"
                  value={query}
                  onChange={(e) => {
                    setQuery(e.target.value);
                    setLimit(30);
                  }}
                />
              </form>
              <div className="b-results">
                {refs.length ? (
                  refs.map((r) => (
                    <button key={r.start} onClick={() => go(r)}>
                      Read {label(r)}
                      <Icon name="arrow" />
                    </button>
                  ))
                ) : !rows ? (
                  <p>Load a Bible to search its text.</p>
                ) : search.length < 3 ? (
                  <p>
                    Enter a reference or at least three characters to search{" "}
                    {version.toUpperCase()}.
                  </p>
                ) : (
                  <>
                    <p role="status">
                      {results.length
                        ? results.length.toLocaleString() + " results"
                        : "No verses found. Try a shorter phrase."}
                    </p>
                    {results.slice(0, limit).map((r) => {
                      const p = {
                        book: r.book,
                        chapter: r.chapter,
                        verseStart: r.verse,
                      };
                      return (
                        <button key={label(p)} onClick={() => go(p)}>
                          <strong>{label(p)}</strong>
                          <span>{r.text}</span>
                        </button>
                      );
                    })}
                    {results.length > limit && (
                      <button onClick={() => setLimit(limit + 30)}>
                        More results
                      </button>
                    )}
                  </>
                )}
              </div>
            </>
          )}
          {panel === "appearance" && (
            <div className="b-stack">
              <p className="b-preview">
                {current?.[0]?.text ?? label(chapterRef)}
              </p>
              <div className="b-group">
                {[true, false].map((serif) => (
                  <button
                    key={String(serif)}
                    aria-pressed={appearance.serif === serif}
                    onClick={() => setAppearance({ ...appearance, serif })}
                  >
                    {serif ? "Serif" : "Sans serif"}
                  </button>
                ))}
              </div>
              <label>
                Text size · {appearance.size}
                <input
                  type="range"
                  min={15}
                  max={32}
                  value={appearance.size}
                  onChange={(e) =>
                    setAppearance({
                      ...appearance,
                      size: Number(e.target.value),
                    })
                  }
                />
              </label>
              <label>
                Line spacing · {appearance.height.toFixed(2)}
                <input
                  type="range"
                  min={1.3}
                  max={2}
                  step={0.05}
                  value={appearance.height}
                  onChange={(e) =>
                    setAppearance({
                      ...appearance,
                      height: Number(e.target.value),
                    })
                  }
                />
              </label>
              <div className="b-group">
                <button
                  className="secondary"
                  onClick={() =>
                    setAppearance({ serif: true, size: 20, height: 1.65 })
                  }
                >
                  Reset
                </button>
                <button onClick={close}>Done</button>
              </div>
            </div>
          )}
          {panel === "saved" && (
            <>
              <div className="b-group">
                {(["bookmark", "highlight", "note"] as const).map((k, i) => (
                  <button
                    key={k}
                    aria-pressed={k === filter}
                    onClick={() => setFilter(k)}
                  >
                    {["Bookmarks", "Highlights", "Notes"][i]}
                  </button>
                ))}
              </div>
              <div className="b-results">
                {!savedRows.length ? (
                  <p>Tap a verse to save it here.</p>
                ) : (
                  savedRows.map((r) => (
                    <button key={r.id} onClick={() => go(cleanRef(refOf(r)))}>
                      <strong>{label(cleanRef(refOf(r)))}</strong>
                      <span>{noteText(r)}</span>
                    </button>
                  ))
                )}
              </div>
            </>
          )}
          {panel === "actions" && (
            <div className="b-stack">
              {verse && (
                <>
                  <p className="b-preview">{verse.text}</p>
                  <div className="b-group">
                    <button
                      disabled={saving}
                      aria-pressed={!!existing("bookmark")}
                      onClick={() => void saveNote("bookmark")}
                    >
                      <Icon name="bookmark" />
                      {existing("bookmark") ? "Remove bookmark" : "Bookmark"}
                    </button>
                    <button
                      disabled={saving}
                      aria-pressed={!!existing("highlight")}
                      onClick={() => void saveNote("highlight")}
                    >
                      {existing("highlight") ? "Remove highlight" : "Highlight"}
                    </button>
                  </div>
                  <div className="b-group">
                    <button
                      className="secondary"
                      onClick={() => void share(true)}
                    >
                      Copy verse
                    </button>
                    <button
                      className="secondary"
                      onClick={() => void share(false)}
                    >
                      <Icon name="share" />
                      Share verse
                    </button>
                  </div>
                  <button
                    className="quiet"
                    onClick={() => {
                      close();
                      onPassage(chosen, version);
                    }}
                  >
                    Open passage link <Icon name="arrow" />
                  </button>
                </>
              )}
              <label>
                Private Bible note
                <textarea
                  rows={3}
                  value={note}
                  onChange={(e) => setNote(e.target.value)}
                />
              </label>
              <div className="b-group">
                {existing("note") && (
                  <button
                    className="secondary"
                    disabled={saving}
                    onClick={() => void saveNote("note", true)}
                  >
                    Remove note
                  </button>
                )}
                <button
                  disabled={saving || !note.trim()}
                  onClick={() => void saveNote("note")}
                >
                  Save note
                </button>
              </div>
            </div>
          )}
          {panel === "options" && (
            <div className="b-stack">
              <div className="b-group">
                {historyButtons}
                <button
                  aria-label="Focus mode"
                  onClick={() => {
                    setFocus(true);
                    close();
                  }}
                >
                  <Icon name="focus" />
                  Focus mode
                </button>
              </div>
              <button className="secondary" onClick={() => show("appearance")}>
                <Icon name="Settings" />
                Reading appearance
              </button>
              <button className="secondary" onClick={() => show("saved")}>
                <Icon name="bookmark" />
                Saved verses &amp; notes
              </button>
              <button className="secondary" onClick={() => actions()}>
                <Icon name="My Study" />
                Chapter note
              </button>
              {download}
              <small>
                Tap a verse for notes, highlights and sharing. Swipe or use the
                arrow keys to turn chapters.
              </small>
            </div>
          )}
          {status && <p role="status">{status}</p>}
        </PanelDialog>
      )}
    </section>
  );
}

function existingChapter(notes: RecordData[]) {
  return notes.some((r) => !refOf(r).verseStart && noteKind(r) === "note");
}

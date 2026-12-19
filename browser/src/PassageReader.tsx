import { useEffect, useRef, useState, type ReactNode } from "react";
import {
  adjacent,
  citations,
  includesVerse,
  label,
  type Passage,
  type Verse,
} from "./scripture";
import { getPack, verifiedJson } from "./storage";

type Pack = { id: string; path: string; sha256: string; title: string };
type Options = {
  packs: Pack[];
  translation: string;
  passage: Passage;
  onClose: () => void;
};

export function Scripture({
  text,
  reading,
  onOpen,
}: {
  text: string;
  reading?: Passage;
  onOpen: (p: Passage) => void;
}) {
  const prose = (value: string) =>
    value
      .split(/\*([^*\n]{1,100})\*/g)
      .map((part, i) => (i % 2 ? <em key={i}>{part}</em> : part));
  const nodes: ReactNode[] = [];
  let from = 0;
  for (const p of citations(text, reading)) {
    const title = label(p);
    const link = new URL(location.href);
    link.searchParams.set("passage", title);
    nodes.push(
      prose(text.slice(from, p.start)),
      <a
        key={p.start}
        className="citation"
        aria-label={"Read " + title}
        href={link.href}
        onClick={(e) => {
          if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
          e.preventDefault();
          onOpen(p);
        }}
      >
        {text.slice(p.start, p.end)}
      </a>,
    );
    from = p.end;
  }
  return (
    <>
      {nodes}
      {prose(text.slice(from))}
    </>
  );
}

const loaded = new Map<string, Promise<Verse[]>>();
export async function bibleRows(pack: Pack) {
  const key = pack.id + pack.sha256;
  let pending = loaded.get(key);
  if (!pending) {
    pending = (async () =>
      (await getPack<Verse[]>("bible:" + pack.id)) ??
      (await verifiedJson<Verse[]>(pack.path, pack.sha256)))();
    loaded.set(key, pending);
    pending.catch(() => loaded.delete(key));
  }
  return pending;
}
export function PassageReader({
  passage: p,
  translation,
  packs,
  onClose,
}: Options) {
  const dialog = useRef<HTMLDialogElement>(null);
  const body = useRef<HTMLDivElement>(null);
  const [version, setVersion] = useState(translation);
  const [rows, setRows] = useState<Verse[]>();
  const [error, setError] = useState("");
  const [retry, setRetry] = useState(0);
  const [chapter, setChapter] = useState<Passage>();
  const [status, setStatus] = useState("");
  const pack = packs.find((x) => x.id === version);
  useEffect(() => {
    const el = dialog.current!;
    el.showModal();
    return () => el.close();
  }, []);
  useEffect(() => {
    let ignore = false;
    setError("");
    setRows(undefined);
    if (pack)
      void bibleRows(pack)
        .then((data) => {
          if (!ignore) setRows(data);
        })
        .catch(() => {
          if (!ignore)
            setError(
              "This Bible is unavailable. Reconnect or choose a downloaded translation.",
            );
        });
    return () => {
      ignore = true;
    };
  }, [pack, p.book, retry]);
  useEffect(() => {
    if (!body.current) return;
    body.current.scrollTop = 0;
    if (chapter)
      body.current.querySelector("mark")?.scrollIntoView({ block: "center" });
  }, [chapter, rows]);
  const verses = rows?.filter((r) => includesVerse(p, r));
  const shown = chapter
    ? rows?.filter(
        (r) => r.chapter === chapter.chapter && r.book === chapter.book,
      )
    : verses;
  const previous = chapter && adjacent(chapter.book, chapter.chapter, -1);
  const next = chapter && adjacent(chapter.book, chapter.chapter, 1);
  async function share() {
    const text =
      label(p) +
      " (" +
      version.toUpperCase() +
      ")\n" +
      verses?.map((r) => r.chapter + ":" + r.verse + " " + r.text).join("\n");
    const url = new URL(location.href);
    url.searchParams.set("passage", label(p));
    url.searchParams.set("translation", version);
    try {
      if (navigator.share) await navigator.share({ text, url: url.href });
      else {
        await navigator.clipboard.writeText(text + "\n" + url.href);
        setStatus("Passage and link copied");
      }
    } catch (e) {
      if ((e as Error).name !== "AbortError")
        setStatus("Could not share. Select the text to copy it.");
    }
  }
  return (
    <dialog
      ref={dialog}
      className="passage"
      aria-labelledby="passage-title"
      onClose={onClose}
    >
      <div className="passage-head">
        <div>
          <div className="eyebrow">
            {chapter ? "Chapter view" : "Bible reading"}
          </div>
          <h1 id="passage-title">{chapter ? label(chapter) : label(p)}</h1>
        </div>
        <select
          aria-label="Passage translation"
          value={version}
          onChange={(e) => {
            setVersion(e.target.value);
            const url = new URL(location.href);
            url.searchParams.set("translation", e.target.value);
            history.replaceState(history.state, "", url);
            setStatus("");
          }}
        >
          {packs.map((b) => (
            <option key={b.id} value={b.id}>
              {b.title}
            </option>
          ))}
        </select>
        <form method="dialog">
          <button className="close" autoFocus aria-label="Close passage">
            ×
          </button>
        </form>
      </div>
      <div
        ref={body}
        className="passage-body prose"
        tabIndex={0}
        aria-label="Passage text"
      >
        {error ? (
          <>
            <p role="alert">{error}</p>
            <button onClick={() => setRetry(retry + 1)}>Try again</button>
          </>
        ) : !shown ? (
          <p role="status">Opening passage…</p>
        ) : !shown.length ? (
          <p>No verses found in this translation.</p>
        ) : (
          shown.map((r, i) => (
            <div key={r.chapter + ":" + r.verse}>
              {!chapter &&
                p.chapterEnd &&
                shown[i - 1]?.chapter !== r.chapter && (
                  <h2>
                    {p.book} {r.chapter}
                  </h2>
                )}
              <p>
                <sup>{r.verse}</sup>{" "}
                {chapter &&
                (p.verseStart || p.chapterEnd) &&
                includesVerse(p, r) ? (
                  <mark>{r.text}</mark>
                ) : (
                  r.text
                )}
              </p>
            </div>
          ))
        )}
      </div>
      <div className="passage-actions">
        {chapter && (
          <button
            className="secondary"
            disabled={!previous}
            aria-label="Previous chapter"
            onClick={() => setChapter(previous)}
          >
            ←
          </button>
        )}
        <button
          onClick={() =>
            setChapter(
              chapter ? undefined : { book: p.book, chapter: p.chapter },
            )
          }
        >
          {chapter ? "Passage" : "Read full chapter"}
        </button>
        {chapter && (
          <button
            className="secondary"
            disabled={!next}
            aria-label="Next chapter"
            onClick={() => setChapter(next)}
          >
            →
          </button>
        )}
        {!chapter && (
          <button
            disabled={!verses?.length}
            className="secondary"
            onClick={() => void share()}
          >
            Share passage
          </button>
        )}
        <span role="status">{status}</span>
      </div>
    </dialog>
  );
}

import { useEffect, useLayoutEffect, useState, useRef } from "react";
import {
  getDocument,
  version,
  GlobalWorkerOptions,
  TextLayer,
  type PDFDocumentProxy,
  type RenderTask,
} from "pdfjs-dist";
import worker from "pdfjs-dist/build/pdf.worker.min.mjs?url";
import type { Lesson } from "./domain";
import type { Vault } from "./storage";
import { Icon } from "./Today";
import { citations, label, type Passage } from "./scripture";
import { studyPdf } from "./pdfTextLayer";
import { Scripture } from "./PassageReader";

GlobalWorkerOptions.workerSrc = worker;
const runtime = import.meta.env.DEV
  ? "/node_modules/pdfjs-dist/"
  : `/assets/pdfjs-${version}/`;
type Props = {
  lesson: Lesson;
  kind: "guide" | "studentPdf";
  source: NonNullable<Lesson["guide"]>;
  vault: Vault;
  passages: Passage[];
  onPassage: (p: Passage) => void;
  close: () => void;
};
type Tool = "Scripture" | "Notes" | "Saved" | "Search" | "Pages";
const normal = (s: string) => s.replace(/\s+/g, " ").trim();
// Keep lines together across print columns and undo word breaks at line ends.
export function pageParagraphs(
  items: ({ str: string; hasEOL: boolean } | { type: string })[],
) {
  const lines = items
    .map((t) => {
      if (!("str" in t)) return "";
      if (/^[A-Z][A-Z /&’'():-]{2,}$/.test(t.str.trim()))
        return "\n" + t.str + "\n";
      return t.str + (t.hasEOL ? "\n" : " ");
    })
    .join("")
    .replace(/([a-z])-\s*\n\s*([a-z])/g, "$1$2")
    .replace(/^\s*(\d{1,3})\s+\1\s*\n/, "")
    .replace(/(SEARCH|ANSWER)\s+TITLE\s*:\s*/g, "$1 TITLE\n")
    .split("\n")
    .map(normal)
    .filter(Boolean);
  const paragraphs: string[] = [];
  let heading = false;
  for (const line of lines) {
    const isTitle =
      /^[A-Z][A-Z /&’'():-]{2,}$/.test(line) ||
      /^Lesson \d+[a-z]?$/i.test(line);
    if (
      !paragraphs.length ||
      isTitle ||
      heading ||
      /^\d+[.)] /.test(line) ||
      (/[.?!]$/.test(paragraphs.at(-1)!) &&
        /^[A-Z]/.test(line) &&
        paragraphs.at(-1)!.length > 220)
    )
      paragraphs.push(line);
    else paragraphs[paragraphs.length - 1] += " " + line;
    heading = isTitle;
  }
  return paragraphs
    .join("\n\n")
    .replaceAll(" ó ", " — ")
    .replace(/([a-z])í([st])\b/g, "$1’$2");
}
const getText = async (pdf: PDFDocumentProxy, n: number) => {
  const p = await pdf.getPage(n);
  const content = await p.getTextContent();
  return normal(pageParagraphs(content.items));
};
// Keep each positioned span owned by PDF.js. Link the characters inside it
// so that selecting across a reference still works in the printed layout.
function linkPrintedPassages(
  elements: HTMLElement[],
  reading: Passage | undefined,
  open: (passage: Passage) => void,
) {
  let body = "";
  const runs = elements.map((element) => {
    const text = element.textContent ?? "";
    const start = body.length;
    body += text + " ";
    return { element, text, start, end: start + text.length };
  });
  const links = citations(body, reading);
  for (const { element, text, start, end } of runs) {
    if (!text.trim()) continue;
    const parts: (Node | string)[] = [];
    let index = 0;
    for (const p of links) {
      if (p.end <= start || p.start >= end) continue;
      const from = Math.max(0, p.start - start);
      const until = Math.min(text.length, p.end - start);
      if (index > from || !text.slice(from, until).trim()) continue;
      const a = document.createElement("a");
      const url = new URL(location.href);
      url.searchParams.set("passage", label(p));
      a.href = url.href;
      a.textContent = text.slice(from, until);
      a.setAttribute("aria-label", "Read " + label(p));
      a.title = "Read " + label(p);
      if (p.start < start) a.tabIndex = -1;
      a.addEventListener("click", (event) => {
        if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey)
          return;
        event.preventDefault();
        if (!window.getSelection()?.toString()) open(p);
      });
      parts.push(text.slice(index, from), a);
      index = until;
    }
    if (parts.length) element.replaceChildren(...parts, text.slice(index));
  }
}

export default function DocumentReader({
  lesson,
  source,
  kind,
  vault,
  passages,
  onPassage,
  close,
}: Props) {
  const title = kind === "guide" ? "Teacher guide" : "Student PDF";
  const start = source.page ?? 1;
  const docs = (vault.data.documents ??= {});
  const saved = (docs[lesson.id + "|" + kind + "|" + source.path] ??= {
    page: start,
    bookmarks: [],
    notes: {},
    highlights: {},
  });
  const [page, setPage] = useState(saved.page);
  const [pdf, setPdf] = useState<PDFDocumentProxy>();
  const [size, setSize] = useState(0);
  const [scannedPages, setScannedPages] = useState<number[]>([]);
  const [reflow, setReflow] = useState(false);
  const [scale, setScale] = useState(1);
  const [textZoom, setTextZoom] = useState(1);
  const zoom = reflow ? textZoom : scale,
    setZoom = reflow ? setTextZoom : setScale;
  const [ready, setReady] = useState(false);
  const [error, setError] = useState("");
  const [retry, setRetry] = useState(0);
  const [status, setStatus] = useState("");
  const [tools, setTools] = useState<Tool | undefined>(
    window.innerWidth >= 1000 ? "Scripture" : undefined,
  );
  const [speaking, setSpeaking] = useState(false);
  const utterance = useRef<SpeechSynthesisUtterance | null>(null);
  const [focus, setFocus] = useState(false);
  const [selection, setSelection] = useState("");
  const [text, setText] = useState("");
  function stopReading() {
    if (utterance.current) {
      utterance.current = null;
      window.speechSynthesis?.cancel();
    }
    setSpeaking(false);
  }
  function readPage() {
    if (speaking) {
      stopReading();
      return;
    }
    if (!text) {
      setStatus("There is no readable text on this page.");
      return;
    }
    // Keep utterances short enough for browser voices that truncate long pages.
    let remaining = text;
    function next() {
      const limit = 240;
      let end = remaining.length;
      if (end > limit) {
        const sample = remaining.slice(0, limit);
        const boundary = Math.max(
          sample.lastIndexOf(". "),
          sample.lastIndexOf("\n"),
        );
        end = (boundary > 75 ? boundary : sample.lastIndexOf(" ")) + 1 || limit;
      }
      const speech = new SpeechSynthesisUtterance(remaining.slice(0, end));
      remaining = remaining.slice(end).trimStart();
      speech.lang = "en-GB";
      speech.onend = () => {
        if (utterance.current !== speech) return;
        if (remaining) next();
        else stopReading();
      };
      speech.onerror = () => {
        if (utterance.current === speech) {
          stopReading();
          setStatus("Narration is unavailable on this device.");
        }
      };
      utterance.current = speech;
      window.speechSynthesis.speak(speech);
    }
    setSpeaking(true);
    next();
  }
  useEffect(
    () => () => {
      if (utterance.current) {
        utterance.current = null;
        window.speechSynthesis?.cancel();
      }
    },
    [],
  );
  const openPrinted = useRef(onPassage);
  openPrinted.current = onPassage;
  const [query, setQuery] = useState("");
  const [hits, setHits] = useState<{ page: number; snippet: string }[]>([]);
  const [searching, setSearching] = useState(false);
  const [, update] = useState(0);
  const canvas = useRef<HTMLCanvasElement>(null),
    layer = useRef<HTMLDivElement>(null),
    view = useRef<HTMLDivElement>(null),
    dialog = useRef<HTMLDialogElement>(null);
  const scroll = useRef({ x: 0, y: 0 });
  const last = useRef(page);
  const [searchTarget, setSearchTarget] = useState<number>();
  const save = () => {
    update((n) => n + 1);
    void vault.save().catch(() => setStatus("Could not save this change."));
  };
  const go = (n: number) => {
    if (!pdf || n < 1 || n > pdf.numPages) return;
    if (n !== page) {
      setReady(false);
      stopReading();
    }
    setPage(n);
    saved.page = n;
    save();
    setSelection("");
    setStatus("");
    if (window.innerWidth < 1000) setTools(undefined);
    if (n === page) view.current?.scrollTo(0, 0);
  };
  useLayoutEffect(() => {
    const node = dialog.current!;
    node.showModal();
    const observer = new ResizeObserver(([entry]) =>
      setSize(Math.max(200, Math.floor(entry.contentRect.width))),
    );
    observer.observe(view.current!);
    return () => {
      observer.disconnect();
      node.close();
    };
  }, []);
  useEffect(() => {
    let active = true;
    setError("");
    setPdf(undefined);
    const controller = new AbortController();
    let task: ReturnType<typeof getDocument> | undefined;
    void studyPdf(source.path, controller.signal)
      .then(async ({ input, pages }) => {
        if (!active) return;
        task = getDocument({
          ...input,
          enableXfa: false,
          wasmUrl: new URL(runtime + "wasm/", location.origin).href,
          standardFontDataUrl: new URL(
            runtime + "standard_fonts/",
            location.origin,
          ).href,
        });
        const doc = await task.promise;
        if (!active) return;
        setScannedPages(pages);
        setPdf(doc);
        setPage((n) => Math.max(1, Math.min(n, doc.numPages)));
      })
      .catch(() => {
        if (active)
          setError(
            "Could not open the PDF. Reconnect or download the unit with its guide.",
          );
      });
    return () => {
      active = false;
      controller.abort();
      void task?.destroy();
    };
  }, [source.path, retry]);
  useEffect(() => {
    if (!pdf || !size || !layer.current || !canvas.current) return;
    let active = true,
      render: RenderTask | undefined,
      selectable: TextLayer | undefined;
    const surface = canvas.current!,
      el = layer.current!,
      viewport = view.current!;
    if (last.current !== page) {
      scroll.current = { x: 0, y: 0 };
      last.current = page;
    }
    setReady(false);
    setSelection("");
    setText("");
    void (async () => {
      const p = await pdf.getPage(page);
      if (!active) return;
      const base = p.getViewport({ scale: 1 });
      const renderScale = (Math.min(size - 4, 910) / base.width) * scale;
      const geometry = p.getViewport({ scale: renderScale });
      const dpr = Math.min(
        2.25,
        Math.max(1, devicePixelRatio),
        Math.sqrt(12500000 / (geometry.width * geometry.height)),
      );
      surface.width = Math.ceil(geometry.width * dpr);
      surface.height = Math.ceil(geometry.height * dpr);
      surface.style.width = geometry.width + "px";
      surface.style.height = geometry.height + "px";
      el.replaceChildren();
      el.style.setProperty("--total-scale-factor", String(renderScale));
      el.style.setProperty("--scale-factor", String(renderScale));
      render = p.render({
        canvas: surface,
        viewport: geometry,
        transform: [dpr, 0, 0, dpr, 0, 0],
      });
      await render.promise;
      if (!active) return;
      const data = await p.getTextContent();
      if (!active) return;
      setText(pageParagraphs(data.items));
      selectable = new TextLayer({
        textContentSource: data,
        container: el,
        viewport: geometry,
      });
      await selectable.render();
      if (!active) return;
      linkPrintedPassages(selectable.textDivs, passages[0], (p) =>
        openPrinted.current(p),
      );
      setReady(true);
      viewport.scrollTo(
        scroll.current.x * viewport.scrollWidth,
        scroll.current.y * viewport.scrollHeight,
      );
    })().catch((e) => {
      if (active && e.name !== "RenderingCancelledException")
        setError("Unable to render this page. Retry or open the original PDF.");
    });
    return () => {
      active = false;
      scroll.current = {
        x: viewport.scrollLeft / viewport.scrollWidth,
        y: viewport.scrollTop / viewport.scrollHeight,
      };
      render?.cancel();
      selectable?.cancel();
    };
  }, [pdf, size, scale, page]);
  useEffect(() => {
    const term = normal(query).toLowerCase();
    if (!pdf || term.length < 2) {
      setHits([]);
      setSearching(false);
      return;
    }
    let active = true;
    setSearching(true);
    setHits([]);
    const timer = window.setTimeout(async () => {
      const found: { page: number; snippet: string }[] = [];
      try {
        for (let n = 1; n <= pdf.numPages && active; n++) {
          const text = await getText(pdf, n);
          const i = text.toLowerCase().indexOf(term);
          if (i >= 0)
            found.push({
              page: n,
              snippet: text.slice(Math.max(0, i - 38), i + term.length + 65),
            });
          if (active && n % 5 === 0) setHits([...found]);
        }
        if (active) setHits(found);
      } catch {
        if (active) setStatus("Some pages could not be searched.");
      } finally {
        if (active) setSearching(false);
      }
    }, 280);
    return () => {
      active = false;
      clearTimeout(timer);
    };
  }, [query, pdf]);
  const highlights = saved.highlights[page] ?? [];
  // Character ranges preserve linked passages and selectable text in both views.
  useLayoutEffect(() => {
    if (!ready) return;
    const supportsRanges = CSS.highlights && typeof Highlight !== "undefined";
    if (!supportsRanges && searchTarget !== page) return;
    const root = reflow
      ? view.current?.querySelector(".doc-reflow")
      : layer.current;
    if (!root) return;
    const words: string[] = [];
    const positions: { node: Text; offset: number }[] = [];
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    let current: Node | null;
    while ((current = walker.nextNode())) {
      if (current.parentElement?.closest(".doc-listen, .doc-scan-note"))
        continue;
      const line = current.textContent ?? "";
      for (let offset = 0; offset < line.length; offset++) {
        if (
          /\s/.test(line[offset]) ||
          (!reflow &&
            line[offset] === "-" &&
            offset === line.length - 1 &&
            /[a-z]$/i.test(line.slice(0, offset)))
        )
          continue;
        words.push(line[offset].toLowerCase());
        positions.push({ node: current as Text, offset });
      }
    }
    const body = words.join("");
    const ranges = supportsRanges ? new Highlight() : undefined;
    let match: Range | undefined;
    for (const term of [
      ...highlights,
      ...(query.trim().length > 1 ? [query] : []),
    ]) {
      const q = term.toLowerCase().replace(/\s/g, "");
      if (!q) continue;
      for (let i = body.indexOf(q); i >= 0; i = body.indexOf(q, i + q.length)) {
        const from = positions[i],
          to = positions[i + q.length - 1];
        if (!from || !to) continue;
        const r = new Range();
        r.setStart(from.node, from.offset);
        r.setEnd(to.node, to.offset + 1);
        ranges?.add(r);
        if (term === query && !match) match = r;
      }
    }
    if (page === searchTarget && view.current) {
      const viewport = view.current;
      if (match) {
        const target = match.getBoundingClientRect();
        const frame = viewport.getBoundingClientRect();
        viewport.scrollBy({
          top: target.top - frame.top - frame.height * 0.32,
          left: target.left - frame.left - frame.width * 0.28,
        });
      }
      setSearchTarget(undefined);
    }
    if (!ranges) return;
    CSS.highlights.set("study-excerpt", ranges);
    return () => {
      CSS.highlights.delete("study-excerpt");
    };
  }, [page, reflow, ready, highlights, query, text, searchTarget]);
  useEffect(() => {
    if (
      !ready ||
      !layer.current ||
      (CSS.highlights && typeof Highlight !== "undefined")
    )
      return;
    const spans = Array.from(layer.current!.querySelectorAll("span")).filter(
      (s) => !s.querySelector("span"),
    );
    const corpus = spans
      .map((s) =>
        normal(s.textContent ?? "")
          .toLowerCase()
          .replace(/\s/g, ""),
      )
      .join("");
    const terms = [...highlights, ...(query.trim().length > 1 ? [query] : [])];
    const ranges = terms.flatMap((term) => {
      const q = term.toLowerCase().replace(/\s/g, "");
      const result: number[][] = [];
      if (!q) return result;
      for (
        let i = corpus.indexOf(q);
        i >= 0;
        i = corpus.indexOf(q, i + q.length)
      )
        result.push([i, i + q.length]);
      return result;
    });
    let index = 0;
    for (const span of spans) {
      const end = index + (span.textContent ?? "").replace(/\s/g, "").length;
      span.classList.toggle(
        "doc-highlight",
        ranges.some(([a, b]) => index < b && end > a),
      );
      index = end;
    }
  }, [ready, query, page, highlights]);
  const mark = saved.bookmarks.includes(page);
  const toggleMark = () => {
    saved.bookmarks = mark
      ? saved.bookmarks.filter((n) => n !== page)
      : [...saved.bookmarks, page].sort((a, b) => a - b);
    save();
  };
  const selected = () => {
    const s = window.getSelection();
    if (
      s &&
      view.current?.contains(s.anchorNode) &&
      view.current.contains(s.focusNode)
    )
      setSelection(normal(s.toString()));
    else if (!s?.toString()) setSelection("");
  };
  useEffect(() => {
    document.addEventListener("selectionchange", selected);
    return () => document.removeEventListener("selectionchange", selected);
  }, []);
  const pageLinks = new Map(
    citations(text, passages[0]).map((p) => [label(p), p]),
  );
  const otherPassages = passages.filter((p) => !pageLinks.has(label(p)));
  const savedPages = [
    ...new Set([
      ...saved.bookmarks,
      ...Object.keys(saved.notes).map(Number),
      ...Object.keys(saved.highlights).map(Number),
    ]),
  ].sort((a, b) => a - b);
  const toggle = (tool: Tool) => {
    setTools((t) => (t === tool ? undefined : tool));
    setFocus(false);
  };
  function showLink(p: Passage) {
    onPassage(p);
  }
  const action = (name: Tool, icon: string) => (
    <button
      aria-label={name}
      title={name}
      aria-pressed={tools === name}
      onClick={() => toggle(name)}
    >
      <Icon name={icon} />
      <span>{name}</span>
    </button>
  );
  return (
    <dialog
      ref={dialog}
      className={"doc-reader" + (focus ? " doc-focus" : "")}
      aria-label={title}
      onCancel={(e) => {
        e.preventDefault();
        if (tools && window.innerWidth < 1000) setTools(undefined);
        else close();
      }}
      onKeyDown={(e) => {
        if ((e.target as HTMLElement).closest("input,textarea,select")) return;
        if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
          e.preventDefault();
          go(page + (e.key === "ArrowLeft" ? -1 : 1));
        }
      }}
    >
      {!focus && (
        <div className="doc-head">
          <button
            aria-label="Return to lesson"
            title="Return to lesson"
            onClick={close}
          >
            <Icon name="previous" />
          </button>
          <div>
            <small>{title}</small>
            <h2>{lesson.title}</h2>
          </div>
          <button
            aria-label={reflow ? "Show original layout" : "Reading text"}
            title={reflow ? "Show original layout" : "Reading text"}
            aria-pressed={reflow}
            onClick={() => {
              stopReading();
              setReflow(!reflow);
              setSelection("");
              view.current?.scrollTo(0, 0);
            }}
          >
            Aa
          </button>
          <a
            target="_blank"
            rel="noreferrer"
            href={source.path + "#page=" + page}
            aria-label="Open original PDF"
            title="Open original PDF"
          >
            <Icon name="file" />
          </a>
          <button
            aria-label={mark ? "Remove bookmark" : "Bookmark page"}
            title={mark ? "Remove bookmark" : "Bookmark page"}
            aria-pressed={mark}
            onClick={toggleMark}
          >
            <Icon name="bookmark" />
          </button>
          <button
            onClick={() => {
              setFocus(true);
              setTools(undefined);
            }}
            aria-label="Focus mode"
            title="Focus mode"
          >
            <Icon name="focus" />
          </button>
        </div>
      )}
      {!focus && (
        <div className="doc-toolbar">
          {action("Search", "search")}
          {action("Scripture", "Bible")}
          {action("Notes", "pen")}
          {action("Saved", "bookmark")}
          {action("Pages", "list")}
        </div>
      )}
      <div className="doc-body">
        <div
          ref={view}
          tabIndex={0}
          className="doc-viewport"
          aria-label="Document page"
        >
          {error ? (
            <div className="doc-error" role="alert">
              {error}
              <button onClick={() => setRetry(retry + 1)}>Retry</button>
              <a
                target="_blank"
                rel="noreferrer"
                href={source.path + "#page=" + page}
              >
                Open original
              </a>
            </div>
          ) : (
            <>
              {!ready && (
                <span className="doc-loading" role="status">
                  Opening page…
                </span>
              )}
              {reflow && ready && (
                <article
                  className="doc-reflow"
                  style={{ fontSize: 20 * textZoom + "px" }}
                >
                  {text && window.speechSynthesis && (
                    <button className="doc-listen" onClick={readPage}>
                      <Icon name="listen" />
                      {speaking ? "Stop reading" : "Listen to page"}
                    </button>
                  )}
                  {text && scannedPages.includes(page) && (
                    <small className="doc-scan-note">
                      Text from a scan. Check the original for exact wording.
                    </small>
                  )}
                  {text ? (
                    text.split("\n\n").map((para, i) =>
                      /^[A-Z][A-Z /&’'():-]{2,}$/.test(para) ? (
                        <h3 key={i}>{para}</h3>
                      ) : (
                        <p key={i}>
                          <Scripture
                            text={para}
                            reading={passages[0]}
                            onOpen={showLink}
                          />
                        </p>
                      ),
                    )
                  ) : (
                    <>
                      <p>
                        This page has no readable text. Zoom in on the original
                        page.
                      </p>
                      <button onClick={() => setReflow(false)}>View PDF</button>
                    </>
                  )}
                </article>
              )}
              <div
                hidden={reflow}
                className="doc-paper"
                style={{ visibility: ready ? "visible" : "hidden" }}
              >
                <canvas ref={canvas} aria-label={"Page " + page} />
                <div className="doc-text" ref={layer} />
              </div>
            </>
          )}
        </div>
        {tools && (
          <div className="doc-side">
            <div className="sheet-head">
              <h2>{tools}</h2>
              <button
                aria-label="Close tools"
                onClick={() => setTools(undefined)}
              >
                <Icon name="close" />
              </button>
            </div>
            <div className="sheet-body">
              {tools === "Scripture" && (
                <>
                  <h3>Page {page}</h3>
                  <div className="l-passages">
                    {[...pageLinks].map(([key, p]) => (
                      <button key={key} onClick={() => showLink(p)}>
                        {key}
                      </button>
                    ))}
                  </div>
                  {!pageLinks.size && (
                    <small>
                      {text
                        ? "No references found on this page."
                        : "No searchable page text. Use the lesson references below."}
                    </small>
                  )}
                  {otherPassages.length > 0 && <h3>Other lesson passages</h3>}
                  <div className="l-passages">
                    {otherPassages.map((p) => (
                      <button key={label(p)} onClick={() => showLink(p)}>
                        {label(p)}
                      </button>
                    ))}
                  </div>
                </>
              )}
              {tools === "Notes" && (
                <>
                  <label>
                    Private notes · Page {page}
                    <textarea
                      rows={9}
                      placeholder="Discussion ideas, questions and reminders…"
                      value={saved.notes[page] ?? ""}
                      onChange={(e) => {
                        if (e.target.value) saved.notes[page] = e.target.value;
                        else delete saved.notes[page];
                        save();
                      }}
                    />
                  </label>
                  <small>Saved on this device in your profile.</small>
                  <div className="l-passages">
                    {citations(saved.notes[page] ?? "").map((p) => (
                      <button key={p.start} onClick={() => showLink(p)}>
                        {label(p)}
                      </button>
                    ))}
                  </div>
                  <h3>Highlights</h3>
                  {!highlights.length && (
                    <small>
                      Select printed text on a searchable page and choose
                      Highlight.
                    </small>
                  )}
                  {highlights.map((h, i) => (
                    <div key={i} className="doc-quote">
                      <Scripture text={h} onOpen={showLink} />
                      <button
                        onClick={() => {
                          const rest = highlights.filter((t) => t !== h);
                          if (rest.length) saved.highlights[page] = rest;
                          else delete saved.highlights[page];
                          save();
                        }}
                      >
                        Remove highlight
                      </button>
                    </div>
                  ))}
                </>
              )}
              {tools === "Search" && (
                <>
                  <input
                    autoFocus
                    type="search"
                    aria-label="Search PDF"
                    value={query}
                    placeholder="Find words in this PDF"
                    onChange={(e) => setQuery(e.target.value)}
                  />
                  <p role="status">
                    {searching
                      ? "Searching…"
                      : query.trim().length < 2
                        ? "Enter at least two characters to search all pages."
                        : hits.length + " matching pages"}
                  </p>
                  <div className="l-list">
                    {hits.map((h) => (
                      <button
                        key={h.page}
                        onClick={() => {
                          go(h.page);
                          setSearchTarget(h.page);
                        }}
                      >
                        Page {h.page} · {h.snippet}
                      </button>
                    ))}
                  </div>
                </>
              )}
              {tools === "Saved" && (
                <div className="l-list">
                  {!savedPages.length && (
                    <p>
                      Bookmark a page, highlight text or add a note to return
                      here.
                    </p>
                  )}
                  {savedPages.map((n) => (
                    <button key={n} onClick={() => go(n)}>
                      Page {n} ·{" "}
                      {saved.notes[n]?.slice(0, 96) ||
                        saved.highlights[n]?.[0]?.slice(0, 96) ||
                        "Bookmark"}
                    </button>
                  ))}
                </div>
              )}
              {tools === "Pages" && (
                <>
                  <button className="secondary" onClick={() => go(start)}>
                    Lesson start · Page {start}
                  </button>
                  <div className="b-numbers">
                    {Array.from({ length: pdf?.numPages ?? 0 }, (_, i) => (
                      <button
                        key={i}
                        aria-label={"Page " + (i + 1)}
                        aria-current={page === i + 1}
                        onClick={() => go(i + 1)}
                      >
                        {i + 1}
                      </button>
                    ))}
                  </div>
                </>
              )}
            </div>
          </div>
        )}
      </div>
      {selection && (
        <div className="doc-selection">
          <button
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => {
              saved.highlights[page] = [...new Set([...highlights, selection])];
              save();
              window.getSelection()?.removeAllRanges();
              setSelection("");
              setStatus("Highlight saved.");
            }}
          >
            Highlight
          </button>
          <button
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => {
              saved.notes[page] = [saved.notes[page], selection]
                .filter(Boolean)
                .join("\n");
              save();
              setTools("Notes");
              setSelection("");
              window.getSelection()?.removeAllRanges();
            }}
          >
            Add to notes
          </button>
        </div>
      )}
      {status && (
        <button className="quiet" onClick={() => setStatus("")} role="status">
          {status} ×
        </button>
      )}
      <div className="doc-foot">
        <div>
          <button
            aria-label="Previous page"
            disabled={page <= 1}
            onClick={() => go(page - 1)}
          >
            <Icon name="previous" />
          </button>
          <button aria-label="Go to page" onClick={() => toggle("Pages")}>
            {page} / {pdf?.numPages ?? "…"}
          </button>
          <button
            aria-label="Next page"
            disabled={!pdf || page >= pdf.numPages}
            onClick={() => go(page + 1)}
          >
            <Icon name="next" />
          </button>
        </div>
        {focus && (
          <button aria-label="Exit focus mode" onClick={() => setFocus(false)}>
            <Icon name="focus" />
          </button>
        )}
        <div>
          <button
            aria-label="Zoom out"
            disabled={zoom <= (reflow ? 0.75 : 0.5)}
            onClick={() => setZoom(Math.max(0.5, zoom - 0.25))}
          >
            <Icon name="minus" />
          </button>
          <button
            aria-label="Fit width"
            title="Fit width"
            onClick={() => setZoom(1)}
          >
            {Math.round(zoom * 100)}%
          </button>
          <button
            aria-label="Zoom in"
            disabled={zoom >= (reflow ? 2 : 4)}
            onClick={() => setZoom(Math.min(4, zoom + 0.25))}
          >
            <Icon name="plus" />
          </button>
        </div>
      </div>
    </dialog>
  );
}

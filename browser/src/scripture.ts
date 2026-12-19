import books from "./books.json";
export type Passage = {
  book: string;
  chapter: number;
  verseStart?: number;
  chapterEnd?: number;
  verseEnd?: number;
};
export type Citation = Passage & { start: number; end: number };
export type Verse = {
  book: string;
  chapter: number;
  verse: number;
  text: string;
};

const names = new Map<string, string>();
const variants: string[] = [];
const normalize = (s: string) => s.replace(/[\s.-]/g, "").toLowerCase();
for (const [book, data] of Object.entries(books)) {
  for (const alias of data.names) {
    names.set(normalize(alias), book);
    variants.push(
      alias.replaceAll(" ", "\\s*") +
        (alias.length <= 2 ? "(?=\\.?\\s*\\d+\\s*:)" : ""),
    );
  }
}
variants.push(
  "Dan-\\s+iel",
  "[12]\\s*Sam-\\s+uel",
  "Deuteron-\\s+omy",
  "Mat-\\s+thew",
  "Prove-\\s+rbs",
);
const point =
  "(\\d{1,3})(?:\\s*:\\s*(\\d{1,3}))?(?:\\s*(?:[-‐‑‒–—−]|through|to)\\s*(\\d{1,3})(?:\\s*:\\s*(\\d{1,3}))?)?(?:[ab]\\b)?(?!\\d|\\s*:\\s*\\d)";
const numbered =
  "[1-3][ \\t]*(?:Samuel|Kings|Chronicles|Corinthians|Thessalonians|Timothy|Peter|John|Sam|Chr|Chron|Cor|Thess?|Tim|Pet|Jn|Jhn|Joh|Kgs|Kngs|Th|Pt|Co|Ki|Sm|Sa|Pe|Ti|Ch)\\.?\\s*\\d";
const nextBook = new RegExp("^" + numbered, "i");
const bookNames = variants.sort((a, b) => b.length - a.length).join("|");
const qualifier = new RegExp(
  "^\\s+(?:in|of)\\s+(?:chapter|(" + bookNames + "))\\s+(\\d+)",
  "i",
);
const head = new RegExp(
  "\\b(?:(" +
    bookNames +
    ")(?!\\.\\s+chapters?\\b)\\.?\\s*(?:(?:chapters?|ch\\.)\\s*)?|(chapters?|ch\\.|verses?|vv?\\.)\\s*|(?=\\d{1,3}\\s*:\\s*\\d))" +
    "(?!" +
    numbered +
    ")" +
    point,
  "gi",
);
const continuation = new RegExp(
  "(\\s*(?:[,;]\\s*(?:and\\s+)?|&\\s*|\\band\\s+))" + point,
  "iy",
);
const clock = /^\s*(?:a\.?m\.?|p\.?m\.?|o.clock)\b/i;
const shortWords = /^(is|am|he|re|act|tit|song)$/;
function parse(
  book: string,
  chapter: number,
  asVerse: boolean,
  parts: string[],
): Passage | undefined {
  const bounds = books[book as keyof typeof books]?.limits;
  if (!bounds) return;
  const [a, b, c, d] = parts.map(Number);
  const single = bounds.length === 1 && (a > 1 || !!c);
  const relative = !b && (asVerse || single);
  const start = relative ? (single ? 1 : chapter) : a;
  const verse = relative ? a : b;
  const last = d || !verse ? c || start : start;
  const end = d || (verse ? c : 0);
  if (
    !bounds[start - 1] ||
    !bounds[last - 1] ||
    last < start ||
    (verse &&
      (verse > bounds[start - 1] ||
        end > bounds[last - 1] ||
        (last === start && end && end < verse))) ||
    parts.some((x) => x !== undefined && Number(x) === 0)
  )
    return;
  return {
    book,
    chapter: start,
    verseStart: verse || undefined,
    chapterEnd: last === start ? undefined : last,
    verseEnd: end || undefined,
  };
}
export function citations(text: string, context?: Passage): Citation[] {
  // Keep offsets identical to the scan, including the two-character Roman
  // prefix. Do not interpret a verse ending in 11 as the next book number.
  text = text.replace(
    /(?<![\w:\-–—,])(?:Il|11)(?=\s+(?:Timothy|Chronicles|Kings|Peter|Samuel|Corinthians|Thessalonians)\s+\d+\s*:)/g,
    "II",
  );
  const found: Citation[] = [];
  let anchor = context;
  head.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = head.exec(text))) {
    const explicit = m[1];
    const keyword = m[2];
    // Resolve nearby shorthand before falling back to the lesson reading.
    const previous = found.at(-1);
    const isVerse = !!keyword && /^v/i.test(keyword);
    const nearby =
      previous && !/[.!?\n]/.test(text.slice(previous.end, m.index))
        ? previous
        : undefined;
    const qualifierMatch =
      isVerse && qualifier.exec(text.slice(head.lastIndex));
    const local = isVerse
      ? nearby && !nearby.verseStart && !nearby.chapterEnd
        ? nearby
        : (anchor ?? nearby)
      : (context ?? nearby);
    const book = explicit
      ? names.get(normalize(explicit))
      : qualifierMatch && qualifierMatch[1]
        ? names.get(normalize(qualifierMatch[1]))
        : local?.book;
    if (
      !book ||
      (!explicit &&
        !keyword &&
        (clock.test(text.slice(head.lastIndex)) ||
          /^:\s+[A-Za-z]/.test(text.slice(head.lastIndex)) ||
          /(?:\b(?:(?<!beginning )at|by|until|about|around|before|after|nearly|almost|time)\s+|\d{1,3}:)$/i.test(
            text.slice(Math.max(0, m.index - 24), m.index),
          )))
    )
      continue;
    if (explicit && shortWords.test(explicit) && !m[4]) continue;
    let ref = parse(
      book,
      qualifierMatch ? Number(qualifierMatch[2]) : (local?.chapter ?? 1),
      isVerse,
      m.slice(3),
    );
    if (!ref) continue;
    // Follow the chapter under discussion, ignoring passing cross-references.
    const aside =
      /(?:like|with)\s*$/i.test(
        text.slice(Math.max(0, m.index - 9), m.index),
      ) || /^\s+and\s+\d+/.test(text.slice(head.lastIndex));
    if (
      !ref.chapterEnd &&
      !aside &&
      (!context ||
        (book === context.book &&
          ref.chapter >= context.chapter &&
          ref.chapter <= (context.chapterEnd ?? context.chapter)))
    )
      anchor = ref;
    found.push({ ...ref, start: m.index, end: head.lastIndex });
    while (true) {
      continuation.lastIndex = head.lastIndex;
      const next = continuation.exec(text);
      if (
        !next ||
        /^(?:[a-zA-Z]|\s*(?:B\.?C\.?|A\.?D\.?)\b)/i.test(
          text.slice(continuation.lastIndex, continuation.lastIndex + 6),
        )
      )
        break;
      // In “John 3:16, 1 Peter 2:9” the 1 belongs to the next book.
      if (
        /^[1-3]$/.test(next[2]) &&
        !next[3] &&
        !next[4] &&
        nextBook.test(text.slice(next.index + next[1].length))
      )
        break;
      const following: Passage | undefined = parse(
        book,
        ref.chapterEnd ?? ref.chapter,
        !!ref.verseStart && !next[1].includes(";"),
        next.slice(2),
      );
      if (!following) break;
      ref = following;
      head.lastIndex = continuation.lastIndex;
      found.push({
        ...ref,
        start: next.index + next[1].length,
        end: head.lastIndex,
      });
    }
  }
  return found;
}
export function label(p: Passage) {
  let s = p.book + " " + p.chapter;
  if (p.verseStart) s += ":" + p.verseStart;
  if (p.chapterEnd) s += "–" + p.chapterEnd;
  if (p.verseEnd) s += (p.chapterEnd ? ":" : "–") + p.verseEnd;
  return s;
}
export function includesVerse(p: Passage, r: Verse) {
  return (
    r.book === p.book &&
    r.chapter >= p.chapter &&
    r.chapter <= (p.chapterEnd ?? p.chapter) &&
    (r.chapter !== p.chapter || r.verse >= (p.verseStart ?? 1)) &&
    (r.chapter !== (p.chapterEnd ?? p.chapter) ||
      r.verse <=
        (p.verseEnd ?? (p.chapterEnd ? Infinity : (p.verseStart ?? Infinity))))
  );
}

export const bookNamesInOrder = Object.keys(books);
export const chapters = (name: string) =>
  books[name as keyof typeof books]?.limits.length ?? 0;

export function adjacent(
  book: string,
  chapter: number,
  step: number,
): Passage | undefined {
  const next = chapter + step;
  if (next >= 1 && next <= chapters(book)) return { book, chapter: next };
  const neighbor = bookNamesInOrder[bookNamesInOrder.indexOf(book) + step];
  return neighbor
    ? { book: neighbor, chapter: step === 1 ? 1 : chapters(neighbor) }
    : undefined;
}

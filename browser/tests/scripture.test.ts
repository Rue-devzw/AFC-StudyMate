import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { expect, it } from "vitest";
import {
  adjacent,
  citations,
  includesVerse,
  label,
  type Verse,
} from "../src/scripture";
import type { Lesson, Unit } from "../src/domain";

it("handles chapters, continuations, split words and numbered books without swallowing the next book", () => {
  const text =
    "II Kings 1:1 through 8:15; John 3:16, 18; 4:1–3, 1 Peter 2:9. Compare chapter 13, verses 35 and 36. Jude 5–7. At 8:31 in the morning.";
  expect(citations(text, { book: "Mark", chapter: 1 }).map(label)).toEqual([
    "2 Kings 1:1–8:15",
    "John 3:16",
    "John 3:18",
    "John 4:1–3",
    "1 Peter 2:9",
    "Mark 13",
    "Mark 13:35",
    "Mark 13:36",
    "Jude 1:5–7",
  ]);
  expect(
    citations(
      "Joshua 5:13 — Joshua\n2 Samuel 11:2 — David\nJohn 3:1,2\nJohn 10:29,30. Read verses 16-24 of chapter 15. See Isaiah 51, verses 9 and 17.",
      { book: "1 Chronicles", chapter: 13, chapterEnd: 17 },
    ).map(label),
  ).toEqual([
    "Joshua 5:13",
    "2 Samuel 11:2",
    "John 3:1",
    "John 3:2",
    "John 10:29",
    "John 10:30",
    "1 Chronicles 15:16–24",
    "1 Chronicles 15",
    "Isaiah 51",
    "Isaiah 51:9",
    "Isaiah 51:17",
  ]);
  expect(
    citations(
      "1 Sam- uel 1:1; Ps. 119:176; Gen. 1–2; John 3:99; Job 0:1; Luke 3:5-2",
    ).map(label),
  ).toEqual(["1 Samuel 1:1", "Psalms 119:176", "Genesis 1–2"]);
});

const read = <T>(path: string): T =>
  JSON.parse(readFileSync("public" + path, "utf8"));
const index = read<{ units: Unit[]; bibles: { path: string }[] }>(
  "/catalog/index.json",
);

it("opens matching student and teacher pages from either library or reader", () => {
  const entries = index.units.flatMap((u) => u.lessons);
  expect(entries.filter((l) => l.guide)).toHaveLength(715);
  expect(entries.filter((l) => l.studentPdf)).toHaveLength(507);
  for (const unit of index.units) {
    const lessons = read<Lesson[]>(unit.path);
    for (const l of unit.lessons) {
      const lesson = lessons.find((t) => t.id === l.id)!;
      for (const k of ["guide", "studentPdf"] as const) {
        if (l[k] || lesson[k]) {
          expect(l[k]).toEqual(lesson[k]);
          expect(unit.files.some((f) => f.path === l[k]!.path)).toBe(true);
        }
      }
    }
  }
  const search = entries.find((l) => l.id === "lesson_120")!;
  expect(search.guide?.page).toBe(9);
  expect(entries.find((l) => l.id === "answer_120")?.guide).toEqual(
    search.guide,
  );
  expect(entries.find((l) => l.id === "lesson_121")?.guide?.page).toBe(13);
});
it("returns the exact single verse and both inclusive boundaries from each translation", () => {
  for (const pack of index.bibles) {
    const rows = read<Verse[]>(pack.path);
    function passage(text: string) {
      const [p] = citations(text);
      return rows.filter((r) => includesVerse(p, r));
    }
    expect(passage("John 3:16")).toHaveLength(1);
    expect(
      passage("Genesis 1:31–2:3").map((r) => r.chapter + ":" + r.verse),
    ).toEqual(["1:31", "2:1", "2:2", "2:3"]);
    expect(passage("2 Kings 1:1–8:15")).toHaveLength(209);
    expect(passage("Genesis 1–2")).toHaveLength(56);
  }
});

it("audits the same fields and paragraph boundaries the reader displays, including every continuation", () => {
  const bibles = index.bibles.map(
    ({ path }) =>
      new Set(
        read<Verse[]>(path).map((r) => [r.book, r.chapter, r.verse].join("|")),
      ),
  );
  const counts: Record<string, number> = {};
  const missed: string[] = [];
  const targets = new Set<string>();
  let total = 0;
  const digest = createHash("sha256");
  for (const unit of index.units) {
    for (const lesson of read<Lesson[]>(unit.path)) {
      if (lesson.series === "discovery") {
        expect(lesson.guide?.page).toBeGreaterThan(0);
        expect(unit.lessons).toHaveLength(13);
      }
      const main = lesson.references.join("; ");
      const readings = citations(main);
      counts[lesson.series] = (counts[lesson.series] ?? 0) + 1;
      if (
        main !== "Review Quarter Texts" &&
        /\d/.test(
          readings.reduceRight(
            (s, m) => s.slice(0, m.start) + s.slice(m.end),
            main,
          ),
        )
      )
        missed.push(lesson.id + " reading " + main);
      const fields = [
        lesson.title,
        ...(lesson.title === main ? [] : [main]),
        ...lesson.sections.flatMap((s) => [s.title, ...s.text.split(/\n\n+/)]),
        ...lesson.questions,
      ];
      for (const text of fields) {
        // Catch the broken digit groups that would otherwise resolve to a
        // different, valid verse (e.g. 16:2 extracted as "1 6 : 2").
        if (
          [...text.matchAll(/\([\d \t]+:[\d \t–-]+\)/g)].some((m) =>
            /\d\s+\d/.test(m[0]),
          )
        ) {
          missed.push(lesson.id + " split digits in a reference");
        }
        const found = citations(text, readings[0]);
        for (const p of found) {
          const start = [p.book, p.chapter, p.verseStart ?? 1].join("|");
          const end = [p.book, p.chapterEnd ?? p.chapter, p.verseEnd ?? 1].join(
            "|",
          );
          if (!bibles.every((b) => b.has(start) && b.has(end)))
            missed.push(lesson.id + " unresolved " + label(p));
          digest.update(
            [lesson.id, p.start, p.end, label(p).replaceAll("–", "-")].join(
              "|",
            ) + "\n",
          );
          targets.add(label(p));
          total++;
        }
        // Independent scan also catches a named verse following an invalid citation.
        for (const m of text.matchAll(
          /\d+\s*:\s*\d+|\b(?:chapter|verse|vv?\.|ch\.)s?\s+\d+(?:[–-]\s*\d+)?/gi,
        )) {
          if (
            found.some(
              (p) => p.start <= m.index && p.end >= m.index + m[0].length,
            )
          )
            continue;
          const before = text.slice(Math.max(0, m.index - 24), m.index);
          const after = text.slice(m.index + m[0].length);
          // The clock-code puzzle follows Revelation 20:15. Its times run together in the original.
          if (
            lesson.id === "answer_115" &&
            (m[0] === "CHAPTER 11" ||
              (text.includes("Revelation 20:15") &&
                m.index > text.indexOf("Revelation 20:15")))
          )
            continue;
          if (lesson.id === "answer_144" && /^(6:55|9:15|9:17)$/.test(m[0]))
            continue;
          if (
            /^\d{1,2}:\d{2}$/.test(m[0]) &&
            (/\b(?:at|by|until|about|around|before|after|nearly|almost)\s+$/i.test(
              before,
            ) ||
              /^\s*(?:[ap]\.?m\.?|o.clock)/i.test(after) ||
              m[0].endsWith(":00"))
          )
            continue;
          missed.push(lesson.id + " " + before + m[0] + after.slice(0, 12));
        }
      }
    }
  }
  expect(counts).toEqual({
    beginners: 86,
    primaryPals: 156,
    answer: 208,
    search: 208,
    discovery: 143,
    daybreak: 1001,
  });
  expect(missed).toEqual([]);
  expect(total).toBe(27242);
  // Same lesson IDs, link positions and destinations as the Flutter audit.
  expect(digest.digest("hex")).toBe(
    "4c1cbbbd8eaecfeec9b6e2861e8e4f05992707c7be11cb3d7bd96e7af556ec5c",
  );
  for (const name of targets) {
    const linked = citations(name);
    if (linked.length !== 1 || label(linked[0]) !== name) missed.push(name);
  }
  expect(missed).toEqual([]);
  console.log(
    total,
    "links,",
    targets.size,
    "unique share targets verified in both Bibles",
  );
}, 30000);
it("moves across books and stops at both ends of the Bible", () => {
  expect(adjacent("Genesis", 1, -1)).toBeUndefined();
  expect(adjacent("Genesis", 50, 1)).toEqual({ book: "Exodus", chapter: 1 });
  expect(adjacent("Exodus", 1, -1)).toEqual({ book: "Genesis", chapter: 50 });
  expect(adjacent("Revelation", 22, 1)).toBeUndefined();
});

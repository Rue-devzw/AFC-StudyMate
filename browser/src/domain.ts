export const series = [
  "beginners",
  "primaryPals",
  "answer",
  "search",
  "discovery",
  "daybreak",
] as const;
export type Series = (typeof series)[number];
export const labels: Record<Series, string> = {
  beginners: "Beginners",
  primaryPals: "Primary Pals",
  answer: "Answer",
  search: "Search",
  discovery: "Discovery",
  daybreak: "Daybreak",
};
export interface Lesson {
  id: string;
  series: Series;
  unitId: string;
  title: string;
  references: string[];
  sections: { title: string; text: string }[];
  questions: string[];
  guide?: { path: string; page?: number };
  studentPdf?: { path: string; page?: number };
  audio?: string;
  sourceUrl: string;
  order: number;
}
export interface Unit {
  id: string;
  series: Series;
  title: string;
  path: string;
  sha256: string;
  bytes: number;
  lessons: {
    id: string;
    title: string;
    order: number;
    reading?: string;
    guide?: Lesson["guide"];
    studentPdf?: Lesson["studentPdf"];
  }[];
  files: {
    path: string;
    sha256: string;
    bytes: number;
    type: "guide" | "image" | "audio" | "pdf";
  }[];
}
export interface Profile {
  id: string;
  name: string;
  main: Series;
  following: Partial<Record<Series, string>>;
  periods: Partial<Record<Series, { start: string; end?: string }[]>>;
  showGuides: boolean;
  guidePreferenceSet?: boolean;
  translation: "kjv" | "shona";
  theme: "light" | "dark" | "system";
  colour: "forest" | "plum" | "ocean";
  textSize: number;
  audio: "recorded" | "device";
  reminders: Partial<Record<Series, string>>;
  accountId?: string;
  cloudRevision?: number;
}
export interface RecordData {
  profileId: string;
  kind: "completion" | "journal" | "note" | "memoryVerse";
  id: string;
  data: Record<string, unknown>;
  revision: number;
  dirty: boolean;
  deleted?: boolean;
  conflict?: Record<string, unknown>;
}
export interface Schedule {
  study_date: string;
  series: Series;
  lesson_id: string;
}
// Search 120 (God's Love) falls on Sunday 20 December 2026.
// Keys are Mondays. Use UTC for calendar arithmetic, never elapsed local hours.
export function effectiveSchedule(published: Schedule[]): Schedule[] {
  const keys = new Set(published.map((r) => r.series + r.study_date));
  const rows = [...published];
  for (let n = 1; n <= 208; n++) {
    const study_date = new Date(Date.UTC(2026, 11, 20 - 6 + (n - 120) * 7))
      .toISOString()
      .slice(0, 10);
    for (const series of ["search", "answer"] as const) {
      if (!keys.has(series + study_date))
        rows.push({
          series,
          study_date,
          lesson_id: (series === "search" ? "lesson_" : "answer_") + n,
        });
    }
  }
  return rows.sort((a, b) => a.study_date.localeCompare(b.study_date));
}
export function localDate(d = new Date()): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}
export function monday(d = new Date()): string {
  const x = new Date(d);
  x.setDate(x.getDate() - ((x.getDay() + 6) % 7));
  return localDate(x);
}
export function scheduledDate(s: Series, d = new Date()): string {
  return s === "daybreak" ? localDate(d) : monday(d);
}
export function createProfile(name: string, now = localDate()): Profile {
  return {
    id: crypto.randomUUID(),
    name,
    main: "search",
    following: { search: now, daybreak: now, discovery: now },
    periods: {
      search: [{ start: now }],
      daybreak: [{ start: now }],
      discovery: [{ start: now }],
    },
    showGuides: false,
    translation: "kjv",
    theme: "system",
    colour: "forest",
    textSize: 1,
    audio: "recorded",
    reminders: {},
  };
}
export function follow(
  p: Profile,
  s: Series,
  enabled: boolean,
  date = localDate(),
): Profile {
  const next = structuredClone(p);
  if (enabled && !next.following[s]) {
    next.following[s] = date;
    (next.periods[s] ??= []).push({ start: date });
  } else if (!enabled && next.following[s]) {
    delete next.following[s];
    const periods = (next.periods[s] ??= []);
    if (periods.length) periods[periods.length - 1].end = date;
  }
  return next;
}
export function catchUp(
  schedule: Schedule[],
  p: Profile,
  completed: Set<string>,
  today = localDate(),
): Schedule[] {
  const day = new Date(`${today}T12:00:00`);
  const week = monday(day);
  return schedule.filter(
    (s) =>
      p.following[s.series] &&
      s.study_date < (s.series === "daybreak" ? today : week) &&
      !completed.has(s.lesson_id) &&
      (p.periods[s.series] ?? []).some(
        (t) =>
          s.study_date >=
            (s.series === "daybreak"
              ? t.start
              : monday(new Date(`${t.start}T12:00:00`))) &&
          (!t.end || s.study_date < t.end),
      ),
  );
}
export function studyBand(members: number, studied: number): string {
  if (members < 5) return "Summary unavailable for privacy";
  const r = studied / members;
  return r < 0.25 ? "Low" : r < 0.5 ? "Some" : r < 0.75 ? "About half" : "Most";
}
export class ReadingSession {
  seconds = 0;
  reachedEnd = false;
  audioFinished = false;
  constructor(readonly words: number) {}
  tick(active: boolean) {
    if (active) this.seconds++;
  }
  get studied() {
    return (
      this.audioFinished ||
      (this.reachedEnd && this.seconds >= (this.words < 120 ? 15 : 60))
    );
  }
}

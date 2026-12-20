import { describe, it, expect } from "vitest";
import {
  createProfile,
  follow,
  catchUp,
  ReadingSession,
  studyBand,
  scheduledDate,
  effectiveSchedule,
} from "../src/domain";
describe("agreed study behaviour", () => {
  it("centres the numbered series on God's Love and honours regional exceptions", () => {
    const rows = effectiveSchedule([
      { series: "search", study_date: "2026-12-28", lesson_id: "special" },
    ]);
    expect(rows.filter((row) => row.series !== "discovery")).toHaveLength(416);
    for (const [day, n] of [
      [13, 119],
      [14, 120],
      [20, 120],
      [21, 121],
      [27, 121],
      [28, 122],
    ]) {
      const key = scheduledDate("search", new Date(2026, 11, day, 23, 59));
      const week = rows.filter((r) => r.study_date === key);
      expect(week.find((r) => r.series === "search")?.lesson_id).toBe(
        day === 28 ? "special" : "lesson_" + n,
      );
      expect(week.find((r) => r.series === "answer")?.lesson_id).toBe(
        "answer_" + n,
      );
    }
  });
  it("prepares Wednesday Discovery on Sunday and respects the regional calendar", () => {
    const rows = effectiveSchedule([]).filter(
      (row) => row.series === "discovery",
    );
    expect(new Set(rows.map((row) => row.lesson_id)).size).toBe(143);
    const at = (date: string) =>
      rows.find(
        (row) =>
          row.study_date ===
          scheduledDate("discovery", new Date(date + "T12:00:00")),
      )?.lesson_id;
    expect(at("2026-12-19")).toBe("discovery_30");
    expect(at("2026-12-20")).toBe("discovery_31");
    expect(at("2026-12-23")).toBe("discovery_31");
    expect(at("2026-12-30")).toBe("discovery_32");
    expect(at("2027-03-03")).toBe("discovery_41");
    expect(at("2027-03-10")).toBe("discovery_15");
    const regional = {
      series: "discovery" as const,
      study_date: "2026-12-21",
      lesson_id: "special",
    };
    expect(
      effectiveSchedule([regional]).filter(
        (r) => r.series === "discovery" && r.study_date === regional.study_date,
      ),
    ).toEqual([regional]);
    const profile = createProfile("Ruth", "2026-12-20");
    expect(catchUp(rows, profile, new Set(), "2026-12-23")).toHaveLength(0);
    expect(
      catchUp(rows, profile, new Set(), "2026-12-27").map((r) => r.lesson_id),
    ).toEqual(["discovery_31"]);
  });
  it("follows Daybreak and Discovery, without enabling reminders", () => {
    const p = createProfile("Ruth", "2026-10-10");
    expect(Object.keys(p.following)).toEqual([
      "search",
      "daybreak",
      "discovery",
    ]);
    expect(p.reminders).toEqual({});
  });
  it("keeps a separate follow start for each series and pauses catch-up when unfollowed", () => {
    let p = createProfile("Ruth", "2026-10-10");
    p = follow(p, "answer", true, "2026-10-12");
    p = follow(p, "answer", false, "2026-10-15");
    p = follow(p, "answer", true, "2026-10-26");
    const schedule = [
      {
        series: "answer" as const,
        study_date: "2026-10-05",
        lesson_id: "before",
      },
      {
        series: "answer" as const,
        study_date: "2026-10-12",
        lesson_id: "during",
      },
      {
        series: "answer" as const,
        study_date: "2026-10-19",
        lesson_id: "paused",
      },
      {
        series: "answer" as const,
        study_date: "2026-10-26",
        lesson_id: "after",
      },
    ];
    expect(
      catchUp(schedule, p, new Set(), "2026-11-03").map((s) => s.lesson_id),
    ).toEqual(["during", "after"]);
  });
  it("does not count future study twice or put it into catch-up", () => {
    const p = createProfile("Ruth", "2026-10-10");
    expect(
      catchUp(
        [{ series: "search", study_date: "2026-10-12", lesson_id: "future" }],
        p,
        new Set(["future"]),
        "2026-10-20",
      ),
    ).toEqual([]);
  });
  it("does not complete a glance or backgrounded reading", () => {
    const s = new ReadingSession(200);
    s.reachedEnd = true;
    for (let i = 0; i < 120; i++) s.tick(false);
    expect(s.studied).toBe(false);
    for (let i = 0; i < 59; i++) s.tick(true);
    expect(s.studied).toBe(false);
    s.tick(true);
    expect(s.studied).toBe(true);
  });
  it("requires finished audio, or time and reaching the end", () => {
    const s = new ReadingSession(200);
    for (let i = 0; i < 70; i++) s.tick(true);
    expect(s.studied).toBe(false);
    s.audioFinished = true;
    expect(s.studied).toBe(true);
  });
  it("hides small groups and does not reveal full completion", () => {
    expect(studyBand(4, 4)).toContain("privacy");
    expect(studyBand(5, 0)).toBe("Low");
    expect(studyBand(5, 2)).toBe("Some");
    expect(studyBand(5, 3)).toBe("About half");
    expect(studyBand(5, 4)).toBe("Most");
    expect(studyBand(5, 5)).toBe("Most");
  });
  it("uses a shared weekly key for Sunday and Wednesday", () => {
    expect(scheduledDate("search", new Date("2026-10-11T12:00:00"))).toBe(
      "2026-10-05",
    );
    expect(scheduledDate("discovery", new Date("2026-10-07T12:00:00"))).toBe(
      "2026-10-05",
    );
  });
});

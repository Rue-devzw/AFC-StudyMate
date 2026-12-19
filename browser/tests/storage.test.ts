import "fake-indexeddb/auto";
import { describe, it, expect, vi } from "vitest";
import { createProfile } from "../src/domain";
import { Vault, verifiedJson } from "../src/storage";
describe("profile vault", () => {
  it("protects private records with the optional PIN and preserves them on unlock", async () => {
    const v = new Vault({
      profile: createProfile("Ruth"),
      records: [],
      memberships: [],
    });
    await v.record("journal", "private", { text: "Private reflection" });
    await v.setPin("123456");
    await expect(Vault.open(v.data.profile.id, "999999")).rejects.toThrow(
      "Incorrect PIN",
    );
    const unlocked = await Vault.open(v.data.profile.id, "123456");
    expect(unlocked.data.records[0].data.text).toBe("Private reflection");
    await unlocked.setPin("");
    expect((await Vault.open(v.data.profile.id)).data.profile.name).toBe(
      "Ruth",
    );
  });
  it("restores reading positions and teacher preparation only for their owner", async () => {
    const a = new Vault({
      profile: createProfile("A"),
      records: [],
      memberships: [],
    });
    const b = new Vault({
      profile: createProfile("B"),
      records: [],
      memberships: [],
    });
    a.data.lessonPlaces = { lesson_120: { part: "questions", offset: 0.3 } };
    a.data.documents = {
      guide: {
        page: 10,
        bookmarks: [9],
        notes: { 9: "John 3:16" },
        highlights: { 10: ["God’s Love"] },
      },
    };
    await Promise.all([a.save(), b.save()]);
    const loaded = (await Vault.open(a.data.profile.id)).data;
    expect(loaded.documents).toEqual(a.data.documents);
    expect(loaded.lessonPlaces).toEqual(a.data.lessonPlaces);
    expect(
      (await Vault.open(b.data.profile.id)).data.documents,
    ).toBeUndefined();
  });
  it("keeps records and following separate on a shared device", async () => {
    const a = new Vault({
      profile: createProfile("A"),
      records: [],
      memberships: [],
    });
    const b = new Vault({
      profile: createProfile("B"),
      records: [],
      memberships: [],
    });
    await a.record("completion", "lesson", { completedAt: "2026-10-10" });
    await b.save();
    expect((await Vault.open(b.data.profile.id)).data.records).toEqual([]);
    await a.record("completion", "lesson", { completedAt: "2026-11-10" });
    expect(a.data.records).toHaveLength(1);
    expect(a.data.records[0].data.completedAt).toBe("2026-10-10");
  });
});

describe("download integrity", () => {
  it("rejects a curriculum file with an unexpected checksum", async () => {
    const fetchMock = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValue(new Response("[]"));
    try {
      await expect(verifiedJson("/unit.json", "incorrect")).rejects.toThrow(
        "integrity",
      );
    } finally {
      fetchMock.mockRestore();
    }
  });
});

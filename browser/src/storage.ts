import { openDB } from "idb";
import type { Profile, RecordData, Unit, Lesson, Schedule } from "./domain";
import type { SupabaseClient } from "@supabase/supabase-js";
const db = openDB("afm-sear-studymate", 1, {
  upgrade(db) {
    for (const name of ["profiles", "packs", "meta"])
      db.createObjectStore(name);
  },
});
const encoder = new TextEncoder();
const decoder = new TextDecoder();
export type VaultData = {
  lessonPlaces?: Record<string, { part: string; offset: number }>;
  lessonDisplay?: { size: number; spacing: number; serif: boolean };
  documents?: Record<
    string,
    {
      page: number;
      bookmarks: number[];
      notes: Record<number, string>;
      highlights: Record<number, string[]>;
    }
  >;
  reader?: {
    book: string;
    chapter: number;
    verse: number;
    size: number;
    height: number;
    serif: boolean;
  };
  profile: Profile;
  records: RecordData[];
  memberships: string[];
};
type Envelope = {
  id: string;
  name: string;
  locked: boolean;
  salt?: number[];
  iv?: number[];
  cipher?: number[];
  plain?: VaultData;
};
async function pinKey(pin: string, salt: Uint8Array) {
  const material = await crypto.subtle.importKey(
    "raw",
    encoder.encode(pin),
    "PBKDF2",
    false,
    ["deriveKey"],
  );
  return crypto.subtle.deriveKey(
    {
      name: "PBKDF2",
      salt: salt as BufferSource,
      iterations: 210000,
      hash: "SHA-256",
    },
    material,
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt", "decrypt"],
  );
}
export class Vault {
  private key?: CryptoKey;
  private salt?: Uint8Array;
  private serial = Promise.resolve();
  constructor(public data: VaultData) {}
  static async list(): Promise<Pick<Envelope, "id" | "name" | "locked">[]> {
    return ((await (await db).getAll("profiles")) as Envelope[]).map(
      ({ id, name, locked }) => ({ id, name, locked }),
    );
  }
  static async open(id: string, pin?: string): Promise<Vault> {
    const row = (await (await db).get("profiles", id)) as Envelope;
    if (!row) throw Error("Profile not found");
    if (!row.locked) return new Vault(row.plain!);
    if (!pin) throw Error("Enter this profile’s PIN");
    try {
      const salt = new Uint8Array(row.salt!);
      const key = await pinKey(pin, salt);
      const plain = await crypto.subtle.decrypt(
        { name: "AES-GCM", iv: new Uint8Array(row.iv!) },
        key,
        new Uint8Array(row.cipher!),
      );
      const vault = new Vault(JSON.parse(decoder.decode(plain)));
      vault.key = key;
      vault.salt = salt;
      return vault;
    } catch {
      throw Error("Incorrect PIN");
    }
  }
  async setPin(pin: string) {
    if (pin && !/^\d{4,12}$/.test(pin))
      throw Error("Use 4–12 digits for the PIN");
    this.salt = pin ? crypto.getRandomValues(new Uint8Array(16)) : undefined;
    this.key = pin ? await pinKey(pin, this.salt!) : undefined;
    await this.save();
  }
  async save() {
    const snapshot = structuredClone(this.data);
    const key = this.key;
    const salt = this.salt;
    const task = this.serial
      .catch(() => {})
      .then(async () => {
        const row: Envelope = {
          id: snapshot.profile.id,
          name: snapshot.profile.name,
          locked: !!key,
        };
        if (key) {
          const iv = crypto.getRandomValues(new Uint8Array(12));
          row.salt = Array.from(salt!);
          row.iv = Array.from(iv);
          row.cipher = Array.from(
            new Uint8Array(
              await crypto.subtle.encrypt(
                { name: "AES-GCM", iv },
                key,
                encoder.encode(JSON.stringify(snapshot)),
              ),
            ),
          );
        } else row.plain = snapshot;
        await (await db).put("profiles", row, snapshot.profile.id);
      });
    this.serial = task;
    await task;
  }
  async record(
    kind: RecordData["kind"],
    id: string,
    data: Record<string, unknown>,
  ) {
    const existing = this.data.records.find(
      (r) => r.kind === kind && r.id === id,
    );
    if (kind === "completion" && existing && !existing.deleted) return;
    const row = {
      profileId: this.data.profile.id,
      kind,
      id,
      data,
      revision: existing?.revision ?? 0,
      dirty: true,
    };
    if (existing) Object.assign(existing, row);
    else this.data.records.push(row);
    await this.save();
  }
  async deleteRecord(kind: RecordData["kind"], id: string) {
    const r = this.data.records.find((r) => r.kind === kind && r.id === id);
    if (r) {
      r.deleted = true;
      r.dirty = true;
      await this.save();
    }
  }
}
export async function meta<T>(key: string): Promise<T | undefined> {
  return (await db).get("meta", key);
}
export async function setMeta(key: string, value: unknown) {
  await (await db).put("meta", value, key);
}
export async function packs(): Promise<string[]> {
  return (await db).getAllKeys("packs") as Promise<string[]>;
}
export async function getPack<T>(id: string): Promise<T | undefined> {
  return (await db).get("packs", id);
}
export async function removePack(id: string) {
  const cache = await caches.open("study-files-v1");
  const saved = (await meta<string[]>(`files:${id}`)) ?? [];
  const others = (await packs()).filter((p) => p !== id);
  const retained = new Set(
    (
      await Promise.all(others.map((p) => meta<string[]>(`files:${p}`)))
    ).flatMap((x) => x ?? []),
  );
  for (const path of saved) if (!retained.has(path)) await cache.delete(path);
  await (await db).delete("packs", id);
  await (await db).delete("meta", "edition:" + id);
  await (await db).delete("meta", `files:${id}`);
}
export async function verifiedJson<T>(path: string, sha: string): Promise<T> {
  if (path.startsWith("published:")) {
    const value = await meta<T>(path);
    if (!value) throw Error("Published curriculum is unavailable locally");
    return value;
  }
  const response = await fetch(path);
  if (!response.ok) throw Error(`Download failed (${response.status})`);
  const bytes = await response.arrayBuffer();
  const hash = Array.from(
    new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
  )
    .map((x) => x.toString(16).padStart(2, "0"))
    .join("");
  if (hash !== sha)
    throw Error("Download integrity check failed; retry the unit");
  return JSON.parse(decoder.decode(bytes));
}
async function storeUnit(unit: Unit, data: Lesson[]) {
  const tx = (await db).transaction(["packs", "meta"], "readwrite");
  await Promise.all([
    tx.objectStore("packs").put(data, unit.id),
    tx.objectStore("meta").put(unit.sha256, "edition:" + unit.id),
    tx.done,
  ]);
}

export async function loadUnit(unit: Unit, online: boolean) {
  const data = await getPack<Lesson[]>(unit.id);
  if (!online || (data && (await meta("edition:" + unit.id)) === unit.sha256))
    return data;
  try {
    const fresh = await verifiedJson<Lesson[]>(unit.path, unit.sha256);
    // Preserve offline recordings when upgrading a previously saved edition.
    if (data) {
      for (const row of fresh)
        row.audio ??= data.find((r) => r.id === row.id)?.audio;
      await storeUnit(unit, fresh);
    }
    return fresh;
  } catch (error) {
    if (data) return data;
    throw error;
  }
}

export async function download(
  unit: Unit,
  includeGuides: boolean,
  cloud?: SupabaseClient | null,
) {
  const data = await verifiedJson<Lesson[]>(unit.path, unit.sha256);
  const cache = await caches.open("study-files-v1");
  const files: string[] = [];
  if (cloud) {
    const result = await cloud
      .from("narrations")
      .select("lesson_id,storage_path")
      .in(
        "lesson_id",
        data.map((l) => l.id),
      );
    if (result.error) throw result.error;
    for (const r of result.data ?? []) {
      const url = cloud.storage.from("study-audio").getPublicUrl(r.storage_path)
        .data.publicUrl;
      const response = await fetch(url);
      if (!response.ok)
        throw Error("A recording could not be downloaded. Retry the unit.");
      await cache.put(url, response);
      files.push(url);
      const lesson = data.find((l) => l.id === r.lesson_id);
      if (lesson) lesson.audio = url;
    }
  }
  for (const f of unit.files) {
    if (f.type === "guide" && !includeGuides) continue;
    const response = await fetch(f.path);
    if (!response.ok)
      throw Error("A unit file failed to download. Retry to finish.");
    const bytes = await response.arrayBuffer();
    const hash = Array.from(
      new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
    )
      .map((x) => x.toString(16).padStart(2, "0"))
      .join("");
    if (hash !== f.sha256) throw Error("Unit file integrity check failed");
    const headers = new Headers({
      "Content-Type": response.headers.get("Content-Type") ?? "application/pdf",
    });
    await cache.put(f.path, new Response(bytes, { headers }));
    files.push(f.path);
  }
  await setMeta(`files:${unit.id}`, files);
  await storeUnit(unit, data);
  await navigator.storage?.persist?.();
}
export async function downloadBible(pack: {
  id: string;
  path: string;
  sha256: string;
}) {
  await (
    await db
  ).put(
    "packs",
    await verifiedJson(pack.path, pack.sha256),
    `bible:${pack.id}`,
  );
}
export async function loadSchedules(): Promise<Schedule[]> {
  return (await meta<Schedule[]>("schedule")) ?? [];
}

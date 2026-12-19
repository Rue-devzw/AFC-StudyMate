import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import type { Vault } from "./storage";
import type { Profile, RecordData, Schedule } from "./domain";
export const configured =
  !!import.meta.env.VITE_SUPABASE_URL &&
  !!import.meta.env.VITE_SUPABASE_ANON_KEY;
export function client(profileId: string): SupabaseClient | null {
  if (!configured) return null;
  return createClient(
    import.meta.env.VITE_SUPABASE_URL,
    import.meta.env.VITE_SUPABASE_ANON_KEY,
    { auth: { storageKey: `studymate-account-${profileId}` } },
  );
}
export async function sync(vault: Vault, cloud: SupabaseClient) {
  const {
    data: { user },
  } = await cloud.auth.getUser();
  if (!user) throw Error("Sign in to sync this profile");
  const p = vault.data.profile;
  if (p.accountId && p.accountId !== user.id)
    throw Error("This profile belongs to another account");
  const { data: remote, error: readError } = await cloud
    .from("study_profiles")
    .select("*")
    .eq("id", p.id)
    .maybeSingle();
  if (readError) throw readError;
  const cloudData = { ...p };
  delete cloudData.accountId;
  delete cloudData.cloudRevision;
  if (!remote) {
    const { error } = await cloud
      .from("study_profiles")
      .insert({ id: p.id, owner_id: user.id, data: cloudData });
    if (error) throw error;
    p.cloudRevision = 1;
  } else if (p.cloudRevision && remote.revision !== p.cloudRevision) {
    throw Error(
      "Profile preferences changed on another device. Import the cloud profile before saving preferences.",
    );
  } else {
    const { data: revision, error } = await cloud.rpc("update_study_profile", {
      profile_id: p.id,
      data: cloudData,
      expected_revision: remote.revision,
    });
    if (error) throw error;
    p.cloudRevision = revision;
  }
  p.accountId = user.id;
  for (const row of vault.data.records.filter((r) => r.dirty)) {
    const { data: revision, error } = await cloud.rpc("write_study_record", {
      profile_id: p.id,
      kind: row.kind,
      record_id: row.id,
      data: row.data,
      expected_revision: row.revision,
      deleted: row.deleted ?? false,
    });
    if (error) {
      if (error.code === "40001") {
        const { data: remoteRecord, error: conflictError } = await cloud
          .from("study_records")
          .select("*")
          .eq("profile_id", p.id)
          .eq("kind", row.kind)
          .eq("record_id", row.id)
          .single();
        if (conflictError) throw conflictError;
        if (row.kind === "completion") {
          row.revision = remoteRecord.revision;
          row.dirty = false;
        } else {
          row.conflict = remoteRecord.data;
          row.revision = remoteRecord.revision;
        }
      } else throw error;
    } else {
      row.revision = revision;
      row.dirty = false;
      delete row.conflict;
    }
  }
  const records = await allRows<{
    kind: RecordData["kind"];
    record_id: string;
    data: Record<string, unknown>;
    revision: number;
    deleted: boolean;
  }>(cloud, "study_records", "*", ["kind", "record_id"], { profile_id: p.id });
  for (const r of records ?? []) {
    const existing = vault.data.records.find(
      (x) => x.kind === r.kind && x.id === r.record_id,
    );
    if (existing?.dirty) continue;
    const mapped: RecordData = {
      profileId: p.id,
      kind: r.kind,
      id: r.record_id,
      data: r.data,
      revision: r.revision,
      dirty: false,
      deleted: r.deleted,
    };
    if (existing) Object.assign(existing, mapped);
    else vault.data.records.push(mapped);
  }
  const members = await allRows<{ class_id: string }>(
    cloud,
    "class_memberships",
    "class_id",
    ["class_id"],
    { profile_id: p.id },
  );
  vault.data.memberships = (members ?? []).map((m) => m.class_id);
  await vault.save();
}
export async function remoteProfiles(
  cloud: SupabaseClient,
): Promise<Profile[]> {
  const {
    data: { user },
  } = await cloud.auth.getUser();
  if (!user) return [];
  const data = await allRows<{ data: Profile; id: string; revision: number }>(
    cloud,
    "study_profiles",
    "*",
    ["id"],
  );
  return (data ?? []).map((r) => ({
    ...r.data,
    id: r.id,
    accountId: user.id,
    cloudRevision: r.revision,
  }));
}
export async function calendar(cloud: SupabaseClient): Promise<Schedule[]> {
  return allRows<Schedule>(cloud, "sear_schedule", "*", [
    "study_date",
    "series",
  ]);
}

export async function allRows<T>(
  cloud: SupabaseClient,
  table: string,
  columns: string,
  order: string[],
  filter: Record<string, string> = {},
): Promise<T[]> {
  const rows: T[] = [];
  for (let offset = 0; ; offset += 1000) {
    let request = cloud.from(table).select(columns);
    for (const [key, value] of Object.entries(filter))
      request = request.eq(key, value);
    for (const key of order) request = request.order(key) as typeof request;
    const { data, error } = await request.range(offset, offset + 999);
    if (error) throw error;
    rows.push(...((data ?? []) as unknown as T[]));
    if ((data ?? []).length < 1000) return rows;
  }
}
export async function publishedLessons(cloud: SupabaseClient) {
  return allRows<{ content: import("./domain").Lesson; unit_id: string }>(
    cloud,
    "lessons",
    "content,unit_id",
    ["id"],
  );
}

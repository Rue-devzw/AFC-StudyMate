import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { beforeAll, afterAll, describe, it, expect } from "vitest";
let db: PGlite;
const owner = "00000000-0000-0000-0000-000000000001",
  teacher = "00000000-0000-0000-0000-000000000002",
  stranger = "00000000-0000-0000-0000-000000000003",
  regional = "00000000-0000-0000-0000-000000000004";
const church = "10000000-0000-0000-0000-000000000001",
  group = "20000000-0000-0000-0000-000000000001",
  profile = "30000000-0000-0000-0000-000000000001";
async function asUser(id: string, sql: string) {
  await db.exec(
    `reset role; select set_config('request.jwt.claim.sub','${id}',false); set role authenticated;`,
  );
  try {
    return await db.query(sql);
  } finally {
    await db.exec("reset role;");
  }
}
beforeAll(async () => {
  db = new PGlite();
  await db.exec(
    `create role anon;create role authenticated;create schema auth;create schema storage;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;grant usage on schema auth to authenticated,anon;grant execute on function auth.uid() to authenticated,anon;create table storage.buckets(id text primary key,name text,public boolean);create table storage.objects(id uuid,bucket_id text);alter table storage.objects enable row level security;`,
  );
  await db.exec(
    readFileSync(
      resolve("../supabase/migrations/202610100001_studymate.sql"),
      "utf8",
    ),
  );
  await db.exec(
    `insert into auth.users values('${owner}'),('${teacher}'),('${stranger}'),('${regional}');insert into public.regional_staff values('${regional}','administrator');insert into public.churches(id,name,location) values('${church}','Pilot','Harare');insert into public.classes(id,church_id,name,series,meeting_day) values('${group}','${church}','Search','search',7);insert into public.class_teachers values('${group}','${teacher}');insert into public.study_profiles(id,owner_id) values('${profile}','${owner}');insert into public.curriculum_units(id,series,title,source_url,published) values('unit','search','Unit','https://www.apostolicfaith.org',true);insert into public.lessons values('lesson','unit','search','Study','{}','https://www.apostolicfaith.org',true);insert into public.sear_schedule values('2026-10-05','search','lesson');`,
  );
}, 30000);
afterAll(async () => {
  await db.close();
});
describe("Supabase access and privacy (real PostgreSQL)", () => {
  it("allows free self-enrolment, but not enrolling another profile", async () => {
    await asUser(
      owner,
      `insert into public.class_memberships(class_id,profile_id) values('${group}','${profile}')`,
    );
    await expect(
      asUser(
        stranger,
        `insert into public.class_memberships(class_id,profile_id) values('${group}','${profile}')`,
      ),
    ).rejects.toThrow();
  });
  it("keeps individual records and membership lists hidden from teachers", async () => {
    await asUser(
      owner,
      `select public.write_study_record('${profile}','completion','lesson','{}',0)`,
    );
    expect(
      (await asUser(teacher, "select * from public.study_records")).rows,
    ).toEqual([]);
    expect(
      (await asUser(teacher, "select * from public.class_memberships")).rows,
    ).toEqual([]);
  });
  it("rejects unrelated accounts reading a summary", async () => {
    await expect(
      asUser(
        stranger,
        `select public.class_study_summary('${group}','2026-10-05')`,
      ),
    ).rejects.toThrow("Not authorised");
  });
  it("hides groups below five, and returns only broad ranges above five", async () => {
    expect(
      (
        await asUser(
          teacher,
          `select public.class_study_summary('${group}','2026-10-05') as band`,
        )
      ).rows[0],
    ).toEqual({ band: "Summary unavailable for privacy" });
    for (let i = 2; i <= 5; i++) {
      const id = `30000000-0000-0000-0000-${String(i).padStart(12, "0")}`;
      await db.exec(
        `insert into public.study_profiles(id,owner_id) values('${id}','${owner}');insert into public.class_memberships(class_id,profile_id) values('${group}','${id}');`,
      );
    }
    expect(
      (
        await asUser(
          teacher,
          `select public.class_study_summary('${group}','2026-10-05') as band`,
        )
      ).rows[0],
    ).toEqual({ band: "Low" });
  });
  it("allows teachers to edit meeting details, not the calendar or series", async () => {
    await asUser(
      teacher,
      `select public.update_class_details('${group}','Sunday study',7,'09:30')`,
    );
    await expect(
      asUser(
        teacher,
        `select public.update_class_details('${group}','Moved',1,'09:30')`,
      ),
    ).rejects.toThrow();
    await asUser(
      teacher,
      `update public.classes set series='answer' where id='${group}'`,
    );
    expect(
      (await db.query(`select series from public.classes where id='${group}'`))
        .rows[0],
    ).toEqual({ series: "search" });
    await expect(
      asUser(
        teacher,
        `insert into public.sear_schedule values('2026-10-12','search','lesson')`,
      ),
    ).rejects.toThrow();
  });
  it("preserves private text on a stale write and rejects cross-profile writes", async () => {
    await asUser(
      owner,
      `select public.write_study_record('${profile}','journal','note','{"text":"original"}',0)`,
    );
    await expect(
      asUser(
        owner,
        `select public.write_study_record('${profile}','journal','note','{"text":"overwrite"}',0)`,
      ),
    ).rejects.toThrow("Study record conflict");
    await expect(
      asUser(
        stranger,
        `select public.write_study_record('${profile}','journal','note','{}',1)`,
      ),
    ).rejects.toThrow("Not authorised");
  });
  it("limits creation of official listings to regional administrators", async () => {
    await expect(
      asUser(
        owner,
        `insert into public.churches(name,location) values('Fake','Anywhere')`,
      ),
    ).rejects.toThrow();
    await asUser(
      regional,
      `insert into public.churches(name,location) values('Approved','Bulawayo')`,
    );
  });
  it("rejects mismatched series and non-Monday weekly calendar dates", async () => {
    await expect(
      asUser(
        regional,
        "insert into public.sear_schedule values('2026-10-12','answer','lesson')",
      ),
    ).rejects.toThrow();
    await expect(
      asUser(
        regional,
        "insert into public.sear_schedule values('2026-10-13','search','lesson')",
      ),
    ).rejects.toThrow();
  });
});

import { it, expect } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import { allRows } from "../src/cloud";
it("loads the full regional library across the API page limit", async () => {
  const source = Array.from({ length: 1792 }, (_, id) => ({ id }));
  let pages = 0;
  const builder = {
    order() {
      return this;
    },
    eq() {
      return this;
    },
    async range(start: number, end: number) {
      pages++;
      return { data: source.slice(start, end + 1), error: null };
    },
  };
  const cloud = {
    from: () => ({ select: () => builder }),
  } as unknown as SupabaseClient;
  const rows = await allRows<{ id: number }>(cloud, "lessons", "*", ["id"]);
  expect(rows).toHaveLength(1792);
  expect(rows.at(-1)?.id).toBe(1791);
  expect(pages).toBe(2);
});

import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { afterEach, expect, it, vi } from "vitest";
import manifest from "../../assets/pdf_ocr/manifest.json";
import { citations, label } from "../src/scripture";
import { studyPdf } from "../src/pdfTextLayer";

const path = "/catalog/files/e652765151200c80.pdf";
const original = readFileSync("public" + path);
const patch = readFileSync("../assets/pdf_ocr/e652765151200c80.bin");
const signal = new AbortController().signal;
const hash = (data: Uint8Array) =>
  createHash("sha256").update(data).digest("hex");
afterEach(() => vi.unstubAllGlobals());

it("every scan update matches its catalog file and keeps the original as a prefix", () => {
  for (const [id, layer] of Object.entries(manifest)) {
    const pdf = readFileSync("public/catalog/files/" + id + ".pdf");
    const update = readFileSync("../assets/pdf_ocr/" + id + ".bin");
    expect(hash(pdf)).toEqual(layer.source);
    expect(hash(Buffer.concat([pdf, update]))).toEqual(layer.sha256);
    expect(layer.pages.length).toBeGreaterThan(0);
  }
});

it("loads a matching guide and accepts an already enhanced download", async () => {
  const fetcher = vi
    .fn()
    .mockResolvedValueOnce(new Response(original))
    .mockResolvedValueOnce(new Response(patch))
    .mockResolvedValueOnce(new Response(Buffer.concat([original, patch])));
  vi.stubGlobal("fetch", fetcher);
  for (let i = 0; i < 2; i++) {
    const { input, pages } = await studyPdf(path, signal);
    expect(pages).toContain(3);
    if (!("data" in input)) throw Error("Missing bytes");
    expect(hash(input.data)).toEqual(manifest.e652765151200c80.sha256);
  }
  expect(fetcher).toHaveBeenCalledTimes(3);
});

it("preserves access to new editions and missing or corrupt layers", async () => {
  const fetcher = vi
    .fn()
    .mockResolvedValueOnce(new Response("new edition"))
    .mockResolvedValueOnce(new Response(original))
    .mockResolvedValueOnce(new Response("corrupt"))
    .mockResolvedValueOnce(new Response(original))
    .mockRejectedValueOnce(new Error("offline"));
  vi.stubGlobal("fetch", fetcher);
  for (const bytes of [
    new TextEncoder().encode("new edition"),
    original,
    original,
  ]) {
    const { input, pages } = await studyPdf(path, signal);
    expect(pages).toEqual([]);
    if (!("data" in input)) throw Error("Missing bytes");
    expect(hash(input.data)).toBe(hash(bytes));
  }
  const { input } = await studyPdf("/catalog/files/other.pdf", signal);
  expect(input).toEqual({ url: "/catalog/files/other.pdf" });
  expect(fetcher).toHaveBeenCalledTimes(5);
});

it("recognizes OCR variants of II without taking 11 from a preceding verse range", () => {
  const line =
    "11 Timothy 2:1-4; Il Peter 3:10,13. Matthew 7:7-11 John 16:23-28";
  const links = citations(line);
  expect(line.slice(links[0].start, links[0].end)).toBe("11 Timothy 2:1-4");
  expect(links.map(label)).toEqual([
    "2 Timothy 2:1–4",
    "2 Peter 3:10",
    "2 Peter 3:13",
    "Matthew 7:7–11",
    "John 16:23–28",
  ]);
});

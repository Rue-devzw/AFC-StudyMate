import manifest from "../../assets/pdf_ocr/manifest.json";

type Layer = { source: string; sha256: string; pages: number[] };
// Vite emits the same incremental updates used on mobile into the offline shell.
// This works with previously downloaded units and keeps the original PDF intact.
const files = import.meta.glob<string>("../../assets/pdf_ocr/*.bin", {
  eager: true,
  query: "?url&no-inline",
  import: "default",
});
const layers: Record<string, Layer> = manifest;

async function digest(bytes: Uint8Array<ArrayBuffer>) {
  return Array.from(
    new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
    (b) => b.toString(16).padStart(2, "0"),
  ).join("");
}

async function read(url: string, signal: AbortSignal) {
  const response = await fetch(url, { signal });
  if (!response.ok) throw Error("Unable to load document");
  return new Uint8Array(await response.arrayBuffer());
}

export async function studyPdf(path: string, signal: AbortSignal) {
  const key = /^\/catalog\/files\/([a-f0-9]{16})\.pdf$/.exec(path)?.[1];
  const layer = key && layers[key];
  if (!layer) return { input: { url: path }, pages: [] };
  const original = await read(path, signal);
  const plain = { input: { data: original }, pages: [] };
  try {
    const hash = await digest(original);
    if (hash === layer.sha256)
      return { input: plain.input, pages: layer.pages };
    if (hash !== layer.source) return plain;
    const url = files[`../../assets/pdf_ocr/${key}.bin`];
    if (!url) return plain;
    const update = await read(url, signal);
    const data = new Uint8Array(original.length + update.length);
    data.set(original);
    data.set(update, original.length);
    if ((await digest(data)) === layer.sha256)
      return { input: { data }, pages: layer.pages };
  } catch (error) {
    if (signal.aborted) throw error;
    // Never prevent access to the original if the optional layer is unavailable.
  }
  return plain;
}

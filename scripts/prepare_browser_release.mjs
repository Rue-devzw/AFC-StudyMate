import { createHash } from "node:crypto";
import { readFileSync, readdirSync, writeFileSync, cpSync } from "node:fs";
import { relative, resolve, sep } from "node:path";
const dist = resolve("dist");
// PDF.js loads image decoders by filename. Keep them available offline, even
// for the CCITT fax scans where a missing decoder would leave a white page.
const pdf = resolve("node_modules/pdfjs-dist");
const { version } = JSON.parse(readFileSync(resolve(pdf, "package.json")));
const runtime = resolve(dist, "assets", `pdfjs-${version}`);
for (const folder of ["wasm", "standard_fonts"]) {
  cpSync(resolve(pdf, folder), resolve(runtime, folder), {
    recursive: true,
    filter: (file) => !file.includes("quickjs"),
  });
}
const assets = readdirSync(resolve(dist, "assets"), {
  recursive: true,
  withFileTypes: true,
})
  .filter((entry) => entry.isFile())
  .map(
    (entry) =>
      `/assets/${relative(resolve(dist, "assets"), resolve(entry.parentPath, entry.name)).split(sep).join("/")}`,
  )
  .sort();
writeFileSync(resolve(dist, "shell-manifest.json"), JSON.stringify(assets));
// Preserve existing update and privacy URLs when the new browser app is hosted.
for (const name of [
  "privacy-policy.html",
  "app-updates.html",
  "app-version.json",
]) {
  cpSync(resolve("../public", name), resolve(dist, name));
}

// Give each shell its own version, including changes to the HTML and icon.
const worker = resolve(dist, "sw.js");
const hash = createHash("sha256");
for (const path of [
  "index.html",
  "studymate.svg",
  "shell-manifest.json",
  "sw.js",
]) {
  hash.update(readFileSync(resolve(dist, path)));
}
writeFileSync(
  worker,
  readFileSync(worker, "utf8").replace(
    /studymate-shell-v\d+/,
    "studymate-shell-" + hash.digest("hex").slice(0, 16),
  ),
);

"""Build source-bound, append-only OCR layers from recognize_study_scans.py output."""
import argparse
import itertools
import json
import math
import re
import statistics
import unicodedata
from contextlib import closing
from hashlib import sha256
from io import BytesIO
from pathlib import Path

import pypdfium2 as pdf
from pypdf import PdfWriter
from pypdf.generic import ArrayObject, DecodedStreamObject, DictionaryObject, NameObject
from reportlab.pdfbase.pdfmetrics import stringWidth

from recognize_study_scans import ROOT, documents, original
from study_scan_corrections import ARTWORK


def normalize(value):
    value = unicodedata.normalize("NFKC", value).translate(str.maketrans("‘’“”–—", "''\"\"--"))
    value = value.encode("cp1252", "ignore").decode("cp1252")
    value = re.sub(r"(?<!\w)([I|l1\[]{1,3}) +(?=(?:Kings|Samuel|Chronicles|Corinthians|Timothy|Peter|John|Thessalonians) +\d)",
                   lambda m: str(len(m[1])) + " ", value)
    value = re.sub(r"(?<!\w)\|(?!\w)", "I", value)
    value = re.sub(r"^(Lesson \d+)c?¢", r"\1c", value)
    return value.replace("Psaim ", "Psalm ").replace("PsaIm ", "Psalm ")


def key(value):
    return re.sub("[^a-z0-9]", "", value.lower())


def read_lines(info, existing):
    lines = []
    existing = key(existing)
    for _, words in itertools.groupby(info["words"], lambda w: w[:3]):
        words = list(words)
        # Keep column and paragraph order. Split widely spaced labels and columns.
        groups = [[]]
        for word in words:
            group = groups[-1]
            if group and word[3] - (group[-1][3] + group[-1][5]) > max(word[6]*2, info["width"]*.02):
                groups.append([])
            groups[-1].append(word)
        for group in groups:
            text = normalize(" ".join(w[8] for w in group))
            letters = key(text)
            confidence = statistics.mean(w[7] for w in group)
            threshold = 75 if info.get('sideways') else 65 if len(letters) < 5 else 44
            if (len(letters) < 2 or letters in existing or
                    (confidence < threshold and not re.search(r"\d:\d", text))):
                continue
            x, y = min(w[3] for w in group), min(w[4] for w in group)
            right, bottom = max(w[3]+w[5] for w in group), max(w[4]+w[6] for w in group)
            if right > x and bottom > y:
                lines.append((x, y, right, bottom, text))

    # In these guide headers, the left column is a list of labels. Pair them
    # with the passages on the right before continuing down the body columns.
    action = next((y for _, y, _, _, t in lines if "MEMORY VERSE IN ACTION" in t), None)
    song = next((y for _, y, _, _, t in lines if "MEMORY VERSE SONG" in t), None)
    if action or song:
        h = info["height"]
        split = (song or action) - .016*h
        header = sorted((l for l in lines if l[1] < split), key=lambda l: l[1])
        rows = []
        for line in header:
            if not rows or line[1] - rows[-1][0][1] > .006*h:
                rows.append([])
            rows[-1].append(line)
        header = [l for row in rows for l in sorted(row)]
        # The memory verse label sometimes lines up with the last line.
        for index, line in enumerate(header):
            if line[-1] == "MEMORY VERSE" and index and 0 < line[1] - header[index-1][1] < .019*h:
                header.insert(index-1, header.pop(index))
                break
        # Exclude musical staves that Tesseract misreads as strings of letters.
        body = [l for l in lines if l[1] >= (action - .016*h if action and song and action > song else split)]
        lines = header + body
    return lines


def artwork_lines(proof, info):
    ratio = info["height"] / 320
    for row in proof.splitlines():
        x, y, w, h, text = row.split(" ", 4)
        angle = 0
        if text.startswith("@"):
            degrees, text = text.split(" ", 1)
            angle = int(degrees[1:])
        x, y, w, h = (int(v) * ratio for v in (x, y, w, h))
        yield x, y, x+w, y+h, text, angle


def content_stream(page, info, lines):
    box = page.cropbox
    sideways = info.get("sideways")
    width, height = float(box.width), float(box.height)
    sx = (height if sideways else width) / info["width"]
    sy = (width if sideways else height) / info["height"]
    ops = ["q"]
    for left, top, right, bottom, text, *angles in lines:
        size = max(1, (bottom-top)*sy*1.14)
        if sideways:
            x, y = bottom*sy - size*.16, left*sx
            angle = math.pi/2
        else:
            x, y = left*sx, height - bottom*sy + size*.16
            angle = math.radians(angles[0]) if angles else 0
        x += float(box.left)
        y += float(box.bottom)
        scale = (right-left)*sx/stringWidth(text, "Helvetica", size)
        encoded = text.encode("cp1252").hex()
        c, s = math.cos(angle), math.sin(angle)
        matrix = f"{scale*c:.4f} {scale*s:.4f} {-s:.4f} {c:.4f} {x:.2f} {y:.2f}"
        ops.append(f"BT /AFMOCR {size:.2f} Tf 3 Tr {matrix} Tm <{encoded}> Tj ET")
    stream = DecodedStreamObject()
    stream.set_data(("\n".join(ops)+"\nQ\n").encode())
    return stream.flate_encode()


def add_layer(writer, page, stream, font):
    # Do not mutate shared or inherited resources.
    resources = DictionaryObject(page["/Resources"]) if "/Resources" in page else DictionaryObject()
    fonts = DictionaryObject(resources["/Font"]) if "/Font" in resources else DictionaryObject()
    if "/AFMOCR" in fonts:
        raise ValueError("Unexpected OCR font on source page")
    fonts[NameObject("/AFMOCR")] = font
    resources[NameObject("/Font")] = fonts
    page[NameObject("/Resources")] = resources
    contents = ArrayObject()
    if "/Contents" in page:
        old = page.raw_get("/Contents")
        value = old.get_object()
        contents.extend(value if isinstance(value, ArrayObject) else [old])
    contents.append(writer._add_object(stream))
    page[NameObject("/Contents")] = contents


def pixels(page):
    with closing(page.render(scale=.5)) as bitmap:
        return bitmap.to_pil().tobytes()


def enhance(data, cache, verify):
    edition = sha256(data).hexdigest()[:16]
    writer = PdfWriter(BytesIO(data), incremental=True)
    font = writer._add_object(DictionaryObject({
        NameObject("/Type"): NameObject("/Font"),
        NameObject("/Subtype"): NameObject("/Type1"),
        NameObject("/BaseFont"): NameObject("/Helvetica"),
        NameObject("/Encoding"): NameObject("/WinAnsiEncoding"),
    }))
    pages = []
    with pdf.PdfDocument(data) as source:
        for path in sorted(cache.glob("*.json"), key=lambda p: int(p.stem)):
            number = int(path.stem)
            info = json.loads(path.read_text())
            with closing(source[number-1]) as original_page, closing(original_page.get_textpage()) as text:
                lines = read_lines(info, text.get_text_bounded())
            if (edition, number) in ARTWORK:
                lines = list(artwork_lines(ARTWORK[edition, number], info))
            # Proofread against these two scans. The other occurrences of
            # these numbers in the library must be left alone.
            if (edition, number) == ("f7f2f54439a5f712", 6):
                lines = [(*line[:4], "5:11") if line[-1] == "51" and line[1] < info["height"] * .23 else line for line in lines]
            if (edition, number) == ("ee139799a20c3d55", 6):
                lines = [(*line[:4], line[-1].replace("Psalm 118:105", "Psalm 119:105")) for line in lines]
            if not lines:
                continue
            page = writer.pages[number-1]
            if page.rotation:
                raise ValueError(f"Unsupported rotated page {path}")
            add_layer(writer, page, content_stream(page, info, lines), font)
            pages.append(number)
        if not pages:
            return data, []
        output = BytesIO()
        writer.write(output)
        enhanced = output.getvalue()
        if not enhanced.startswith(data):
            raise ValueError("PDF writer changed the original bytes")
        if verify:
            with pdf.PdfDocument(enhanced) as result:
                for n in pages:
                    with closing(source[n-1]) as before, closing(result[n-1]) as after, closing(after.get_textpage()) as text:
                        if pixels(before) != pixels(after) or not text.get_text_bounded().strip():
                            raise ValueError(f"Rendering or extraction failed {cache} page {n}")
    return enhanced, pages


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cache", type=Path)
    parser.add_argument("--out", type=Path, default=ROOT/"assets/pdf_ocr")
    parser.add_argument("--match", default="")
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()
    if args.match and args.out.resolve() == ROOT/"assets/pdf_ocr":
        parser.error("Use a separate --out directory to preview a subset")
    if not any(args.cache.glob("*/*.json")):
        parser.error("No recognized pages found")
    args.out.mkdir(exist_ok=True, parents=True)
    manifest = {}
    for bundle in documents():
        path = bundle["logicalAssetPath"]
        cache = args.cache / bundle["sha256"]
        if args.match not in path or not any(cache.glob("*.json")):
            continue
        data = original(bundle)
        name = sha256(path.encode()).hexdigest()[:16]
        enhanced, pages = enhance(data, cache, args.verify)
        if not pages:
            continue
        patch = enhanced[len(data):]
        (args.out/f"{name}.bin").write_bytes(patch)
        manifest[name] = dict(source=bundle["sha256"], sha256=sha256(enhanced).hexdigest(), pages=pages)
        print(name, len(pages), len(patch), path.split("/")[-1], flush=True)
    (args.out/"manifest.json").write_text(json.dumps(manifest, sort_keys=True, indent=2)+"\n")
    print(len(manifest), "PDFs,", sum(len(v["pages"]) for v in manifest.values()), "pages")


if __name__ == "__main__":
    main()

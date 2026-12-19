"""Extract word boxes for scanned study pages using the local English Tesseract model.

Use a scratch directory outside assets. The cache is per original PDF digest
and physical page. PDFium is not thread safe, so workers are separate processes.
"""
import argparse
from contextlib import closing
import gzip
import hashlib
import json
import os
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

os.environ.setdefault("OMP_THREAD_LIMIT", "1")
import pypdfium2 as pdf
import tesserocr as tess

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "assets/data_packs/manifest.json"
_engine = None


def documents():
    for bundle in json.loads(MANIFEST.read_text())["bundles"]:
        if bundle["logicalAssetPath"].endswith(".pdf"):
            yield bundle


def original(bundle):
    data = gzip.decompress((ROOT / bundle["compressedAssetPath"]).read_bytes())
    if hashlib.sha256(data).hexdigest() != bundle["sha256"]:
        raise ValueError("Source checksum mismatch for " + bundle["logicalAssetPath"])
    return data


def candidate(page):
    width, height = page.get_size()
    images = [image.get_bounds() for image in page.get_objects(filter=[pdf.raw.FPDF_PAGEOBJ_IMAGE])]
    area = sum(abs((a-c)*(b-d)) for a,b,c,d in images) / (width*height)
    with closing(page.get_textpage()) as text:
        length = len(text.get_text_bounded().strip())
    # Some scans already have a few digital labels, e.g. only "Lesson 10a".
    return length == 0 or (area > .10 and length < 100) or (area > .75 and length < 240)


def scan(page, dpi, mode):
    global _engine
    if _engine is None:
        _engine = tess.PyTessBaseAPI(lang="eng", oem=tess.OEM.LSTM_ONLY)
    _engine.SetPageSegMode(mode)
    # Some printed maps are sideways even though the page rotation is zero.
    with closing(page.get_textpage()) as text:
        sideways = text.count_chars() and abs(pdf.raw.FPDFText_GetCharAngle(text, 0) - 4.7124) < .01
    bitmap = page.render(scale=dpi / 72, rotation=90 if sideways else 0)
    im = bitmap.to_pil().convert("L")
    bitmap.close()
    _engine.SetImage(im)
    _engine.SetSourceResolution(dpi)
    _engine.Recognize()
    words = []
    for row in _engine.GetTSVText(0).splitlines():
        cols = row.split("\t", 11)
        if len(cols) < 12 or cols[0] != "5" or not cols[11].strip():
            continue
        words.append([*map(int,cols[2:5]),*map(int,cols[6:10]),
                      round(float(cols[10])),cols[11].strip()])
    _engine.Clear()
    return dict(width=im.width, height=im.height, words=words, sideways=bool(sideways))


def process(job):
    bundle, dest, dpi, mode, subset = job
    dest = dest / bundle["sha256"]
    dest.mkdir(parents=True, exist_ok=True)
    processed = []
    with pdf.PdfDocument(original(bundle)) as doc:
        for index in range(len(doc)):
            number = index+1
            target = dest / f"{number}.json"
            if target.exists() or (subset and number not in subset):
                continue
            with closing(doc[index]) as page:
                if not candidate(page) and not subset:
                    continue
                info = scan(page,dpi,mode)
            target.with_suffix(".tmp").write_text(json.dumps(info, ensure_ascii=False, separators=(",",":")))
            target.with_suffix(".tmp").replace(target)
            processed.append(number)
    if processed:
        print(bundle["logicalAssetPath"].split("/")[-1], len(processed), flush=True)
    return len(processed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dest", type=Path)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--dpi", type=int, default=200)
    parser.add_argument("--mode", type=int, default=tess.PSM.AUTO)
    parser.add_argument("--match", default="")
    parser.add_argument("--pages", type=int, nargs="+")
    args = parser.parse_args()
    files = [b for b in documents() if args.match in b["logicalAssetPath"]]
    files.sort(key=lambda b: ("Teacher" not in b["logicalAssetPath"], "Primary Pals" not in b["logicalAssetPath"]))
    jobs = [(b,args.dest,args.dpi,args.mode,args.pages) for b in files]
    with ProcessPoolExecutor(max_workers=args.workers) as executor:
        print("New pages processed:",sum(executor.map(process, jobs)))


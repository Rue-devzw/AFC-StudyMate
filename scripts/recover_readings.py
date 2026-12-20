"""Rebuild the shared corrections from the bundled student editions (pypdfium2).
The original data and legacy progress IDs stay intact. Only needed to regenerate.
"""
import gzip
import json
import re
from pathlib import Path

import pypdfium2 as pdf

root = Path(__file__).resolve().parents[1]
data = root / 'assets/data'
bundles = json.loads((root / 'assets/data_packs/manifest.json').read_text())['bundles']
changes = {}


def pages(folder):
    for bundle in bundles:
        if bundle['logicalAssetPath'].startswith('collections/' + folder + '/'):
            with pdf.PdfDocument(gzip.decompress((root / bundle['compressedAssetPath']).read_bytes())) as doc:
                for page in doc:
                    yield page.get_textpage().get_text_bounded().replace('\r', '')


def clean(text):
    return ' '.join(text.replace('\x02', '').replace('¿', 'fi').replace('൵', 'ff').replace('À', 'fl').split())


def match_pages(series, folder, marker):
    lessons = [x for x in json.loads((data / (series + '_lessons.json')).read_text()) if 'background' in x]
    originals = [page for page in pages(folder) if marker in page]
    assert len(originals) == len(lessons)
    return zip(lessons, originals)


for lesson, page in match_pages('daybreak', 'Daybreak', 'DEVOTIONAL'):
    # In most volumes the header comes LAST in the extracted text stream.
    lines = page.splitlines()
    candidates = [line.strip() for line in [lines[1] if 'FOCUS' not in lines[1] else lines[-1]] if re.fullmatch(
        r'[1-3]? ?[A-Za-z ]+ \d+:\d+(?:- *| through )\d+(?::\d+)?', line.strip())]
    if not candidates and 'Matthew 15:29-39' in lines:
        candidates = ['Matthew 15:29-39']
    assert len(candidates) == 1, candidates
    ref = candidates[0].replace('- ', '-')
    old = lesson['bibleReference'][0]['verse']
    assert 'FOCUS' in old or old.replace('- ', '-') == ref
    patch = {'title': ref, 'bibleReference': [{'verse': ref}]}
    # In 942 page extractions the actual reading landed in a sentence instead
    # of the header. Relocate that one occurrence, preserving normal citations.
    if 'FOCUS' in old:
        pattern = r'(?<!\w)' + re.escape(ref).replace(r'\ ', r'\s+').replace('-', r'-\s*') + r'(?=\s|$)'
        hits = []
        for field in ('background', 'devotion', 'amplifiedOutline', 'conclusion', 'aCloserLook'):
            value = lesson.get(field, '')
            for part in value if isinstance(value, list) else [value]:
                for hit in re.findall(pattern, part):
                    if lesson['id'] != 'daybreak_849' or field == 'amplifiedOutline':
                        hits.append({'field': field, 'text': hit})
        assert len(hits) == 1, lesson['id']
        patch['pageHeader'] = hits[0]
    if not lesson.get('devotion'):
        patch['devotion'] = clean(page.split('FOCUS', 1)[1].split('BACKGROUND')[0])
    changes[lesson['id']] = patch

for lesson, page in match_pages('discovery', 'Discovery/Discovery Students', 'SOURCE FOR QUESTIONS'):
    reading, key = re.search(r'SOURCE FOR QUESTIONS\s*(.*?)\nKEY VERSE[^\n]*\n(.*?)\nBACKGROUND', page, re.S).groups()
    assert reading.strip().startswith(lesson['bibleReference'][0]['verse'].strip())
    patch = {'keyVerse': clean(key), 'bibleReference': [{'verse': clean(line)} for line in reading.strip().splitlines()]}
    changes[lesson['id']] = patch

# Match both editions by their complete reading instead of falling back to a
# neighbouring lesson when the PDF has no section heading on the first page.
locations = ['// Generated from the student and teacher editions by scripts/recover_readings.py.',
             "import 'package:meta/meta.dart';", "", "@immutable", "class DiscoveryPdfLocation {",
             "  const DiscoveryPdfLocation({required this.path, required this.page});", "",
             "  final String path;", "  final int page;", "}", ""]
by_reading = {''.join(''.join(b['verse'] for b in patch['bibleReference']).split()): key
              for key, patch in changes.items() if key.startswith('discovery_')}
assert len(by_reading) == 143
for folder, edition in [("Discovery Teacher's Guide", 'discoveryTeacherGuideLocations'),
                        ('Discovery Students', 'discoveryStudentPdfLocations')]:
    locations.append('const Map<String, DiscoveryPdfLocation> ' + edition + ' = {')
    seen = set()
    for bundle in bundles:
        path = bundle['logicalAssetPath']
        if not path.startswith('collections/Discovery/' + folder + '/') or not path.endswith('.pdf'):
            continue
        with pdf.PdfDocument(gzip.decompress((root / bundle['compressedAssetPath']).read_bytes())) as doc:
            for num, page in enumerate(doc, 1):
                body = page.get_textpage().get_text_bounded().replace('\r', '')
                if 'SOURCE FOR QUESTIONS' not in body:
                    continue
                header, rest = body.split('SOURCE FOR QUESTIONS', 1)
                key = by_reading[''.join(rest.split('KEY VERSE')[0].split())]
                assert key not in seen
                seen.add(key)
                if 'Teacher' in folder:
                    title = clean(' '.join(header.splitlines()[1:])).split(' This lesson is')[0]
                    changes[key]['title'] = title.replace('1 st Era', '1st Era')
                locations.extend([f"  '{key}': DiscoveryPdfLocation(", '    path:', f"        {path!r},", f"    page: {num},", '  ),'])
    assert len(seen) == 143
    locations.extend(['};', ''])
(root / 'lib/data/repositories/discovery_pdf_mappings.dart').write_text('\n'.join(locations))

# The online edition uses "of" where the older printed guide says "for".
changes['discovery_31']['title'] = 'Judgment of Judah'

# Page slices omit running heads, captions, and page numbers for missing stories.
stories = {
    60: ('Sticking With It', 2, -3, 3, -2), 62: ('A Change of Mind', 0, -11, 1, -4),
    63: ('The Greatest of These', 0, -6, 4, -1), 73: ('An Example of Faith', 3, -3, 3, -2),
    75: ('Sticking With It!', 0, -7, 1, -3), 76: ('A Message in the Night', 0, -6, 5, -1),
    99: ('Reaching Out to Others', 3, -3, 3, -2), 101: ('Used of God', 0, -4, 1, 53),
    102: ('Ready for Battle', 0, -7, 4, -1), 123: ('Skidding Into Eternity', 0, -9, 0, -4),
    142: ('Imagination Manual', 8, -1, 0, -5),
}
source = list(pages('Answer/Students_Materials'))
for n in range(1, 209):
    i = (n - 1) // 13 * 44 + 3 + (n - 1) % 13 * 3
    first, second = source[i:i+2]
    patch = {}
    if n in stories or n in (14, 59, 105, 106, 128, 130, 137, 138, 139, 141, 147, 208):
        reading = re.search(r'(?i)lesson\s*' + str(n) + r'\s*→([^\n]*(?:\n[^\n]*\d+:\d+[^\n]*)*)', first)
        ref = clean(reading[1]) if n != 142 else clean(' '.join(first.splitlines()[2:5]))
        if n == 14:
            ref = ref.replace('; Thessalonians 4', '; 1 Thessalonians 4')
        patch['bible_text'] = ref
        if n in (105, 106, 130, 141, 147):
            changes['lesson_' + str(n)] = {'bibleReference': [{'verse': ref}]}
    if n in stories:
        title, start, end, resume, stop = stories[n]
        part = first.splitlines()[start:end]
        if len(part[0]) == 1:
            part = [part[0] + part[1], *part[2:]]
        story = ('“' if n in (60, 62, 99) else '') + clean(' '.join(part + second.splitlines()[resume:stop]))
        patch.update(title=title, story=[story], lesson_id='answer_' + str(n), track='answer', activities=[])
    if n not in (1, 2, 59, 61, 72, 74, 98, 100, 141):
        keys = re.findall(r'[–—]\s*((?:[123]\s*)?[A-Za-z ]+\s*\d+:\d+(?:[-–,]\d+)*)', second.replace('KEY VERSE', ''))
        if keys:
            patch['key_verse'] = '; '.join(map(clean, keys))
    if patch:
        changes['answer_' + str(n)] = patch

# A page number was fused to the end of some workbook references.
answer = json.loads((data / 'the_answer_lessons.json').read_text())
for n, old, new in [
    (14, 'Thessalonians 4:16-17', '1 Thessalonians 4:16-17'),
    (59, '19 10:36', '19 Hebrews 10:36'),
    (115, '9:27 And', 'Hebrews 9:27 And'),
    (115, '20:15 4:30', 'Revelation 20:15 4:30'),
    (116, '2 Corinthians 1:39', '2 Corinthians 1:14'),
    (121, 'Psalm 133:15', 'Psalm 133:1'),
    (141, 'Proverbs 15:39', 'Proverbs 15:3'),
    (152, '6:37', 'John 6:37'),
    (159, '33:3', 'Jeremiah 33:3'),
    (174, ':Verse 35: , , , : Verse 36: 6 10 12 3 2 11 5 1 4 8 9 . 7 ,', 'Mark 13:35, 36'),
    (197, '— Peter 3:18', '— 2 Peter 3:18'),
    (207, '25:39', 'Proverbs 25:28'),
]:
    key = f'answer_{n}'
    patch = changes.setdefault(key, {})
    story = patch.get('story', next(r['story'] for r in answer if r['lesson_id'] == key))
    patch['story'] = [s.replace(old, new) for s in story]
    assert patch['story'] != story, key
changes.setdefault('answer_65', {})['title'] = 'Quarter Review'
changes['answer_197']['key_verse'] = '2 Peter 3:18'
changes['answer_66']['bible_text'] = 'Luke 1:5-25, 57-66'
# Missing vowels in the activity are intentional. Keep the clue and add the full reference.
activities = next(r['activities'] for r in answer if r['lesson_id'] == 'answer_80')
activities[0]['instructions'] = activities[0]['instructions'].replace('Pr_v_rbs  16:24', 'Pr_v_rbs (Proverbs 16:24)')
changes['answer_80']['activities'] = activities
parent = next(r['parent_guide'] for r in json.loads((data / 'primary_pals_lessons.json').read_text())['primary_pals_lessons'] if r['lesson_id'] == '14b')
parent['bible_text']['reference'] = 'Joshua 10:12-14; Luke 18:35-43'
changes['14b'] = {'parent_guide': parent}
# Expand ambiguous shorthand where the printed lesson covers multiple readings.
# Keep the originals intact. Checked replacements fail if the source changes.
def expand(series, number, field, substitutions):
    key = ('lesson' if series == 'search' else series) + '_' + str(number)
    item = next(row for row in json.loads((data / (series + '_lessons.json')).read_text()) if row['id'] == key)
    value = json.dumps(item[field], ensure_ascii=False)
    for old, new in substitutions:
        assert value.count(old) == 1, (key, old)
        value = value.replace(old, new)
    changes.setdefault(key, {})[field] = json.loads(value)

for n, edits in {
    84: [('verse 35 of our text in Luke', 'Luke 11:35')],
    107: [('Read verse 14', 'Read Matthew 24:14'), ('verses 32 and 33 of our text', 'Matthew 24:32 and 33')],
    124: [('Explain verse 13', 'Explain John 15:13')],
    162: [('verses 25-34', 'Mark 5:25-34')],
    163: [('in verse 30?', 'in Daniel 2:30?')],
}.items():
    expand('search', n, 'lessonSections', edits)
expand('discovery', 12, 'background', [('chap- ter 48', 'chapter 48')])
expand('discovery', 36, 'questions', [('(verses 21-22)', '(Daniel 3:21-22)')])
expand('daybreak', 230, 'background', [('but verse 24 indicates', 'but Ezekiel 28:24 indicates')])
expand('daybreak', 761, 'background', [('(verses  18-20)', '(Romans 1:18-20)')])
# Psalm 127 ends at verse 5. Do not extend the range into Psalm 128.
expand('daybreak', 1065, 'background', [('Verses 3-6 establish', 'Psalm 127:3-5 shows')])
# The outline prints a reversed, truncated endpoint. Keep the valid start only.
outline = next(r['amplifiedOutline'] for r in json.loads((data / 'daybreak_lessons.json').read_text()) if r['id'] == 'daybreak_663')
changes['daybreak_663']['amplifiedOutline'] = outline.replace('7:22-2)', '7:22)')
# Several outlines contain spaces between digits. Restrict these repairs to
# bracketed Scripture in the identified outlines so clock puzzles stay intact.
for number in (273, 501, 502, 585, 628, 650):
    key = f'daybreak_{number}'
    outline = next(r['amplifiedOutline'] for r in json.loads((data / 'daybreak_lessons.json').read_text()) if r['id'] == key)
    fixed = re.sub(r'\([\d \t]+:[\d \t–-]+\)',
                   lambda m: re.sub(r'[ \t]', '', m[0]) if re.search(r'\d\s+\d', m[0]) else m[0], outline)
    assert fixed != outline
    changes[key]['amplifiedOutline'] = fixed

# Unit 8 p.21 spells the book in code. The workbook text extraction repeated
# the code twice and included the next story in this activity.
story = next(r['story'][0] for r in answer if r['lesson_id'] == 'answer_97')
assert story.count('1 5:23') == 2
changes['answer_97'].update(
    story=[story.split('VISIT OUR WEB SITE AT')[0].strip().removeprefix('KEY VERSE ')],
    activities=[{'type': 'Activity', 'title': 'It’s in God’s Plan',
                 'instructions': 'Use the code on page 21 of the student PDF to decode the verse about sanctification. Check your answer in 1 Thessalonians 5:23.'}])
# The two workbooks identify six reviews by quarter instead of listing one
# reading. Add an optional index of the twelve preceding lessons in that series.
search = json.loads((data / 'search_lessons.json').read_text())
for prefix, originals, name in [('answer_', answer, 'lesson_id'), ('lesson_', search, 'id')]:
    keyed = {r[name]: r for r in originals}
    for number in (13, 26, 39, 52, 104, 182):
        entries = []
        for prior in range(number-12, number):
            key = prefix + str(prior)
            row = {**keyed.get(key, {}), **changes.get(key, {})}
            refs = row.get('bible_text')
            if not refs:
                refs = '; '.join(
                    f"{r['book']} {r['chapter']}:{r['verses']}" if 'book' in r else r['verse']
                    for r in row['bibleReference'])
            assert refs
            entries.append({'lesson':prior, 'reading':refs})
        changes.setdefault(prefix + str(number), {})['quarterReadings'] = entries
(data / 'reading_repairs.json').write_text(json.dumps(changes, ensure_ascii=False, indent=2) + '\n')


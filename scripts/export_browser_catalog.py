"""Build browser units and Bible packs from the existing local curriculum.
Generated packs are ignored by Git; run before a browser build.
No dates are guessed: the SEAR calendar must be explicitly published.
"""
import gzip, hashlib, json, re, sqlite3
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'browser/public/catalog'
OUT.mkdir(parents=True,exist_ok=True)
def write(path,data):
 raw=json.dumps(data,ensure_ascii=False,separators=(',',':')).encode(); (OUT/path).write_bytes(raw)
 return hashlib.sha256(raw).hexdigest(),len(raw)
def text(v):
 if isinstance(v,str): return v
 if isinstance(v,list): return '\n\n'.join(text(x) for x in v)
 if isinstance(v,dict): return '\n'.join(text(x) for x in v.values())
 return ''
def ref(v):
 if isinstance(v,str):return v
 if isinstance(v,list):return '; '.join(ref(x) for x in v)
 if isinstance(v,dict):return v.get('verses',v.get('verse','')) if not v.get('book') else f"{v['book']} {v.get('chapter','')}:{v.get('verses',v.get('verse',''))}".rstrip(':')
 return ''
manifest=json.loads((ROOT/'assets/data_packs/manifest.json').read_text())['bundles']
media={}
for b in manifest:
 if not b['logicalAssetPath'].endswith('.pdf'):continue
 path='files/'+hashlib.sha256(b['logicalAssetPath'].encode()).hexdigest()[:16]+'.pdf'
 (OUT/'files').mkdir(exist_ok=True)
 payload=gzip.decompress((ROOT/b['compressedAssetPath']).read_bytes());(OUT/path).write_bytes(payload)
 media[b['logicalAssetPath']]={'path':'/catalog/'+path,'sha256':hashlib.sha256(payload).hexdigest(),'bytes':len(payload),'type':'pdf'}
mapping=(ROOT/'lib/data/repositories/discovery_pdf_mappings.dart').read_text()
repository=(ROOT/'lib/data/repositories/lesson_pdf_repository.dart').read_text()
starts=re.search(r'answerGuideStarts\s*=\s*<int>\[([\d,\s]+)\]',repository)[1]
guide_starts=[int(n) for n in starts.split(',') if n.strip()]
assert len(guide_starts)==16
guide_map={}
for id,path,page in re.findall(r"""'(discovery_\d+)': DiscoveryPdfLocation\(\s*path:\s*["'](collections/Discovery/[^\n]+\.pdf)["'],\s*page: (\d+)""",mapping.split('discoveryStudentPdfLocations')[0]):
 guide_map[id]=(path,int(page))
assert len(guide_map)==143, "Incomplete Discovery teacher guide map"
student_map={}
for id,path,page in re.findall(r"""'(discovery_\d+)': DiscoveryPdfLocation\(\s*path:\s*["'](collections/Discovery/[^\n]+\.pdf)["'],\s*page: (\d+)""",mapping.split('discoveryStudentPdfLocations')[1]):
 student_map[id]=(path,int(page))
assert len(student_map)==143
book_groups=[('GEN-EXO-JOB',['Genesis','Exodus','Job']),('LEV-NUM-DEUT-JOSH',['Leviticus','Numbers','Deuteronomy','Joshua']),('MATT-HEB-EPH-PHIL-COL-THESS',['Matthew','Hebrews','Ephesians','Philippians','Colossians','1 Thessalonians','2 Thessalonians']),('JUDG-RUTH-SAM-1-KINGS',['Judges','Ruth','1 Samuel','2 Samuel','1 Kings']),('JOEL-JON-AMOS-HOS-MIC-ISA',['Joel','Jonah','Amos','Hosea','Micah','Isaiah']),('MARK-COR-TIM-TIT-PHILEM-PET',['Mark','1 Corinthians','2 Corinthians','1 Timothy','2 Timothy','Titus','Philemon','1 Peter','2 Peter']),('2-KINGS-NAH-ZEPH-JER-LAM',['2 Kings','Nahum','Zephaniah','Jeremiah','Lamentations']),('PROV-ECCL-SONG-PSALMS',['Proverbs','Ecclesiastes','Song of Solomon','Psalms','Psalm']),('LUKE-ACTS-JAMES-GAL-ROM',['Luke','Acts','James','Galatians','Romans']),('EZEK-DAN-HAB-OBAD-ESTH',['Ezekiel','Daniel','Habakkuk','Obadiah','Esther']),('CHR-EZRA-NEH-HAG-ZECH-MAL',['1 Chronicles','2 Chronicles','Ezra','Nehemiah','Haggai','Zechariah','Malachi'])]
units=[];catalog=[];issues=[]
# Match the mobile adapter IDs exactly, including legacy unprefixed Search/Primary Pals IDs.
files={'beginners':'beginners_lessons.json','primaryPals':'primary_pals_lessons.json','answer':'the_answer_lessons.json','search':'search_lessons.json','discovery':'discovery_lessons.json','daybreak':'daybreak_lessons.json'}
repairs=json.loads((ROOT/'assets/data/reading_repairs.json').read_text())
discovery_titles=dict(re.findall(r"'(discovery_\d+)': '([^']+)'",(ROOT/'lib/data/drift/app_database.dart').read_text()))
for series,file in files.items():
 raw=json.loads((ROOT/'assets/data'/file).read_text()); rows=raw if isinstance(raw,list) else raw['primary_pals_lessons']; groups={}
 if series=='answer':
  originals={r['lesson_id']:r for r in rows}
  rows=[originals.get(f'answer_{n}',{'lesson_id':f'answer_{n}'}) for n in range(1,209)]
 for order,r in enumerate(rows):
  id=str(r.get('id',r.get('lesson_id',f'{series}_{order}')))
  r={**r,**repairs.get(id,{})}
  if header:=r.pop('pageHeader',None):
   field=header['field']; pattern=r'\s*'+re.escape(header['text'])+r'\s*'
   def relocate(s):return re.sub(pattern,' ',s,count=1).strip()
   r[field]=[relocate(s) for s in r[field]] if isinstance(r[field],list) else relocate(r[field])
  if id=='theme_thoughts':
   issues.append({'series':series,'id':id,'reason':'Unit introduction, not a lesson; retained in original assets'});continue
  title=r.get('title',r.get('lessonTitle',''))
  if title=='QUESTIONS':title=discovery_titles.get(id,title)
  sections=[]
  if r.get('keyVerse'):sections.append({'title':'Key verse','text':text(r['keyVerse'])})
  if r.get('key_verse'):sections.append({'title':'Key verse','text':text(r['key_verse'])})
  for s in r.get('lessonSections',[]):
   if s.get('sectionType')!='question':sections.append({'title':s.get('sectionTitle','Study'),'text':text(s.get('sectionContent',''))})
  for k,title_k in [('story','Lesson'),('devotion','Devotion'),('background','Background'),('amplifiedOutline','Outline'),('conclusion','Conclusion'),('supplementalScripture','Supplemental Scripture'),('resourceMaterial','Further reading')]:
   if r.get(k):sections.append({'title':title_k,'text':text(r[k])})
  if r.get('quarterReadings'):
   sections.append({'title':'Readings from this quarter','text':'\n\n'.join(
    f"Lesson {item['lesson']} · {item['reading']}" for item in r['quarterReadings'])})
  parent=r.get('parent_guide',{})
  if parent:
   sections.insert(0,{'title':'Memory verse','text':parent['memory_verse']['text']})
   sections.append({'title':"Parents’ corner",'text':parent['parents_corner']['text']})
   sections.append({'title':'Family devotions','text':'\n\n'.join(v['day'].title()+' · '+v['reference'] for v in parent['family_devotions']['verses'])})
  for activity in r.get('activities',[]):
   body=text({k:v for k,v in activity.items() if k not in ('title','type','image_description','solution')})
   if body.strip():sections.append({'title':activity.get('title') or 'Activity','text':body})
  questions=[text(q) for q in r.get('questions',r.get('aCloserLook',[]))]
  questions += [text(s.get('sectionContent','')) for s in r.get('lessonSections',[]) if s.get('sectionType')=='question']
  references=ref(r.get('bibleReference',r.get('bible_text',parent.get('bible_text',{}).get('reference',''))))
  if not sections and not questions:
   issues.append({'series':series,'id':id,'reason':'No study body; excluded from browser library'});continue
  if not title or title.upper() in ('UNIT','QUESTIONS'):title=references or f'{series.title()} study {order+1}'
  if references=='Review Quarter Texts':references=''
  # Keep full units; Sunday School has 13 lessons (Primary Pals four per unit).
  number=re.search(r'\d+',id); n=int(number.group()) if number else order+1
  unit_number=n if series=='primaryPals' else (n-1)//13+1 if series in ('answer','search','beginners') else order//90+1 if series=='daybreak' else order//14+1
  unit_id=f'{series}-{unit_number:02}'
  group_name=None
  if series in ('daybreak','discovery'):
   group_name=next((key for key,books in book_groups if any(re.search(r'(?<![A-Za-z0-9])'+re.escape(book)+r'\s+\d',references,re.I) for book in books)),None)
   if series=='discovery' and id in guide_map:group_name=Path(guide_map[id][0]).stem.replace('-DISCOVERY-TG','')
   if group_name:unit_id=series+'-'+group_name.lower()
  guide_path=None;page=None;student_path=None;student_page=None
  if series=='primaryPals':
   guide_path=f"collections/Primary Pals/Teacher's Guides/Primary Pals Teacher's Guide Unit {n}.pdf"
   position=ord(id[-1].lower())-ord('a') if id[-1].isalpha() else 0
   student_path=f"collections/Primary Pals/Primary Pals Students/PP Unit {n}.pdf"
   student_page=1+4*position
   page=3+position*(4 if n<=12 else 3)
  elif series in ('answer','search') and unit_number<=16:
   if series=='answer':
    student_path=f'collections/Answer/Students_Materials/unit_{unit_number:02}-compressed.pdf'
    student_page=4+((n-1)%13)*3
   guide_path=f"collections/Answer/answer_teachers/Answer Teacher's Guide Unit {unit_number}.pdf";page=guide_starts[unit_number-1]+((n-1)%13)*4
  elif series=='discovery' and id in guide_map:
   guide_path,page=guide_map[id]
   student_path,student_page=student_map[id]

  l={'id':id,'series':series,'unitId':unit_id,'title':title,'references':[references] if references else [],'sections':sections,'questions':questions,'sourceUrl':'https://www.apostolicfaith.org/library/curriculum','order':order}
  if student_path in media:l['studentPdf']={'path':media[student_path]['path'],'page':student_page}
  if guide_path in media:l['guide']={'path':media[guide_path]['path'],'page':page}
  groups.setdefault(unit_id,[]).append(l)
 # Match mobile's last-write-wins legacy IDs while retaining duplicate issues for review.
 for key,rows in groups.items():
  distinct={}
  for l in rows:
   if l['id'] in distinct:issues.append({'series':series,'id':l['id'],'reason':'Duplicate source ID; latest entry matches mobile adapter'})
   distinct[l['id']]=l
  groups[key]=list(distinct.values())
 for id,lessons in groups.items():
  unit_media=[]
  for l in lessons:
   for doc,kind in [('guide','guide'),('studentPdf','pdf')]:
    if not l.get(doc):continue
    f=next((f for f in media.values() if f['path']==l[doc]['path']),None)
    if f and not any(x['path']==f['path'] for x in unit_media):unit_media.append({**f,'type':kind})
  path=f'{id}.json';sha,size=write(path,lessons)
  label=id[len(series)+1:].upper()
  if series in ('daybreak','discovery'):
   label=', '.join(next(books for code,books in book_groups if code==label)).replace('Psalms, Psalm','Psalms')
  elif label.isdigit():label='Unit '+str(int(label))
  u={'id':id,'series':series,'title':f"{ {'primaryPals':'Primary Pals','answer':'Answer','search':'Search','beginners':'Beginners','daybreak':'Daybreak','discovery':'Discovery'}[series]} · {label}",'path':f'/catalog/{path}','sha256':sha,'bytes':size+sum(f['bytes'] for f in unit_media),'lessons':[{'id':l['id'],'title':l['title'],'order':l['order'],'reading':'; '.join(l['references']),**{k:l[k] for k in ('guide','studentPdf') if k in l}} for l in lessons],'files':unit_media}
  units.append(u);catalog.extend(lessons)
bibles=[]
for translation in ('kjv','shona'):
 db=sqlite3.connect(ROOT/'assets/db'/('kjv.db' if translation=='kjv' else 'shona_bible.db'))
 rows=[dict(zip(('book','chapter','verse','text'),r)) for r in db.execute('select book_name_text,chapter,verse,text from bible_verses order by book,chapter,verse')];db.close()
 sha,size=write(f'{translation}.json',rows);bibles.append({'id':translation,'title':'KJV' if translation=='kjv' else 'Shona','path':f'/catalog/{translation}.json','sha256':sha,'bytes':size})
write('index.json',{'version':2,'units':units,'bibles':bibles})
write('review-issues.json',issues)
# Explicitly empty until regional staff publish a calendar. Never label inferred dates as official.
write('schedule.json',[])
print(f'Exported {len(catalog)} lessons in {len(units)} packs, {len(issues)} extraction issues. SEAR schedule requires publication.')

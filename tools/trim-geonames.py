# Trims GeoNames' cities15000.txt (https://download.geonames.org/export/dump/cities15000.zip, CC BY 4.0) into
# Lyt/Resources/places-geonames.tsv and lists the city names that are also everyday words in places-common.txt.
# Usage: python3 -I tools/trim-geonames.py cities15000.txt Lyt/Resources/places-geonames.tsv Lyt/Resources/places-common.txt
import sys, unicodedata
src, out_tsv, out_common = sys.argv[1:4]
words = set()
for w in open('/usr/share/dict/words', encoding='utf-8'):
    w = w.strip()
    if w and w == w.lower(): words.add(w)          # everyday words only (proper nouns are capitalised there)
def script_ok(s):
    for ch in s:
        if not ch.isalpha(): continue
        n = unicodedata.name(ch, '')
        if not (n.startswith('LATIN') or 'DEVANAGARI' in n or 'GURMUKHI' in n): return False
    return True
def fold(s):
    return ''.join(c for c in unicodedata.normalize('NFKD', s.lower()) if not unicodedata.combining(c))
rows, common, kept_alts, dropped = [], set(), 0, 0
for line in open(src, encoding='utf-8'):
    f = line.rstrip('\n').split('\t')
    if len(f) < 15: continue
    alts = []
    for a in f[3].split(','):
        a = a.strip()
        if len(a) < 4 or any(c.isdigit() for c in a) or '=' in a or not script_ok(a): dropped += 1; continue
        if fold(a) in words: dropped += 1; continue
        latin = any(c.isalpha() and unicodedata.name(c, '').startswith('LATIN') for c in a)
        if latin and a == a.lower(): dropped += 1; continue   # machine transliterations are all lower case
        alts.append(a)
    kept_alts += len(alts)
    for n in (f[1], f[2]):
        if fold(n) in words: common.add(fold(n))
    g = f[:15]
    g[3] = ','.join(dict.fromkeys(alts))
    for k in (6, 7, 9, 10, 11, 12, 13): g[k] = ''
    rows.append('\t'.join(g))
header = '# GeoNames cities15000 (https://www.geonames.org), CC BY 4.0. Trimmed for Lyt by tools/trim-geonames.py.'
open(out_tsv, 'w', encoding='utf-8').write(header + '\n' + '\n'.join(rows) + '\n')
open(out_common, 'w', encoding='utf-8').write('\n'.join(sorted(common)) + '\n')
print(len(rows), 'cities;', kept_alts, 'other names kept,', dropped, 'dropped;', len(common), 'common-word names')

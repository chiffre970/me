#!/usr/bin/env python3
"""
generate_homophone_map.py — Build a compact homophone lookup from CC-CEDICT,
scoped to words that are targets or homophones of the 1000-card deck.

Output (Resources/homophone_map.json):
  { "hanzi": ["tone-marked-pinyin", ...], ... }
  Keys include both simplified and traditional where they differ.
  Values are deduplicated lists of tone-marked pinyin readings (noun/surname
  readings deprioritised but included for completeness).

Usage:
    python3 -I Tools/generate_homophone_map.py \\
        --dict /tmp/mandarin-card-1203/dict.gz \\
        --deck Resources/deck.json \\
        --output Resources/homophone_map.json
"""

import argparse
import gzip
import json
import re
import sys

# ---------------------------------------------------------------------------
# Pinyin: numbered → tone-marked  (identical to generate_deck.py)
# ---------------------------------------------------------------------------
TONE_TABLE = {
    'a': ['ā', 'á', 'ǎ', 'à', 'a'],
    'e': ['ē', 'é', 'ě', 'è', 'e'],
    'i': ['ī', 'í', 'ǐ', 'ì', 'i'],
    'o': ['ō', 'ó', 'ǒ', 'ò', 'o'],
    'u': ['ū', 'ú', 'ǔ', 'ù', 'u'],
    'ü': ['ǖ', 'ǘ', 'ǚ', 'ǜ', 'ü'],
}

def convert_syllable(syl):
    if not syl:
        return syl
    tone = 5
    if syl[-1].isdigit():
        tone = int(syl[-1])
        syl = syl[:-1]
    syl = syl.replace('u:', 'ü')
    if tone == 5:
        return syl
    s = syl.lower()
    if 'a' in s:
        v = 'a'
    elif 'e' in s:
        v = 'e'
    elif 'ou' in s:
        v = 'o'
    else:
        v = None
        for c in reversed(s):
            if c in 'aeiouü':
                v = c
                break
    if v is None:
        return syl
    marked = TONE_TABLE[v][tone - 1]
    for i, c in enumerate(syl.lower()):
        if c == v:
            return syl[:i] + marked + syl[i + 1:]
    return syl

def convert_pinyin(py_num):
    return ' '.join(convert_syllable(s) for s in py_num.split())

def norm_pinyin(py):
    """Lowercase, strip spaces — canonical form for set comparison."""
    return py.lower().replace(' ', '')

def base_pinyin(py):
    """Strip tone marks/numbers, lowercase, strip spaces — base syllable form."""
    import unicodedata
    nfd = unicodedata.normalize('NFD', py.lower())
    stripped = ''.join(c for c in nfd if unicodedata.category(c) != 'Mn')
    stripped = re.sub(r'\d', '', stripped)
    return stripped.replace(' ', '')

# ---------------------------------------------------------------------------
# CC-CEDICT parser
# ---------------------------------------------------------------------------
_ENTRY_RE = re.compile(r'^(\S+)\s+(\S+)\s+\[([^\]]+)\]\s+/(.+)/$')

def parse_cedict(dict_gz_path):
    """
    Returns list of (traditional, simplified, tone_marked_pinyin, is_surname).
    Surname entries have uppercase first letter in CEDICT pinyin.
    """
    entries = []
    with gzip.open(dict_gz_path, 'rt', encoding='utf-8') as f:
        for line in f:
            line = line.rstrip('\n')
            if line.startswith('#') or not line:
                continue
            m = _ENTRY_RE.match(line)
            if not m:
                continue
            trad, simp, py_raw, defs = m.group(1), m.group(2), m.group(3), m.group(4)
            is_surname = py_raw[0].isupper()
            py_marked = convert_pinyin(py_raw.lower())
            entries.append((trad, simp, py_marked, is_surname))
    return entries

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dict', required=True)
    ap.add_argument('--deck', required=True)
    ap.add_argument('--output', required=True)
    args = ap.parse_args()

    with open(args.deck, encoding='utf-8') as f:
        deck = json.load(f)

    # Collect deck targets
    target_hanzi = set()
    target_pinyins = set()
    target_base_pinyins = set()
    for card in deck:
        target_hanzi.add(card['hanzi'])
        target_hanzi.add(card['traditional'])
        target_pinyins.add(norm_pinyin(card['pinyin']))
        target_base_pinyins.add(base_pinyin(card['pinyin']))

    print(f"Deck targets: {len(deck)} cards, {len(target_hanzi)} unique hanzi, "
          f"{len(target_pinyins)} unique pinyins", file=sys.stderr)

    # Parse CC-CEDICT
    print("Parsing CC-CEDICT …", file=sys.stderr)
    entries = parse_cedict(args.dict)
    print(f"  {len(entries)} entries", file=sys.stderr)

    # Build lookup: hanzi → ordered list of tone-marked pinyins
    # Key: both simplified and traditional (deduplicated)
    # Scope: target hanzi OR pinyin matches a deck target
    simp_pinyins = {}   # simp → [py, ...]
    trad_pinyins = {}   # trad → [py, ...]

    for trad, simp, py_marked, is_surname in entries:
        normed = norm_pinyin(py_marked)
        base = base_pinyin(py_marked)
        in_scope = (simp in target_hanzi or trad in target_hanzi
                    or normed in target_pinyins
                    or base in target_base_pinyins)
        if not in_scope:
            continue

        # Accumulate readings (surname readings go last)
        for d, hanzi in [(simp_pinyins, simp), (trad_pinyins, trad)]:
            bucket = d.setdefault(hanzi, [])
            if is_surname:
                if py_marked not in bucket:
                    bucket.append(py_marked)
            else:
                # Non-surname readings first
                if py_marked not in bucket:
                    bucket.insert(0, py_marked)
                else:
                    bucket.remove(py_marked)
                    bucket.insert(0, py_marked)

    # Merge: use simplified as primary key; add traditional only where different
    result = {}
    for simp, pys in simp_pinyins.items():
        result[simp] = pys

    for trad, pys in trad_pinyins.items():
        if trad not in result:
            result[trad] = pys
        # (if already present as simplified, skip — same char)

    print(f"Lookup entries: {len(result)}", file=sys.stderr)

    # Verify deck targets are present
    missing = [c['hanzi'] for c in deck if c['hanzi'] not in result]
    if missing:
        print(f"  Warning: {len(missing)} deck targets not in CC-CEDICT: "
              f"{missing[:5]}", file=sys.stderr)

    # Count homophone entries (scope: same pinyin as a target but different chars)
    homophones = {h: pys for h, pys in result.items()
                  if h not in target_hanzi and
                  any(norm_pinyin(py) in target_pinyins for py in pys)}
    print(f"  Homophone entries (not deck targets): {len(homophones)}", file=sys.stderr)

    with open(args.output, 'w', encoding='utf-8') as f:
        json.dump(result, f, ensure_ascii=False, separators=(',', ':'))

    size_kb = len(json.dumps(result, ensure_ascii=False)) / 1024
    print(f"Written {args.output} ({size_kb:.1f} KB)", file=sys.stderr)

if __name__ == '__main__':
    main()

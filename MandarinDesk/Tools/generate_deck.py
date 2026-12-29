#!/usr/bin/env python3
"""
generate_deck.py — Build a Mandarin flashcard deck from SUBTLEX-CH and CC-CEDICT.

Usage:
    python3 -I generate_deck.py \\
        --freq /tmp/mandarin-card-1203/freq.zip \\
        --dict /tmp/mandarin-card-1203/dict.gz \\
        --output deck.json \\
        [--n 1000]

Output schema per card:
    rank: int — SUBTLEX-CH frequency rank (1 = most frequent)
    hanzi: str — simplified Chinese
    traditional: str — traditional Chinese (same as hanzi when identical)
    pinyin: str — tone-marked pinyin
    meaning: str — concise English meaning (learner-friendly)
    details: str — part of speech + fuller usage notes
"""

import argparse
import csv
import gzip
import io
import json
import re
import sys
import zipfile

# ---------------------------------------------------------------------------
# Part-of-speech full names (SUBTLEX-CH / PKU tagset)
# ---------------------------------------------------------------------------
POS_NAMES = {
    'a': 'adjective',
    'ad': 'adjectival adverb',
    'ag': 'adjective morpheme',
    'an': 'adjectival noun',
    'b': 'distinguishing word',
    'c': 'conjunction',
    'cc': 'coordinating conjunction',
    'd': 'adverb',
    'dg': 'adverb morpheme',
    'e': 'exclamation',
    'f': 'localizer',
    'g': 'morpheme',
    'h': 'prefix',
    'i': 'idiom',
    'j': 'abbreviation',
    'k': 'suffix',
    'l': 'temporary group',
    'm': 'numeral',
    'mq': 'numeral-classifier compound',
    'mg': 'numeral morpheme',
    'n': 'noun',
    'ng': 'noun morpheme',
    'nr': 'personal name',
    'ns': 'place name',
    'nt': 'organization name',
    'nz': 'proper noun',
    'o': 'onomatopoeia',
    'p': 'preposition',
    'q': 'classifier',
    'r': 'pronoun',
    'rg': 'pronoun morpheme',
    's': 'locative noun',
    't': 'time word',
    'tg': 'time word morpheme',
    'u': 'structural particle',
    'ug': 'structural particle morpheme',
    'v': 'verb',
    'vd': 'adverbial verb',
    'vg': 'verb morpheme',
    'vn': 'verbal noun',
    'w': 'punctuation',
    'wp': 'punctuation',
    'x': 'string',
    'y': 'modal particle',
    'yg': 'modal particle morpheme',
    'z': 'state verb',
}

# ---------------------------------------------------------------------------
# Pinyin: numbered → tone-marked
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
    """Convert one numbered pinyin syllable to tone-marked (e.g. 'wo3' → 'wǒ')."""
    if not syl:
        return syl
    tone = 5
    if syl[-1].isdigit():
        tone = int(syl[-1])
        syl = syl[:-1]
    # CEDICT and SUBTLEX both use u: for ü
    syl = syl.replace('u:', 'ü')
    if tone == 5:
        return syl
    s = syl.lower()
    # Determine which vowel gets the mark (standard pinyin rules)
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
    """Convert space-separated numbered pinyin string to tone-marked."""
    return ' '.join(convert_syllable(s) for s in py_num.split())

# ---------------------------------------------------------------------------
# CC-CEDICT parser
# ---------------------------------------------------------------------------
_ENTRY_RE = re.compile(r'^(\S+)\s+(\S+)\s+\[([^\]]+)\]\s+/(.+)/$')
_VARIANT_RE = re.compile(r'^(?:old |archaic |variant of |see ).*\[', re.IGNORECASE)

def parse_cedict(dict_gz_path):
    """
    Parse CC-CEDICT gzip file.

    Returns dict: simplified_hanzi → list of
        (traditional, pinyin_marked, pinyin_numbered_lower, defs_list, is_surname)
    ordered as they appear in the file.
    is_surname: True when CEDICT pinyin starts with uppercase (surname convention).
    """
    lookup = {}
    with gzip.open(dict_gz_path, 'rt', encoding='utf-8') as f:
        for line in f:
            if line.startswith('#'):
                continue
            m = _ENTRY_RE.match(line.rstrip('\n'))
            if not m:
                continue
            trad, simp, py_num, defs_raw = m.groups()
            py_num_stripped = py_num.strip()
            py_num_low = py_num_stripped.lower()
            py_marked = convert_pinyin(py_num_stripped)
            defs = [d.strip() for d in defs_raw.split('/') if d.strip()]
            is_surname = py_num_stripped[0].isupper()
            if simp not in lookup:
                lookup[simp] = []
            lookup[simp].append((trad, py_marked, py_num_low, defs, is_surname))
    return lookup

# ---------------------------------------------------------------------------
# SUBTLEX-CH parser
# ---------------------------------------------------------------------------

def parse_subtlex(freq_zip_path):
    """Parse SUBTLEX-CH, return list of row dicts in existing frequency order."""
    with zipfile.ZipFile(freq_zip_path) as z:
        with z.open('SUBTLEX_CH_131210_CE.utf8') as f:
            content = f.read().decode('utf-8-sig')
    return list(csv.DictReader(io.StringIO(content), delimiter='\t'))

# ---------------------------------------------------------------------------
# Entry selection: pick the best CEDICT entry for a word + dominant PoS
# ---------------------------------------------------------------------------

# Keywords in CEDICT definitions that signal a given PoS
_POS_HINTS = {
    'u':  ['structural particle', 'particle: used after', 'particle after verb',
           'particle used after', 'particle indicating', 'aspect particle'],
    'y':  ['modal particle', 'particle ending sentence', 'sentence-final particle',
           'question particle', 'particle indicating', '?/'],
    'd':  ['adverb', 'adverbial'],
    'v':  ['to '],
    'p':  ['preposition', 'used to introduce'],
    'q':  ['classifier', 'measure word', 'used for'],
    'r':  ['pronoun', 'you', 'I ', 'he ', 'she ', 'they', 'we '],
    'm':  ['number', 'numeral', 'digit'],
    'a':  ['adjective'],
    'n':  ['noun'],
    'cc': ['conjunction', 'and; ', 'and/'],
    'e':  ['exclamation', 'interjection', 'grunt', 'groan'],
    'f':  ['direction', 'above', 'below', 'inside'],
}

# ---------------------------------------------------------------------------
# Deterministic per-word overrides (rare readings, bad CEDICT picks, etc.)
# ---------------------------------------------------------------------------
# Keys are simplified hanzi. Values override any subset of the card fields.
OVERRIDES = {
    # 上 shang3 (rare, only in 上聲 tone-name) wins in generator because shang4
    # is "(bound form)" in CEDICT; override to dominant everyday reading.
    '上': {
        'pinyin': 'shàng',
        'meaning': 'on; above; up; upper; to go up; to attend (class)',
        'details': '[localizer] on; above; up; upper; previous; to climb; to get onto; to attend (class or work)',
    },
    # 嗯: CEDICT en1 = "groaning sound" wins via pinyin mismatch fallback;
    # dominant subtitle use is en5 (approval/agreement).
    '嗯': {
        'meaning': 'uh-huh; yeah; mm (expressing approval or agreement)',
        'details': '[exclamation] uh-huh; yeah; mm; OK (expressing approval, agreement, or affirmation)',
    },
    # 干吗: all CEDICT defs are "variant of 幹嘛" cross-refs → no substantive gloss.
    '干吗': {
        'meaning': 'why; what for; what are you doing',
        'details': '[verb] why; what for; what are you doing (colloquial)',
    },
    # 还要: absent from CEDICT, composition fallback concatenates 还 + 要 defs.
    '还要': {
        'meaning': 'still want; also need; have to; even more',
        'details': '[adverb] still want; also need; have to; even more (phrase)',
    },
    # 试试: reduplication — generator template gives awkward "to test (do briefly...)".
    '试试': {
        'pinyin': 'shì shi',
        'meaning': 'give it a try; try it out',
        'details': '[verb] give it a try; try it out (reduplication of 试)',
    },
    # 球: CEDICT picks a self-referential "(variant of 球[qiu2])" entry.
    '球': {
        'meaning': 'ball; sphere; globe',
        'details': '[noun] ball (for sports or games); sphere; globe',
    },
    # 点儿: erhua variant cross-ref → no meaning.
    '点儿': {
        'meaning': 'a bit; a little (erhua variant of 点)',
        'details': '[numeral-classifier compound] a bit; a little; some (erhua variant of 點|点)',
    },
}


def _is_substantive(defs):
    """True if defs are not purely cross-references / variant-of notes."""
    return not all(_VARIANT_RE.match(d) for d in defs)

def _is_bound_form(defs):
    """True if entry is exclusively a bound morpheme (rarely stands alone)."""
    return bool(defs) and defs[0].startswith('(bound form)')

def _substantive_def_count(defs):
    """Count of non-cross-reference definitions (more = more common word)."""
    return sum(1 for d in defs if not _VARIANT_RE.match(d))

def select_cedict_entry(simp, dominant_pos, subtlex_pinyins, cedict_entries):
    """
    Choose the CEDICT entry that best matches the dominant PoS.

    Strategy:
    1. Build lookup: lowercase pinyin → best (substantive, non-surname) entry.
       When two entries share the same pinyin key, non-surname substantive beats
       surname or variant-only entries.
    2. Pass 1: among SUBTLEX readings, find one whose CEDICT defs satisfy a PoS
       hint AND is not a pure bound-form AND is not a surname.
       Tiebreak: most substantive definitions (proxy for most common reading).
    3. Pass 2: same but no bound-form or PoS-hint requirement.
    4. Pass 3: any substantive, non-surname entry in CEDICT for this word.
    5. Pass 4: last resort.
    """
    if not cedict_entries:
        return None
    if len(cedict_entries) == 1:
        return cedict_entries[0]

    # Build index: py_low → best entry.
    # Priority: (1) non-surname substantive > (2) surname substantive >
    #           (3) non-substantive.  Among equals, first occurrence wins
    #           (CEDICT roughly orders common entries before rare ones).
    by_py = {}
    for entry in cedict_entries:
        trad, py_m, py_low, defs, is_sn = entry
        existing = by_py.get(py_low)
        if existing is None:
            by_py[py_low] = entry
        else:
            _, _, _, ex_defs, ex_sn = existing
            # Prefer non-surname substantive over anything else
            if ex_sn and not is_sn and _is_substantive(defs):
                by_py[py_low] = entry
            # Prefer substantive over variant-only
            elif not _is_substantive(ex_defs) and _is_substantive(defs) and not is_sn:
                by_py[py_low] = entry

    hints = _POS_HINTS.get(dominant_pos, [])

    # Pass 1: SUBTLEX reading + PoS hint match + not surname + not bound-form
    # collect all candidates, pick the one with most substantive defs
    candidates = []
    for syl in subtlex_pinyins:
        entry = by_py.get(syl.lower())
        if entry is None:
            continue
        trad, py_m, py_low, defs, is_sn = entry
        if is_sn:
            continue
        if not _is_substantive(defs):
            continue
        if _is_bound_form(defs):
            continue
        defs_text = ' '.join(defs).lower()
        if any(h.lower() in defs_text for h in hints):
            candidates.append(entry)
    if candidates:
        return max(candidates, key=lambda e: _substantive_def_count(e[3]))

    # Pass 2: SUBTLEX reading + substantive + not surname (relax hint + bound-form)
    for syl in subtlex_pinyins:
        entry = by_py.get(syl.lower())
        if entry is None:
            continue
        trad, py_m, py_low, defs, is_sn = entry
        if is_sn:
            continue
        if _is_substantive(defs) and not _is_bound_form(defs):
            return entry

    # Pass 2b: allow bound-form if nothing else
    for syl in subtlex_pinyins:
        entry = by_py.get(syl.lower())
        if entry is None:
            continue
        trad, py_m, py_low, defs, is_sn = entry
        if is_sn:
            continue
        if _is_substantive(defs):
            return entry

    # Pass 3: any substantive, non-surname CEDICT entry for this word
    for entry in cedict_entries:
        trad, py_m, py_low, defs, is_sn = entry
        if is_sn:
            continue
        if _is_substantive(defs) and not _is_bound_form(defs):
            return entry

    for entry in cedict_entries:
        trad, py_m, py_low, defs, is_sn = entry
        if is_sn:
            continue
        if _is_substantive(defs):
            return entry

    # Pass 4: last resort
    return cedict_entries[0]

# ---------------------------------------------------------------------------
# Meaning and details formatting
# ---------------------------------------------------------------------------

_CL_RE = re.compile(r'\s*\(CL:[^)]+\)')
_CL_BARE_RE = re.compile(r'\s*CL:[^\s;]+')
# Inline pinyin cross-refs like [nin2], [zhi1 dao5] — numbered tone codes
_INLINE_REF_RE = re.compile(r'\s*\[[a-z][a-z0-9 ]*[0-5]\]')
_ALSO_PR_RE = re.compile(r'\s*;?\s*(?:also|Taiwan)\s+pr\.\s*$')

def _strip_cl(text):
    """Remove CEDICT classifier cross-references from a definition string."""
    text = _CL_RE.sub('', text)
    text = _CL_BARE_RE.sub('', text)
    return text.strip().strip(';').strip()

def _is_cl_def(d):
    """True if definition is purely a classifier cross-reference line."""
    return d.strip().startswith('CL:')

def _strip_inline_refs(text):
    """Strip CEDICT inline tone-numbered pinyin refs and trailing 'also pr.' fragments."""
    text = _INLINE_REF_RE.sub('', text)
    text = _ALSO_PR_RE.sub('', text)
    return text.strip()

def format_meaning(defs, max_defs=2):
    """Short English gloss: up to max_defs defs, no CL refs, no inline pinyin refs."""
    substantive = [d for d in defs if not _VARIANT_RE.match(d) and not _is_cl_def(d)]
    chosen = substantive[:max_defs] if substantive else defs[:max_defs]
    cleaned = [_strip_inline_refs(_strip_cl(d)) for d in chosen]
    cleaned = [d for d in cleaned if d and len(d) > 1]
    text = '; '.join(cleaned)
    if len(text) > 90:
        cut = text[:87]
        if ';' in cut:
            text = cut.rsplit(';', 1)[0].rstrip()
        else:
            text = cut + ' ...'
    return text

def format_details(dominant_pos, all_pos_str, defs):
    """Part of speech + all substantive definitions."""
    pos_name = POS_NAMES.get(dominant_pos, dominant_pos)
    substantive = [d for d in defs if not _VARIANT_RE.match(d)]
    full_def = '; '.join(substantive) if substantive else '; '.join(defs)
    if len(full_def) > 400:
        full_def = full_def[:397].rsplit(';', 1)[0] + ' ...'
    return f'[{pos_name}] {full_def}'

# ---------------------------------------------------------------------------
# Card builder
# ---------------------------------------------------------------------------

def _compose_meaning_from_chars(hanzi, subtlex_py_field, dominant_pos, cedict):
    """
    For multi-char words missing from CEDICT with no SUBTLEX gloss,
    compose a meaning from individual character lookups.
    Returns (pinyin_marked, meaning_str, details_str).
    """
    chars = list(hanzi)
    # SUBTLEX pinyin for poly-reading multi-char words looks like
    # 'hai2/huan2 yao1/yao4': space-separated groups, each with slash-alternatives.
    py_groups = subtlex_py_field.split()  # one group per character
    char_pinyins = []
    char_meanings = []
    for i, ch in enumerate(chars):
        group = py_groups[i] if i < len(py_groups) else ''
        readings = group.split('/')
        entries = cedict.get(ch, [])
        best = select_cedict_entry(ch, dominant_pos, readings, entries)
        if best:
            _, py_m, _, defs, _ = best
            char_pinyins.append(py_m)
            subst = [d for d in defs if not _VARIANT_RE.match(d)]
            char_meanings.append((subst[0] if subst else defs[0]) if defs else ch)
        else:
            char_pinyins.append(convert_pinyin(readings[0]) if readings else ch)
            char_meanings.append(ch)

    pinyin = ' '.join(char_pinyins)
    if len(chars) == 2 and chars[0] == chars[1]:
        base = char_meanings[0].split(';')[0].strip()
        meaning = f'give it a try; {base} (briefly)'
    else:
        meaning = '; '.join(char_meanings[:3])
    if len(meaning) > 200:
        meaning = meaning[:197] + ' ...'
    pos_name = POS_NAMES.get(dominant_pos, dominant_pos)
    details = f'[{pos_name}] {meaning}'
    return pinyin, meaning, details


def make_card(rank, row, cedict):
    """Build one card dict from a SUBTLEX-CH row."""
    hanzi = row['Word']
    dominant_pos = row['Dominant.PoS']
    subtlex_pinyins = row['Pinyin'].split('/')

    cedict_entries = cedict.get(hanzi, [])
    best = select_cedict_entry(hanzi, dominant_pos, subtlex_pinyins, cedict_entries)

    if best:
        trad, py_marked, py_low, defs, is_sn = best
        traditional = trad if trad != hanzi else hanzi
        pinyin = py_marked
        meaning = format_meaning(defs)
        details = format_details(dominant_pos, row['All.PoS'], defs)
    else:
        raw_eng = row['Eng.Tran.'].strip().strip('"')
        traditional = hanzi

        if raw_eng and raw_eng != '#':
            # SUBTLEX fallback with real gloss
            pinyin = convert_pinyin(subtlex_pinyins[0])
            parts = re.split(r'[;/]', raw_eng)
            parts = [p.strip() for p in parts if p.strip()]
            meaning = '; '.join(parts[:3])
            if len(meaning) > 200:
                meaning = meaning[:197] + ' ...'
            pos_name = POS_NAMES.get(dominant_pos, dominant_pos)
            details = f'[{pos_name}] {raw_eng[:400]}'
        else:
            # '#' or empty: compose from character lookups
            pinyin, meaning, details = _compose_meaning_from_chars(
                hanzi, row['Pinyin'], dominant_pos, cedict)

    card = {
        'rank': rank,
        'hanzi': hanzi,
        'traditional': traditional,
        'pinyin': pinyin,
        'meaning': meaning,
        'details': details,
    }
    if hanzi in OVERRIDES:
        card.update(OVERRIDES[hanzi])
    return card

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(
        description='Generate Mandarin flashcard deck from SUBTLEX-CH and CC-CEDICT'
    )
    parser.add_argument('--freq', required=True,
                        help='Path to SUBTLEX-CH zip (freq.zip)')
    parser.add_argument('--dict', required=True,
                        help='Path to CC-CEDICT gzip (dict.gz)')
    parser.add_argument('--output', required=True,
                        help='Output JSON file path')
    parser.add_argument('--n', type=int, default=1000,
                        help='Number of cards (default: 1000)')
    args = parser.parse_args()

    print(f'Parsing CC-CEDICT from {args.dict} …', file=sys.stderr)
    cedict = parse_cedict(args.dict)
    n_entries = sum(len(v) for v in cedict.values())
    print(f'  {n_entries} entries for {len(cedict)} simplified words.', file=sys.stderr)

    print(f'Parsing SUBTLEX-CH from {args.freq} …', file=sys.stderr)
    rows = parse_subtlex(args.freq)
    print(f'  {len(rows)} rows loaded.', file=sys.stderr)

    top = rows[:args.n]
    print(f'Building {len(top)} cards …', file=sys.stderr)
    cards = []
    for i, row in enumerate(top):
        cards.append(make_card(i + 1, row, cedict))

    from pathlib import Path
    learner_entries = json.loads(Path(__file__).with_name('learner-entries.json').read_text(encoding='utf-8'))
    for card in cards:
        card.update(learner_entries.get(card['hanzi'], {}))

    with open(args.output, 'w', encoding='utf-8') as f:
        json.dump(cards, f, ensure_ascii=False, indent=2)
    print(f'Wrote {len(cards)} cards to {args.output}', file=sys.stderr)


if __name__ == '__main__':
    main()

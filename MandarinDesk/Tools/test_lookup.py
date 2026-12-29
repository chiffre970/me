#!/usr/bin/env python3
"""Quick validation of homophone_map.json against spec test cases."""
import json, sys

with open('Resources/homophone_map.json', encoding='utf-8') as f:
    lookup = json.load(f)
with open('Resources/deck.json', encoding='utf-8') as f:
    deck = json.load(f)

deck_by_hanzi = {c['hanzi']: c for c in deck}

def norm_py(py): return py.lower().replace(' ', '')

def classify(transcript, card_hanzi):
    card = deck_by_hanzi.get(card_hanzi)
    if not card:
        return f"card {card_hanzi!r} not in deck"
    # Normalize (strip punctuation/spaces — simplified simulation)
    import unicodedata
    norm_t = ''.join(ch for ch in transcript
                     if unicodedata.category(ch) not in ('Po', 'Ps', 'Pe', 'Zs', 'Cc'))
    norm_h = card['hanzi']
    norm_trad = card['traditional']
    target_py = card['pinyin']
    target_normed = norm_py(target_py)

    if norm_t == norm_h or norm_t == norm_trad or norm_h in norm_t or norm_trad in norm_t:
        return f"Word matched  (heard={norm_t!r}, target={target_py!r})"

    heard_pys = lookup.get(norm_t, [])
    if not heard_pys:
        return f"Different transcript  (heard={norm_t!r}, not in lookup, target={target_py!r})"

    matching = [py for py in heard_pys if norm_py(py) == target_normed]
    if matching:
        label = "Same sound, different characters" if len(heard_pys) == 1 else "Possible homophone"
        return f"{label}  (heard={norm_t!r} {heard_pys!r}, target={target_py!r})"

    return f"Different reading  (heard={norm_t!r} {heard_pys!r}, target={target_py!r})"

cases = [
    # (transcript, target_card_hanzi, expected_label)
    ("他", "他", "Word matched"),
    ("她", "他", "Same sound, different characters"),
    ("它", "他", "Same sound, different characters"),
    ("塔", "他", "Different reading"),          # tǎ ≠ tā
    # Contextual whole word: target char inside longer transcript
    ("你们好", "你", "Word matched"),           # 你 (nǐ rank 3) in 你们好
    # Punctuation stripped from transcript
    ("他，", "他", "Word matched"),
    # Traditional variant of deck target → Word matched
    ("樓", "楼", "Word matched"),
    # Completely different word
    ("猫", "他", "Different reading"),          # máo ≠ tā (but known reading)
    # Character with known reading but no base-syllable overlap with 他 (tā)
    # 龘 (dá) is in lookup, so it's Different reading, not transcript
    ("龘", "他", "Different reading"),
    # Truly unknown: compound not in lookup
    ("龘龘", "他", "Different transcript"),
]

print("Test results:")
for transcript, card_hanzi, expected in cases:
    result = classify(transcript, card_hanzi)
    ok = "PASS" if expected in result else "FAIL"
    print(f"  [{ok}] {transcript!r} vs {card_hanzi!r}: {result}")

# Show lookup entries for key chars
print()
print("Lookup spot-check:")
for h in ["他", "她", "它", "塔", "楼", "樓", "你好", "猫", "龘"]:
    pys = lookup.get(h, [])
    print(f"  {h!r}: {pys}")

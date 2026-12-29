import json
deck = json.load(open('build/Mandarin Desk.app/Contents/Resources/deck.json'))
print('deck.json entries:', len(deck))
hm = json.load(open('build/Mandarin Desk.app/Contents/Resources/homophone_map.json'))
print('homophone_map.json entries:', len(hm))
for h in ['他', '她', '它', '塔']:
    print(f'  {repr(h)}: {hm.get(h, [])}')

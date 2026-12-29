import gzip, sys

with gzip.open('/tmp/mandarin-card-1203/dict.gz', 'rt', encoding='utf-8') as f:
    lines = f.readlines()
print(len(lines), 'lines')
entries = [l for l in lines if not l.startswith('#')]
print(len(entries), 'non-comment entries')
for l in lines[:3]:
    print(repr(l.rstrip()))
for l in entries[:5]:
    print(repr(l.rstrip()))

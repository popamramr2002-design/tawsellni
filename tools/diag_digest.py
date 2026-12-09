import json
import os

names = {}
urls = {}
prints = {}
errors = []

with open('/tmp/t.jsonl', encoding='utf-8', errors='replace') as handle:
    for raw in handle:
        raw = raw.strip()
        if not raw.startswith('{'):
            continue
        try:
            event = json.loads(raw)
        except Exception:
            continue
        kind = event.get('type')
        if kind == 'testStart':
            test = event.get('test') or {}
            names[test.get('id')] = test.get('name') or ''
            urls[test.get('id')] = (test.get('url') or '').split('/')[-1]
        elif kind == 'print':
            prints.setdefault(event.get('testID'), []).append(event.get('message') or '')
        elif kind == 'error':
            errors.append(event.get('testID'))

keys = ('Expected', 'Actual', 'Which', 'rror', 'xception', 'Found', 'timed out', 'was thrown')
part = int(os.environ.get('PART', '0'))
chunk = errors[part * 10:(part + 1) * 10]
print('PART', part, 'TOTAL', len(errors))
for test_id in chunk:
    lines = []
    for message in prints.get(test_id, []):
        for line in message.split('\n'):
            line = ' '.join(line.split())
            if line and any(key in line for key in keys):
                lines.append(line[:150])
    print('- ' + urls.get(test_id, '?') + ' :: ' + names.get(test_id, '?')[:70])
    print('  ' + ' | '.join(lines[:2]))

import json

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

out = ['FAIL COUNT %d' % len(errors), '']
for test_id in errors:
    out.append('## [' + urls.get(test_id, '?') + '] ' + names.get(test_id, '?'))
    lines = []
    for message in prints.get(test_id, []):
        for line in message.split('\n'):
            line = ' '.join(line.split())
            if line:
                lines.append(line[:300])
    for line in lines[:14]:
        out.append('   ' + line)
    out.append('')

with open('diag-report.txt', 'w', encoding='utf-8') as handle:
    handle.write('\n'.join(out))
print('reported', len(errors))

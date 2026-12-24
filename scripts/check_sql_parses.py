#!/usr/bin/env python3
"""Parse every .sql file we hand the owner with the real PostgreSQL parser.

Why this exists: a regex, a dollar-quote balance count and a "looks right" read
cannot know PostgreSQL's reserved words. `from generate_series(0, 1) as d(offset)`
passes all of them and dies in the SQL editor with 42601 at the worst moment,
because an alias column list wants ColId and `offset` is reserved. libpg_query
(the parser inside Postgres itself, via pglast) rejects it.

    python3 scripts/check_sql_parses.py supabase/migrations/20270174_*.sql
    python3 scripts/check_sql_parses.py docs/kitchen_batch/*.sql   # exits 1 on any failure

Install the parser once per sandbox: pip install pglast
"""
import sys

try:
    from pglast import parser
except ImportError:
    sys.exit('pglast is not installed: pip install pglast (no server needed)')


def main(paths):
    bad = 0
    for path in paths:
        try:
            sql = open(path, encoding='utf-8').read()
        except OSError as error:
            print('MISSING %s (%s)' % (path, error))
            bad += 1
            continue
        try:
            count = len(parser.parse_sql(sql))
            print('ok      %-58s %3d statements' % (path.split('/')[-1], count))
        except Exception as error:  # noqa: BLE001 - the parser's message is the report
            bad += 1
            first = str(error).strip().splitlines()[0]
            print('FAILED  %-58s %s' % (path.split('/')[-1], first))
    print('--- %d of %d failed to parse' % (bad, len(paths)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

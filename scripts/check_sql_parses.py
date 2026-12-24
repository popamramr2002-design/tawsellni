#!/usr/bin/env python3
"""Check a .sql file the way the owner's editor will actually run it.

Three checks, and the last two exist because the first one alone shipped a file
that could not run:

1. **Parse it.** libpg_query (the parser inside PostgreSQL itself, via pglast)
   catches reserved words, unbalanced bodies and malformed statements. A regex
   never could: `from generate_series(0, 1) as d(offset)` looks fine and is 42601.
2. **Require a terminator.** `parse_sql` accepts a final statement with no `;`,
   so it passed `05_20270166_kitchen_hours.sql`, which ends `end $function$` and
   nothing else. The editor sends the paste as one query, PostgreSQL rejects the
   unterminated statement, and *the whole paste rolls back* — nothing lands, and
   the error names whatever the next file was missing. Parsing a file alone is
   not the same as parsing it where it will be run.
3. **Parse the concatenation.** Files handed over together are pasted together.
   A missing terminator at the end of file A surfaces as a syntax error at the
   first token of file B, which is the same fault one file later.

    python3 scripts/check_sql_parses.py file.sql            # one file
    python3 scripts/check_sql_parses.py a.sql b.sql c.sql   # each, then the join
    python3 scripts/check_sql_parses.py --join-only a.sql b.sql

Exits 1 if anything fails. Install the parser once per sandbox: pip install pglast
"""
import sys

try:
    from pglast import parser
except ImportError:  # pragma: no cover - environment problem, not a SQL problem
    sys.exit('pglast is not installed: pip install pglast (no server needed)')


def without_trailing_comments(sql):
    """The text with trailing whitespace and trailing comments removed."""
    text = sql.rstrip()
    while True:
        if text.endswith('*/'):
            start = text.rfind('/*')
            if start != -1:
                text = text[:start].rstrip()
                continue
        lines = text.splitlines()
        if lines and lines[-1].lstrip().startswith('--'):
            text = '\n'.join(lines[:-1]).rstrip()
            continue
        return text


def ends_with_terminator(sql):
    """A file the editor can run ends on `;`, whatever it says above it."""
    text = without_trailing_comments(sql)
    return text.endswith(';'), text[-60:]


def parse(sql):
    try:
        return len(parser.parse_sql(sql)), ''
    except Exception as error:  # noqa: BLE001 - the parser's message is the report
        return 0, str(error).strip().splitlines()[0]


def main(paths, join_only=False):
    failures = 0
    texts = []
    for path in paths:
        try:
            sql = open(path, encoding='utf-8').read()
        except OSError as error:
            print('MISSING %-58s %s' % (path.split('/')[-1], error))
            failures += 1
            continue
        texts.append((path, sql))
        if join_only:
            continue
        name = path.split('/')[-1]
        terminated, tail = ends_with_terminator(sql)
        count, message = parse(sql)
        if not terminated:
            failures += 1
            print('UNTERMINATED %-52s ends: %r' % (name, tail))
        elif count == 0:
            failures += 1
            print('FAILED  %-58s %s' % (name, message))
        else:
            print('ok      %-58s %3d statements' % (name, count))

    if len(texts) > 1:
        joined = '\n'.join(sql for _, sql in texts)
        count, message = parse(joined)
        names = ' + '.join(path.split('/')[-1][:2] for path, _ in texts)
        if count == 0:
            failures += 1
            print('FAILED  joined %-50s %s' % (names, message))
        else:
            print('ok      joined %-50s %3d statements' % (names, count))

    print('--- %d failure(s) across %d file(s)' % (failures, len(paths)))
    return 1 if failures else 0


if __name__ == '__main__':
    args = sys.argv[1:]
    only_join = '--join-only' in args
    args = [a for a in args if a != '--join-only']
    sys.exit(main(args, join_only=only_join))

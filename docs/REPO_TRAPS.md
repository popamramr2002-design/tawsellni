# Two ways this repository bites at midnight

Written 2026-12-23, after both were met for real in one evening. Neither is a bug
in the app. Both make a green result mean something it does not mean, which is
worse than a red one.

## 1. A migration the replay does not name is never run

`scripts/replay_migrations.sh` reads `supabase/replay_order.txt` when that file
exists, and then it reads **only** the files named there. The directory listing
is the fallback for a tree without an order file, not the rule.

So a migration dropped into `supabase/migrations/` that nobody adds to
`replay_order.txt` is **never executed and never reported as missing**. The run
stays green, the file count goes up by nothing, and a fresh database comes up
without it. Three migrations were in exactly that state tonight — `20270157`,
`20270158`, `20270159` — and a green replay had nothing to say about any of them.

When you add a migration: name it in `replay_order.txt` in the same commit, in
the position the chain needs rather than at the end of the file, and then open
the replay's own report and check that your filename is printed in it.

## 2. `git revert` in a shallow clone reverts against nothing

A `--depth 1` clone has no parent commit. `git revert HEAD` there does not undo
one commit; it compares that commit against an empty tree and **deletes every
file it added** — 1,156 files and 228,637 deletions, in tonight's case.

It looks like a normal revert in the output. Only the `--stat` gives it away.

Before reverting, check `git rev-parse HEAD~1`. If it fails, deepen first:

```
git fetch --depth 3 origin main
```

Or clone without `--depth` at all. A shallow clone is fine for reading and for
applying a patch; it is not fine for history operations.

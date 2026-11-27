# Backup and disaster recovery

**RTO 1 hour · RPO 5 minutes** (targets; measured restore is still owed —
DEBT-044).

## What the platform provides

| item | Pro plan | Notes |
|---|---|---|
| Daily automated backup | yes, 7 days retained | dashboard → Database → Backups |
| Point-in-time recovery (PITR) | add-on, 7 days | restore to any second in the window |
| Storage objects | versioned per bucket | check the bucket's versioning setting |
| Auth users | included in the database backup | `auth.users` lives in Postgres |

Free plan has **no** daily backups and no PITR; this is another reason the Pro
upgrade (ADR-001) is a launch blocker.

## Restore procedure

1. **Decide the target time** (last known good), then open a new project from the
   backup/PITR — never restore over the live database while it is serving.
2. Run `supabase/verify_migrations.sql` on the restored project: every row must
   be `OK`, and `schema_ready = 1`.
3. Compare with the live project:
   - `supabase_migrations.schema_migrations` (46 rows after Part F),
   - `select count(*)` on `requests`, `trips`, `users`,
   - the newest `created_at` in `requests`.
4. Point staging at the restored project and run the smoke test
   (`supabase/TESTING_GUIDE.md`) before touching production.
5. Rotate keys only if the incident involved credential exposure.

## Monthly restore test (checklist)

- [ ] Restore yesterday's backup into a scratch project.
- [ ] Run `verify_migrations.sql` and record the result in this file.
- [ ] Run `supabase/RLS_TESTS.sql` against it.
- [ ] Drop the scratch project.
- [ ] Record restore duration (target < 1 h).

## Gaps

- No restore has been executed yet: DEBT-044.
- `pg_cron` is not installed, so `cleanup_old_data()` is not scheduled; a backup
  therefore contains up to the full retention window of operational rows. That
  is acceptable for restore, not for privacy export.

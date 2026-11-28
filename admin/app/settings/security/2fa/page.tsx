/**
 * `/settings/security/2fa` — alias of the canonical 2FA page at `/security`.
 *
 * The panel is one screen, not two: enrolment, verification, disabling and the
 * recovery codes all call the same SECURITY DEFINER RPCs (migration 0047). This
 * route only exists so a bookmark or a security checklist link cannot dead-end,
 * and so the path in `docs/ALPHA_READINESS_REPORT.md` resolves.
 */
export { default } from '../../../security/page';

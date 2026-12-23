# The drawer has one role row: «تبديل الدور»

His words: «قسم الأدوار شكله وحش وفيه صفوف كتير؛ خليه زرار واحد اسمه تبديل الدور،
ولما يتدوس يفتح شاشة فيها الأدوار المتاحة وتسجيل أدوار جديدة، وتبقى أحسن».

The rule in `lib/features/navigation/role_navigation.dart` still decides what a
role *is*. What changed is where the drawer shows it: one row, and the roles
themselves moved into a sheet.

## What the drawer shows now

- **One role row**, `switch-role`, pinned above the footer like the role block
  was, and carrying the role in force as its subtitle (`كابتن`, `راكب`, …). It
  is the state as well as the door: the menu answers "which role am I in?"
  without opening anything.
- **The work of the role whose screens the drawer belongs to.** The captain
  drawer is the captain's work (`الرئيسية` / `الرحلات` / `الحساب`), the customer
  drawer is the customer's (`توصيل`, `أكل بيتي`, `الحساب`). A captain who
  switched his school service on keeps «الرحلات المدرسية» in his trips group —
  that row is his own work and it was a role row before, so it had to stay
  reachable somewhere he already is.
- **A cook keeps her panel** in the customer drawer (`لوحة المطبخ`) next to
  «أكل بيتي»: her own kitchen is the work of a role she holds, not an invitation.

## What the sheet shows (`role_switch_sheet.dart`)

1. **الدور الحالي** — the active role, marked with a check. It is the database's
   active role (`users.role`), not the drawer's role, so the sheet tells the
   truth when a cook opens the customer drawer.
2. **أدوارك** — every other role the account holds. Tapping one calls
   `switch_active_role` through `AuthController.switchActiveRole`, then closes
   the sheet and the drawer and `go`es to that role's landing screen: Back must
   not walk into the role that was left behind.
3. **طلباتك** — a role applied for and not held yet (kitchen pending, rejected,
   or approved but not linked). Not switchable (the database refuses an
   unapproved role, see `20270116_pending_role_switch.sql`) and not an
   invitation either: she has already applied. Tapping opens the storefront,
   which draws that state, exactly as the old drawer row did.
4. **أضف دور** — the roles the account does not hold, each opening the flow that
   registers it: «كن كابتن» → `/onboarding`, «كن مندوب توصيل» → `/role`,
   «كن سائق مدرسة» → `/captain/profile`, «كن طبّاخ» → `/kitchens/apply`.
5. **تفعيل الأدوار** — the documents screen. It was the drawer's last pinned
   row; the sheet is where the roles live now. (The documents screen itself is
   being made role-subject next; this row is the seam.)

Held, application and invitation rows all come from `roleRows()`, so the two
drawers and the sheet cannot disagree about a role.

## «إعدادات» appears once

The drawer row is the one entry: it is one tap from every screen, which is the
one-handed path, and it opens `SettingsScreen` (`/settings`; the captain drawer's
row opens `/captain/settings`, which builds the same screen).

On the profile page reached by tapping the name, the section heading that said
«الإعدادات» now says «خدمات الحساب» — those rows (wallet, addresses, payment
methods, support, notifications) are account shortcuts, not the settings screen.
Nothing on that page was removed: the font-size slider and the dark-mode switch
under «التفضيلات» are still there, so no control lost its home.

## Where each entry point went

| Before (drawer row) | Now |
| --- | --- |
| `switch-to-rider` | sheet → «أدوارك» → راكب |
| `ride-requests`, `ship-requests` | sheet → «أدوارك» → كابتن (his own drawer carries both) |
| `school_trips` (service on) | captain drawer → `الرحلات` group |
| `cook-panel` | customer drawer (`لوحة المطبخ`) when she holds a kitchen; otherwise sheet → «أدوارك» → طبّاخ |
| `cook-application-*` | sheet → «طلباتك» |
| `become-captain`, `become-delivery-agent`, `become-cook`, `become-school-driver` | sheet → «أضف دور» |
| `role-activation` | sheet → «تفعيل الأدوار» |
| `delivery-agent` (work row) | sheet → «أدوارك» → مندوب → `/delivery-agent` |

## Known limits

- A delivery agent's work row still opens `/delivery-agent`, the only screen that
  role has.
- «كن مندوب توصيل» still opens `/role`, the account-type picker, and «كن سائق
  مدرسة» opens `/captain/profile`, where the school switch lives.
- The sheet's switch is the real RPC. If `switch_active_role` refuses (a role
  suspended, or a role not held), the sheet shows the error and stays open
  instead of pretending the role changed.

## What a future reader must not undo

- **Do not put role rows back in the drawer.** One row is the whole point; the
  invitation rows in the middle of the menu are the defect he reported.
- **The application rows are not invitations.** A woman waiting for review must
  never be offered «كن طبّاخ» again, and must never lose her way back.
- **`roleSwitcher` counts a linked kitchen as a held role** even when
  `users.roles` has not caught up, because `roleRows` already gives her the
  panel. Without that, her own kitchen would be missing from «أدوارك» and
  «كن طبّاخ» would appear instead.

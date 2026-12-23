# The side menus are built from the user's roles

His rule, in his own words: «القائمة الجانبية المفروض تظهر بناءا على ادوار المستخدم
يعنى هناك المستخدم مش مندوب توصيل يبقى تبويب مندوب توصيل مش يظهرله ويظهر له تحت كن
كابتن او مندوب ولما نضيف المدرسة نكتب كن سائق مدرسة».

The rule is stated once, in `lib/features/navigation/role_navigation.dart`, and
both `CaptainDrawer` and `ServiceDrawer` render what `roleRows()` returns:

1. a role the user holds shows its work, and the row makes the role active first
   when it is not the one they are acting in;
2. a role they do not hold shows an invitation — «كن كابتن»، «كن مندوب توصيل»،
   «كن سائق مدرسة»، «كن طبّاخ»;
3. exactly one of the two per role, never both, never neither. The role a drawer
   belongs to is left out of that drawer: its work is the drawer itself.

A kitchen that is applied for but not yet hers is a third row kind
(`RoleRowKind.application`): it is not work, because the panel is not open to her
yet, and it is not an invitation, because she has already applied. It says what
is happening («طلبك تحت المراجعة»، «طلبك اترفض»، «مطبخك معتمد — جاري التفعيل»)
and opens the storefront, which draws that state. A read that failed is not a
"no": `unknown` shows neither row, the same rule the route guard already follows.

## Two things a future reader must not undo

- **The drawer no longer carries the delivery-agent ordering entry for
  non-agents.** It lives on Home and in the ship flow. That was deliberate: a
  role tab for a role the user does not hold is the defect this change fixes.
  Do not "restore" it as a missing feature.
- **The role rows are pinned above the footer, and the account group needs a
  small scroll at 360×800 because of it.** That is the accepted trade: a row he
  cannot reach is a defect; a row he must scroll to is a drawer.

## Known limits

- A delivery agent's work row opens `/delivery-agent`, the only screen the app
  has for that role; there is no agent panel yet.
- «كن مندوب توصيل» opens `/role`, the account-type picker, and «كن سائق مدرسة»
  opens `/captain/profile`, where the school switch lives. Neither has a
  dedicated activation screen of its own yet.

## Known issue, not fixed tonight

The school row can flicker out for the first frame while the auth read is in flight. `RoleFacts.watch` infers the captain from `currentUserProvider`, which is null until that read lands, so the captain profile is not watched and the switch reads as off. Visible on a slow connection. The fix is to stop inferring auth from a null user — `signedOutProvider` in `lib/features/auth/presentation/providers/auth_controller.dart` already distinguishes "still loading" from "signed out" — or to let the drawer that owns the captain profile pass `schoolServiceOn` in and keep `RoleFacts` out of auth inference.

The eight captain destinations are a promise to a working captain whose school service is on; that is why the work row follows her own switch and only the invitation follows the app-wide flag.

# The side menu follows the role, not the screen

His words: «غيرت الدور الى مندوب لم يتم تحديث القائمة الجانبية وظهرت قائمة التى تظهر
للراكب» — he switched the role to مندوب, the «تبديل الدور» row in the menu already
read «مندوب», and the menu around it was still the rider's: «توصيل»، «أكل بيتي»،
«لوحة المطبخ».

## What was actually wrong

Not the account. `switch_active_role` wrote `users.role`, `AuthController` put the
new user in `authControllerProvider`, and every widget watching it rebuilt — the
role row reading «مندوب» in the same menu is the proof.

Not `role_navigation.dart` either: `roleRows` already gives a delivery agent his
work row and «كن مندوب توصيل» to everyone else.

The defect was **which menu a screen builds**, and it had two sources:

1. `ServiceScaffold` took a boolean, `isCaptain`. Every other screen — including
   `/delivery-agent/work`, the courier's own board — got the customer's
   `ServiceDrawer` by default. The screen decided whose menu it was; the role
   never got a say.
2. There was no courier menu at all for the rule to hand him. The rider drawer
   was the only one a non-captain screen could show, so a delivery agent's board
   could only ever open the customer's list.

So the role did reach the drawer's *state* (the role row named it) but not the
drawer's *choice*, because that choice was a constant of the screen.

## What it is now

One function decides, and both the drawer and its button key read it:

```dart
enum DrawerOwner { customer, captain, deliveryAgent }
DrawerOwner drawerOwnerFor(UserRole? role) => …
```

- `ServiceScaffold` renders `_RoleDrawer`, a `ConsumerWidget` that watches
  `currentUserProvider` — the same provider the role row and the sheet read — and
  builds `ServiceDrawer` (customer), `CaptainDrawer`, or the new
  `DeliveryAgentDrawer`. The switch writes that provider, so the frame that shows
  the new role in «تبديل الدور» is the frame that shows the new role's menu.
  There is nothing to invalidate by hand and no second path to keep in sync.
- The drawer button's key comes from the same owner
  (`drawer-btn-…`, `captain-drawer-btn-…`, `delivery-agent-drawer-btn-…`), so a
  test cannot tap "the drawer button" and assert the wrong menu.
- `isCaptain` survives as the fallback for the one case with no account to ask —
  the first frame after a restart, or a signed-out visitor. It is not consulted
  once there is a user.

## The courier's menu

`delivery_agent_drawer.dart`, in the shape of the captain's:

- **شغلي** — «طلبات متاحة» (`/delivery-agent/work`), the one screen the role has.
- **الحساب** — المحفظة، الإشعارات، الإعدادات, the same four the customer's drawer
  carries.
- Pinned above the footer: «تبديل الدور» (naming the role in force), the language
  row, logout.

A courier has no customer rows, by his own design: «تبديل الدور» is one tap to
راكب, which is where «توصيل» and «أكل بيتي» live.

## What a future reader must not undo

- **Do not give a screen its own menu again.** A per-screen flag is what let the
  courier's board open the customer's drawer while the role said مندوب. The role
  in force decides, in `drawerOwnerFor`.
- **The role row and the menu read the same provider on purpose.** They are the
  two surfaces that disagreed in his screenshot.
- **`isCaptain` is a fallback, not a switch.** It answers only while there is no
  account.

## Known limits

- A captain on a customer screen (the storefront the captain drawer links to, or
  a parcel's tracking) now keeps the captain's menu, because the role in force
  is captain. That is the rule working, not a leak: the captain drawer carries
  the storefront row and «تبديل الدور» carries the way back to راكب.
- The courier's menu has one work row because the role has one screen. When the
  role grows a second (his deliveries, his earnings), the row goes in `work`
  beside «طلبات متاحة» — the rule and the drawer both already allow it.

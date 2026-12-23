# «مستنداتي» — one documents screen, one role at a time

His words: «كل دور بيعرض مستنداته لوحده والشاشة بقت تقيلة؛ عايز المستندات كلها في
تاب واحد، ولما أختار دور تظهر مستنداته هو، الإلزامي منها إلزامي والباقي اختياري،
و«فعّل دور جديد» يوريني اللي الدور ده ناقصه بس».

The screen had one card per role the account held, each with its own full document
list, its own upload buttons and its own open-role button. Nothing was wrong with
the data; the layout was the weight.

## What the screen is now

`RoleActivationScreen` (`/role-activation`) has a **subject**: one role, chosen
from the chips at the top, or handed in by the route (`?role=captain`) when the
role sheet's «أضف دور» sends somebody here.

Two views of the same role:

- **a role the account holds** — every document the role needs, required ones
  first and tagged «إلزامي», optional ones under «مستندات اختيارية», each with
  its own state (معتمدة / قيد المراجعة / مرفوضة / ناقص). An approved document is
  locked: no upload button, and the role's own «فتح شاشة …» appears when the
  whole set is approved.
- **a role the account does not hold** («فعّل دور جديد») — only what the role
  still needs: required and not approved first, optional and not approved below.
  Everything already approved is out of the list, and «كمّل تسجيل الدور» goes on
  to that role's registration flow.

## The two things the screen must not flatten

Both come from the data, and neither is re-derived in the widget:

- **`role_required_documents`** (seeded in `20261225_multi_role_support.sql`,
  mirrored by `kRoleDocumentSpecs`) declares, per role, which documents are
  required and which are optional. The screen reads that; it does not keep its
  own list.
- **`resolveRoleActivation`** decides whether a document counts. A shared kind
  (`kind.isSharedAcrossRoles`: the photo and the national ID) counts for every
  role whatever role its row was uploaded under, and carries `fromRole`. A
  role-specific kind counts only for the role it was uploaded for. So an
  approved licence for a captain does **not** satisfy the delivery agent's
  optional licence, while an approved photo does carry across.

That is why the screen has «محسوب لك بالفعل»: while activating a role, an
approved shared document is listed read-only with the role it was approved under
(«محسوب من دور كابتن — مش مطلوب تاني»). It is not something left to do, and
hiding it would hide the one promise that makes a single documents tab better
than four.

## The clipped button

«فتح شاشة كابتن» was photographed sitting under the header. The bar was a
default `AppBar` over a scrolling list, so content slid under a see-through bar
and read as cut. The bar is now an opaque surface with a hairline underneath, the
same treatment every other screen's bar has, and a test asserts the button's top
is below the bar's bottom.

## Where it lives

The role sheet's last row opens it — «مستنداتي» instead of «تفعيل الأدوار» — and
the sheet's «أضف دور» rows open it with that role as the subject. An invitation
for a service the account's role already covers (the school line, for a captain)
keeps its own screen, because there is no new role to activate there.

## Known limits

- The route takes one query parameter (`?role=`). A role name this build does not
  know falls back to the account's active role rather than failing the screen.
- Uploading is still one document at a time through the image picker; the screen
  does not batch.

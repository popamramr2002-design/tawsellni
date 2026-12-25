# The vendor screen: one verb, and confirmations in her words

Date: 25 December 2026. Decided by the owner, written down before anything is
built, because this screen will be edited by someone who was not in the
conversation.

## What was decided

- **A mother gets a full account with a `vendor` role**, using the existing
  multi-role machinery (`user_roles`, `active`, `status`). No second role system.
- **A separate `vendor_products` table**, not a `vendor_id` column on
  `grocery_products`. A mother's daily dish and a supermarket SKU do not age the
  same way, and a shared table puts `vendor_id is null` into every grocery query
  forever. A shared table saves a migration and costs every future reader.
- **Products go live immediately on publish.** There is no pending state and no
  approval queue in front of the customer: a dish that waits for approval misses
  the lunch rush, which is why the home kitchens work the same way.
- **Every publish notifies the admin**, who may then approve or delete. The
  notice is a follow-up, not a gate. If the admin does nothing, the product
  stays live.
- **A deletion notifies her with the dish named and a reason she can act on**,
  and leaves a record: `deleted_at`, `deleted_by`, `delete_reason` on the row,
  with every read filtered `where deleted_at is null`. One row, one truth — a
  log table drifts from the row it describes, and then «الطبق ده راح فين» has two
  answers.
- **She sets her delivery windows, and payment is fully upfront.**

## The two rules to keep, even under pressure

**One verb per screen. A screen that needs a second verb is two screens.**

This is the rule that will save this screen in six months, when someone offers
to add «الإحصائيات» and «الإعدادات» to her dish list. She is the only user in
this product who is not a professional. Her screen opens on her dishes and one
button, «أضيفي طبق». That is the whole screen.

**Every confirmation says what happened and what it means for her.**

«الطبق اتنشر، والعميل يقدر يطلبه دلوقتي» — not «تم الحفظ بنجاح». The second
sentence tells her a system accepted input; the first tells her a customer can
buy her food tonight.

The same rule applies to a refusal. The deletion message names the dish and
gives a reason plus the next step: «اتشال طبق كبدة إسكندراني: الصورة مش واضحة»
and «تقدري ترفعيه تاني بصورة أوضح». That is the difference between a shop that
recovers and a shop that gives up.

## What her screens are

**Her dishes.** Kitchen name, then her dishes as cards: photo, name, price, and
one word for whether it is up today («متاح» / «مش متاح»). One large button:
«أضيفي طبق». No tabs, no statistics, no dashboard vocabulary, no counters.

**Adding a dish.** Photo first — the thing she can do without thinking and the
thing customers judge — then name, price, an optional description, and a switch
«متاح النهاردة» already on. Two buttons: «حفظ», «إلغاء». No draft state and no
«قيد المراجعة»: she never sees the admin's machinery, because there is no gate
to see.

**Her orders.** The same shape as the kitchen panel the cooks use: an order
card, one button that changes with the state, and nothing else.

No English, Latin numerals, no red except a real refusal, and the app's one
accent colour, so her shop does not look like a different product.

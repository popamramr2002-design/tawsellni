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

## طازة joins the same model (25 December, later the same night)

His words: **«بالاسم والصورة مثلا تبويب لحوم وداخل التبويب لحمة كندوز او ضانى
وهكذا، وطبعا التبويبات والاصناف سيضعها الادمن، وممكن نضيف حساب لمحلات وسوبر ماركت
لاضافة منتجاتهم مثل المطبخ.»**

So طازة becomes a **marketplace**, not a platform catalogue: shops and
supermarkets get accounts **like the mother's** — sign in, add products, live
immediately, admin notified, admin may delete with a reason.

**One vendor model serves both.** The account, the product, the publish, the
notice, the deletion and its trace are the same machinery for a mother's dish and
a supermarket's shelf. **He does not get two systems that drift.**

**But the difference he named is real and belongs in the table, not smoothed
over:** a cook's dish is daily and perishable, a shop's product is a standing SKU
with stock.

### One table, three kinds, required fields per kind

`vendor_products` carries `vendor_kind`, and the kinds are `cook`, `shop` and
`platform`:

| field | cook | shop | platform |
| --- | --- | --- | --- |
| `vendor_id` | required | required | null |
| `category_id` | optional | **required** | **required** |
| `sku` | — | **required**, unique per vendor | **required** |
| `stock` | — | **required** | **required** |
| `available_today` | **required** | — | — |
| `unit`, `price`, `name_ar`, `image_url`, `description` | required | required | required |
| `deleted_at`, `deleted_by`, `delete_reason` | the trace, every kind | | |

**Those requirements are a check constraint, not a convention.** A table whose
kinds are enforced by documentation becomes two tables within a year; a table
whose kinds are enforced by a constraint cannot.

### Categories

**Admin-owned, with a name and an image** — «لحوم» as a tab, «لحمة كندوز» and
«ضاني» inside it. `grocery_categories` already exists with `slug`, `name_ar`,
`icon`, `sort_order`, `active`; it needs `image_url` and it is reused. **One set
of tabs for the whole market, not a second categories table** — the customer
does not care who owns a product when they are browsing.

### Why this is a migration, not a second read

طازة is live today on a **platform** catalogue (`grocery_products`, read by
`supabase_grocery_repository`), so the obvious cheap move is a second table and a
union on the market screen. **That is the expensive move.** The existing rows
move into `vendor_products` as `vendor_kind = 'platform'`, and the market screen
reads one table, once — because the product he described is a market where
platform goods and a shop's goods stand on the same shelf, and a union makes that
shelf two shelves stitched together at every query forever.

**What it costs:** roughly a day for the data move and repointing the grocery
repository, half a day for the category image in the admin screen, half a day for
the stock-versus-availability branch in the product form. **It does not double the
vendor work** — one account model, one product table, one publish path, one
delete path. **What it does change is the packaging:** طازة and المطبخ are now one
piece of work, not the mothers first and the market later.

## Before the move: what touches `grocery_products`

It touches live rows, so it gets a report before it runs, the same window as the
other data moves, with the migrations owner — **and not at four in the morning.**

**The report first:** how many `grocery_products` rows, how many categories they
point at, and whether anything references a product id that would break. A
read-only count answers the first two in one paste:

```sql
select
  (select count(*) from public.grocery_products)  as products,
  (select count(*) from public.grocery_categories) as categories,
  (select count(distinct category_id) from public.grocery_products) as categories_in_use,
  (select count(*) from public.grocery_orders)     as orders,
  (select count(*) from public.grocery_orders o
    where jsonb_array_length(o.items) > 0)         as orders_with_items;
```

**What the code says will break, in order of how quietly it fails:**

1. **`grocery_orders.items` is `jsonb`, with no foreign key** (`0035:51`). Historical
   order lines carry product ids inside that JSON, so the move **must preserve
   `id`** — `insert into vendor_products (id, …) select id, … from grocery_products`.
   A new uuid per row turns every past order into a line pointing at nothing, and
   nothing in the schema will complain.
2. **`place_grocery_order` (`0050`)** re-prices every line from
   `grocery_products.price`. Repoint it in the same migration or checkout prices
   against a table that no longer exists.
3. **Arabic search.** Two trigram indexes live on the old table
   (`idx_grocery_products_name_trgm`, `idx_grocery_products_description_trgm`) and
   one composite (`idx_grocery_products_category_active`). Recreate all three on
   the new table; a missing trigram index does not error, it just makes search
   slow and wrong-feeling.
4. **RLS.** `grocery_products_read` and `grocery_products_admin` (`0035:115-121`)
   need equivalents on the new table, plus the vendor's own-row policy that did
   not exist because there were no vendors.
5. **The seed** at `0035:154` inserts catalogue rows. Either it moves with the
   table or it is retired — leaving it in place seeds a table nothing reads.
6. **Three Dart reads** in `supabase_grocery_repository.dart` (lines 67, 85, 100)
   and nothing else in the app.

## The door she cannot find (found live, 25 December)

The live account-type picker offers five tiles: راكب · كابتن · صنايعي · ولي أمر ·
مندوب توصيل. **There is no cook, no kitchen and no vendor.** A woman with a
kitchen application sitting in the admin panel, signing in for the first time, is
asked what kind of account she is and cannot answer. **No new cook can join the
platform today.**

The role itself is not missing: `UserRole.cook` exists (`app_user.dart:4`), the
database enum has it (`20270109_kitchen_cook_role.sql:16`), and the label exists
(`roleLabel_cook` = «طباخة»). **One tile is missing, not one role.**

**The tile reads «عندي مطبخ أو متجر».** Not «بائع»: that is a role noun and it
genders — a woman cooking at home is not «بائع», and «بائعة» on a signup screen is
worse. The tile is not asking what she is called, it is asking what she has, and
that sentence answers it for a mother, a shop and a supermarket at once, in the
words each of them would use. **Inside her own screens she stays «طباخة» and
«مطبخك»**: the door is generic, her screens are hers.

**The kind — cook, shop, platform — is set by the admin at approval, never chosen
at signup.** She never meets the word «vendor kind».

### Three layers, and they ship together

1. **The tile.** One entry, wired to the `cook` role that already exists.
2. **The landing.** `needsRoleSelection` is `!roleSelected` and the router returns
   `/role` **before every kitchen check** (`app_router.dart:177`) — so the app asks
   her what she is at the exact moment it already knows. A pending applicant must
   land on «طلبك قيد المراجعة», not on the picker.
3. **The link.** `my_kitchens()` is membership-only, so an approved owner sees the
   activation gate until an operator links her account (`link_kitchen_member`).

**The third is the one that gets dropped.** If it is not done, the tile only moves
her to a different empty screen — **a door that opens onto a wall.**

# Partial payment is two fields, and `total` is never a remainder

Date: 25 December 2026. A recorded design, not a built feature. The owner asked
for partial payment on kitchen orders (50% / 75% / 100% of the order value at
checkout, the rest collected on delivery, the receipt showing paid, remaining
and total). Nothing is implemented; the refund question below is still open.

## The comment that predicted this feature

`supabase/migrations/20270161_kitchen_order_roles.sql:37-44`, written before
anyone asked for partial payment:

> There is no partial payment to describe: `place_kitchen_order` writes a single
> `payment_method`, so an order is either cash (collect `total`) or wallet
> (collect nothing). **If a split payment is ever introduced, the paid amount has
> to become a column the app reads, not arithmetic on this screen.**

Whoever wrote that named the exact problem in advance, in the place where the
problem would be felt. **That is how this work should be done**, and it is worth
more than the note about payments: a comment that states the invariant and the
condition that would break it turns a future design into a reading exercise
instead of a re-derivation.

## The design

**1. Two explicit fields, never one method plus a percentage.**
A split order carries two methods: the prepaid part (wallet or card) and the
remainder in cash on delivery. The row has to say **how the first part was paid
and how the rest is expected**. One `payment_method` with a percentage beside it
produces an order whose method lies about the remaining money, and the settlement
code cannot tell a wallet half from a cash half.

**2. `due_amount` is its own name, returned explicitly.**
The captain collects the remainder, so the number he reads changes meaning. If it
keeps the name `total` while carrying a remainder, the next person to read that
screen collects the wrong amount. `kitchen_delivery_view` must return
`due_amount` as its own field — a field that changes meaning under the same name
is the same defect as a label pointing at the wrong place.

**3. The cook sees both numbers before she accepts.**
Her order card reads «مدفوع 50% — الباقي 42.50 عند التسليم», not just the total.
She is exposed to the difference: settlement credits her on collection
(`20270167`), so a half-paid order is a different risk from one paid in full, and
she should see it before she cooks.

**4. The percentages are admin-owned**, so 50 can be dropped or 25 added without
a code change — the same rows-not-constants rule as the rest of the settings.

**5. Kitchen orders only.** Not rides, not shipments, not the market.

## Open, waiting on his decision

**When the order is cancelled after she accepts, is the half-split taken from
what he paid, or from the whole order value? And if it is the whole, where does
the rest come from when only 50% was ever collected?**

**الحالة: في انتظار قراره.** A 50/50 split of an uncollected amount pays the cook
money that does not exist, and that is the number that ends in a dispute with a
woman running a kitchen from her home. The refund path is not built until this is
answered.

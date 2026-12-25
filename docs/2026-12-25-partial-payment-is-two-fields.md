# Partial payment is two fields, and `total` is never a remainder

Date: 25 December 2026. A recorded design, not a built feature. The owner asked
for partial payment on kitchen orders (50% / 75% / 100% of the order value at
checkout, the rest collected on delivery, the receipt showing paid, remaining
and total). Nothing is implemented; the refund split is decided below.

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

## The refund split, decided

His words, 25 December: **«من قيمة الطلب وايضا ستم الانهاء بواسطة الادمن ومحادثة
الطرفين.»**

**1. The split is computed on the order value, not on what was collected.** Half
of the whole order goes to the cook and half to the customer, exactly as the
existing cancellation rule says. **The partial payment changes what was
collected, not what is owed.**

**2. When the collected amount does not cover what the split says is owed, the
case goes to the admin**, who settles it with both parties in a conversation. No
automatic charge to anyone, and no money invented.

The objection raised against a 50/50 split of an uncollected amount — that it
pays the cook money that does not exist — is answered by separating the two
facts rather than by changing the split: **the system computes the entitlement,
the admin closes the money.**

**The settlement path is the admin's arbitration screen, not a new one.**
`case_notes` and the shared case shell (the open work on arbitration with both
parties in front of him) is where a shortfall is resolved, so the admin reads the
same four blocks there as everywhere else. **That screen does not exist yet** —
until it does, a shortfall is a state the order can be in with no path to close
it, and that dependency belongs in the plan for both pieces.

### Three consequences for whoever builds it

- **The computation and the collection are two different things.** The order
  records what is owed to each side; whether it has been collected is a separate
  fact. **Never write a settlement that assumes the money is there.**
- **A shortfall is a state, not an error.** An order where the split exceeds what
  was paid is a normal case that needs the admin, not an exception to swallow.
- **The cook must be told where her money is.** If her half is short because the
  customer only paid half, she sees that on the case, in the same words the admin
  sees — not discovering it when her balance differs from what she expected.

## How a shortfall is closed: the admin credits a wallet

His words, 25 December: **«والادمن يقدر بعد خل المنازعة من خلال السات اضافة رصيد
للمحفظة الى الطباخة او الى العميل او الى المندوب.»**

**The arbitration case carries a credit action, for any of the three parties** —
the cook, the customer or the courier — from the same case.

**It writes a `transactions` row like every other movement** (`0001_schema.sql:328`:
`user_id, type, amount, status, ref, note`). The `type` says it came from a ruling,
`ref` carries the case id, and **`note` carries the reason and is required, not
optional**. **Never a bare balance edit:** `wallets.balance` is a running total,
and an adjustment that only moves that number is invisible to everyone reading
the ledger afterwards. That is precisely how five real parcel payments read as
manual edits with nothing behind them.

**In the UI the case must sit beside the action**, because the case is the note:
«أضف 42.50 لمحفظة الطباخة — من نزاع الطلب رقم كذا». A wallet credit with no case
attached is a number nobody can explain a month later.

**So the loop closes:** the system computes the entitlement, the admin rules, the
admin credits the wallet, the ledger records why. **Partial payment and the
arbitration screen are therefore one piece of work, not two that can drift
apart** — neither is scheduled without the other, because a shortfall with no
credit action is a state with no way out, and a credit action with no case is a
number with no reason.

## The whole flow, in five lines

His words, 25 December: **«ويظهر الرصيد فى المحفظة بعد اقفال التزاع.»**

Build it as one thing, in this order. A flow that lives in four tickets gets
built four times and reconciles never.

1. **The system computes what is owed** on a cancellation, **from the order
   value**, not from what was collected.
2. **A shortfall becomes a case** for the admin.
3. **The admin rules**, with both parties in front of him and their answers
   recorded on the case.
4. **He credits the wallet** of whichever party — cook, customer or courier —
   with the reason in `note` and the case in `ref`.
5. **The balance appears in that party's wallet the moment the case closes**,
   with the movement listed under it and marked as coming from the ruling.

**Two things that will be missed if they are not written here:**

- **«فور إقفال النزاع» is a promise about timing.** If the credit and the close
  are two separate steps, one will happen without the other. **Closing the case
  is what writes the credit**, in the same action, or the balance and the case
  will disagree — and the disagreement will be found by the party whose money is
  missing.
- **The party sees it on their own wallet screen in their own words** — not
  «adjustment», not a number with no reason. Same rule as every other row on that
  screen, and the reason the wallet screen is built for every role rather than
  only for captains.

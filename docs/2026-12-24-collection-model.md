# No cash moves between any two people

Final, confirmed by the owner on 2026-12-24. **The platform is the only party that
touches money.** Every screen that shows an amount has to agree with this, and a
decision that lives only in a conversation gets contradicted by the next screen
someone builds.

## The model

1. **The customer pays everything in the app at checkout** — food, service fee and
   delivery. One payment, one amount, before the order is placed.
2. **The delivery fee is known at checkout.** It is a tier computed from the
   distance between the kitchen's pin and the customer's address, shown with the
   rest of the totals before they confirm. **It is not set when a captain
   accepts, and no captain ever names a price.** There is no "the final price is
   set once a captain is assigned" anywhere in the product.
3. **The kitchen is credited the food amount the moment the captain collects from
   her** — pending until then, available to withdraw after.
4. **The captain is credited his delivery fee when he delivers** — into his
   wallet, not into his hand. He withdraws.
5. **The service fee is taken at payment.** It is never collected later and never
   deducted from the kitchen's credit.
6. **Each party sees only their own money.** See the table below.
7. **The platform carries the loss risk, deliberately.** A captain who takes food
   and disappears, or a customer who refuses delivery, is covered by the platform
   and recovered from the captain's wallet. **No flow may have a captain paying
   for food.** Fronting 300 to earn 15 ties up a captain's capital twenty times
   over and turns every honest captain into a debtor.

## Each party sees only its own number

| party | sees | does not see |
|---|---|---|
| **cook** | dish names, quantities, unit prices, and one total — what the food is worth to her | delivery, the service fee, the order total |
| **captain** | his delivery fee | food money, the service fee, any "collect this" figure |
| **customer** | items, delivery, service fee, total | — |

On one order: the customer pays **318** in the app, the kitchen is credited
**300**, the captain is credited **15**. Each screen shows its own number and
nothing else.

The captain's caption, from the ARB key `kitchenDeliveryFeeIsHis`: **«أجرة
التوصيل بتاعتك، بتوصل محفظتك عند التسليم. الأكل ورسوم الخدمة والتوصيل مدفوعين في
التطبيق.»** Nothing is collected at the door, in any order, ever.

## What follows from it, and is not built yet

Everyone ends up holding wallet balance and nobody holds cash, so **withdrawal is
the load-bearing path in the whole model**. It has to be real, quick, and
available to captains and cooks alike — Vodafone Cash or InstaPay. A model where
three people are owed money and only the platform can pay out is only as good as
its payout.

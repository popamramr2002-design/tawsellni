# One collection point, then a split

Decided 2026-12-24 by the owner, in his words: «تمام». Recorded here because every
screen that shows money has to agree with it, and a decision that lives only in a
conversation gets contradicted by the next screen someone builds.

## The model

1. **Food and the service fee are paid inside the app at order time** — wallet or
   card. That is the only payment the customer makes to the platform.
2. **Delivery is cash to the captain at the door.** The amount is fixed when a
   captain accepts the order and **is shown to the customer before they confirm**,
   not at the door.
3. **The kitchen is credited the moment the captain collects the food from her**,
   not on delivery. Until then the amount shows as pending in her wallet; after
   that it is available to withdraw. There is already a pending line and this is
   the same line.
4. **The captain receives his delivery fee only.** No food money passes through
   his hands, and nothing on his screen may suggest he owes the platform anything.
5. **The service fee is taken at the moment of payment.** It is never collected
   later and never deducted from the kitchen's credit.

## The one exception — a fallback, not a mode

A customer with no balance who cannot pay online either tops up first, or the
captain collects everything. In that case the captain's wallet carries a negative
balance that is docked from his later earnings.

**Build for the first path. Do not build the cash fallback yet** — it stays out of
the order flow until the settlement side exists to support it.

## What this means on screen

- **Checkout totals** say plainly that food and service are paid now and delivery
  is cash to the captain. This replaces vague wording about "the final price".
- **Order detail** shows «مدفوع» against food and service and «كاش للمندوب»
  against delivery — not one undifferentiated total.
- **The kitchen's wallet** shows the order amount as pending until collection,
  then available.
- **The captain's card** shows the delivery fee as what he receives and nothing
  else. It carries no collected-amount block: he collects 15, not 318, and a
  large 318 on his card is exactly the confusion to remove.

## Each party sees only its own number

Refined by the owner the same night, and it overrides any earlier reading of the
money block:

| party | sees | does not see |
|---|---|---|
| **cook** | dish names, quantities, unit prices, and one total — what is owed to her for the food | delivery, the service fee, the order total |
| **captain** | his delivery fee | food money, the service fee, any "collect this" figure |
| **customer** | items, delivery, service fee, total | — |

On the same order: the customer paid **318** in the app, the cook is owed **300**,
the captain collects **15** at the door. Each screen shows its own number and
nothing else.

The cook's receipt used to carry «أجرة التوصيل» and «رسوم الخدمة» because delivery
is added rather than included. That reasoning is true and it is not hers; a
number she is not entitled to does not belong on her screen.

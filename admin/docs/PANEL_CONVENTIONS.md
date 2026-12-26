# Panel conventions

Rules the panel is written by. Each one exists because a screen broke in a way
the owner could see.

## A control that changes a value renders the value it wrote

**The rule.** After a write, put the new value into local state and render the
control from that state, then let the reload reconcile:

```tsx
const rows = useAsync<Row[]>(load, []);

const { error } = await sb.from('things').update({ flag: next }).eq('id', row.id);
if (error) { setNotice(error.message); return; }
rows.setData((current) => (current ?? []).map((r) => (r.id === row.id ? { ...r, flag: next } : r)));
rows.reload();
```

`useAsync().setData` takes either a value or `(current) => next`, so the same
call works for a whole list and for one row.

**Why.** The reload is a network round trip. Until it lands the control still
renders the copy it read before the click, so a switch that was just turned off
still says it is on. The owner clicks again, the second click writes the old
value back, and he concludes the panel is broken — which is exactly what he saw.
Two screens shipped this way: the cash switch on a user's card, and the
required/optional checkbox on مستندات الأدوار. Both wrote correctly and both
told him they had not.

**Also applies to** deletes (the row leaves the table when it leaves the
database, not one round trip later) and reordering (the rows move when the
numbers are written).

**Still to convert** — pages that write and then only `reload()`, so each one
needs the same treatment before it can be trusted: `app/coupons`,
`app/emergency`, `app/kitchens` (and its `applications`, `menu`, `orders`
pages), `app/locations`, `app/orders`, `app/pricing`, `app/services`,
`app/schools`, `app/settings/app`, `app/settings/roles`,
`components/settings-advanced`, `components/settings-negotiation`.

## A value the app obeys lives in one table

If the panel shows a fact the app acts on, the panel must read and write the
same row the app reads. `service_types.variants` is a display list nobody
obeys; `service_vehicle_types` is the list a captain is matched against. Two
lists that agree today are a defect, not a coincidence.

## Every number on a screen comes from the panel

No fare, fee, cap or threshold is a constant in Dart. If a screen needs a number
nobody has set, it goes in the panel at zero and the owner prices it later.

## A rule is enforced on the thing it is about, not on the row in front of you

**The rule.** When a rule says «one X», the constraint goes on X. A guard on a
pair, a name, or a screen is not the same rule and will hold until the day two
different rows describe the same X.

**Why.** Three times in one day:

- the class list was guarded on the service's `variants` array while the board
  obeyed `service_vehicle_types`, so the panel told a story the dispatch did not;
- the market catalogue was written to `market_products` while the app sold from
  `grocery_products`, so every price a customer paid was a number nobody could
  see;
- `kitchen_members` was keyed on `(kitchen_id, user_id)`, so linking a second
  account as owner passed the `on conflict` guard and a kitchen ended up with
  two owners — which the refusal case then could not rule on.

Each one looked correct from the screen that wrote it. The check that catches
them is asking what the *reader* obeys, not what the writer stores.

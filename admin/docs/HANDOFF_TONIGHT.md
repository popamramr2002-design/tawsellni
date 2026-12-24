# Handoff — the night of 25 Dec 2026

Written at the end of the run that built support conversations, person notes,
order chat, the voice-note schema and the call seam. **Read this before touching
any of them.**

## What is on `main`, and what has run

| Work | Commit on `main` | Migration | Applied to production? |
| --- | --- | --- | --- |
| Support conversation per person + notes on the account | `111722d` | `20270177_support_threads_and_person_notes.sql` | **yes, verified** — a second thread for one person is rejected by `unique (user_id)`; a person's message writes no notification, an admin reply writes one; a note written from an order is one row that shows on both |
| Order chat between the parties on an order | `a6fd3d4` | `20270178_order_chat.sql` | **yes, verified** — the customer reads one message, the captain reads one, a non-party reads zero |
| Voice note as a message kind, private bucket | `edda3bd` | `20270179_voice_notes.sql` | **yes** — a voice row with no file is rejected, a text row with no words is rejected, a non-party reads zero |
| Voice cap stays at 120 s (his decision: «الرسالة الصوتية ممكن تكون اقل») | — | `20270179` | **yes** — both constraints read `<= 120` on `support_messages` and `order_messages` |
| Call seam (`start_masked_call`) + `call_records` | **not on `main`** — patch with the main agent | must be numbered **above `20270179`** | no |

**What is NOT verified: no page of this work has been seen on the live site.**
`/support` was rendered locally at 390px — it shows the «محتاج رد» queue by
default with both empty states, because production has no conversations yet —
and the app screens have not been rendered at all. The live capture comes after
the deploy. The migrations are proven by trying to break them; the pixels are
not proven at all. **The first person to open `/support`, the order detail, or
the app's `/support/chat` should expect to find layout problems, and should look
at phone width first** — he works on his phone.

Also not built: the kitchen order detail (the food chat has no panel surface
yet — `/kitchens/orders` is a table with a dispatch button and no detail view),
the app's order-chat screen, and the recorder.

## The migration-numbering hazard — read this twice

Tonight four distinct numbering faults each produced a wrong outcome:

1. **Unnamed** — a migration with no number, so nothing could order it.
2. **Duplicate** — two files claiming the same number.
3. **Collided** — a number reused for a different change.
4. **Ordered below** — a lower-numbered file applied after a higher one, so it
   silently wins.

**The first two have gates. The last two do not.** Nothing checks that a new
migration's number is above every applied one, and nothing notices that an older
number arrived later. So:

- **Before writing any migration, read the highest number on `main` and go
  above it.**
- **If a constraint or a function body already shipped, do not edit its file** —
  a re-run of an old file, or a lower-numbered file, can silently undo it. Add a
  new file above the highest number and change it there.
- **If you are not certain of the order, do not push a constraint change at all.**
  Say so and let the main agent route it.

The live example: the voice duration constraint is **`20270179`, at 120 seconds**.
Any change to it must be numbered **above `20270179`**.

## Where the design is written down

- `admin/docs/SUPPORT_AND_NOTES.md` — on `main`. Support thread per person, notes
  that accumulate on the account, the queue that beats a search box.
- `admin/docs/ORDER_CHAT.md` — **sent, may not be on `main`**. Pairwise chat per
  order, the privacy rule, the closed-after-delivery rule.
- `admin/docs/VOICE_NOTES.md` — **sent, may not be on `main`**. Why voice is
  necessary here, the private bucket rule, the two-minute cap, the two recorder
  rules.
- `admin/docs/CALLS.md` — **sent, may not be on `main`**. A call runs until
  somebody hangs up; the record is the fact and never the content. **The call is
  free and over the internet — his decision, «والمكالمة عايزها مجانية» — so the
  seam is filled by a WebRTC service, not a telephony provider, and there is no
  per-minute cost and no phone number anywhere.**

If those three are missing from `main`, they are in the patches the main agent
holds, and they are worth re-landing: they are the only place the reasons are
written down.

## The rules that must not be lost

1. **One support conversation per person, not per order.** Two chats about one
   subject is how a thread gets lost.
2. **The cook never sees what the customer and the captain say to each other.**
   It is enforced in RLS, not in the screen.
3. **A message the admin sends is `sender_role = 'support'`.** Nobody puts words
   in a party's mouth.
4. **The conversation is part of the order's record.** Readable for ever,
   deletable by nobody.
5. **Writing closes when the order is delivered; reading never does.** After
   delivery the app offers support instead of an input box.
6. **A voice note is as private as a text** — private bucket, signed URL, path
   carries the audience.
7. **A recording never leaves the phone before send**, and the person can always
   tell it is recording.
8. **A call leaves a record, never audio.**

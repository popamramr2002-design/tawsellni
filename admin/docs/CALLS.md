# Calls: a masked call between the parties on an order

Decided 25 Dec 2026. **Not built.** Recorded here because it is the thing his
sentence «يفضل ان تترك مفتوحة لحين انتهاء المكالمة» was actually about — it was
answered as if it were a voice-note length, and it was not.

## The rule he set

**A call runs until somebody hangs up.** No two-minute cut, no timer that ends
it. That is the whole instruction.

## The call is free, over the internet — not a proxy number

«والمكالمة عايزها مجانية» (25 Dec, final). **There is no telephony provider, no
per-minute cost, and no phone number involved at all.** The transport behind the
seam is **WebRTC with a small relay server**.

**That makes the privacy stronger, not weaker:** with a proxy number the two
parties still exchange a number, a temporary one; with an internet call there is
no number to exchange at all. That is the best argument for the choice he made.

**The honest cost line, which must not be lost:** a relay is **not literally
free** — it is a small **fixed monthly cost** (a few dollars), not per minute.
**He said «مجانية» meaning no per-minute charge, and he should be told the fixed
number before anything is opened.** This note must never imply there is no bill
at all.

## What follows from it

- **Cost does not depend on call length**, so there is no argument for a timer
  at all. **The only lever is the relay's fixed monthly price**, and if that ever
  matters the answer is a different relay, never cutting somebody off.
- **The screen still shows the elapsed time and makes ending the call obvious.**
  An open-ended call with no visible duration is how somebody leaves a line open
  for an hour by accident and finds out from the invoice.
- **The callee sees who is calling and can decline.** A masked call that just
  rings is a phone call; a masked call that shows «كابتن — طلب 4f2a91» is a
  product. The number stays hidden on both sides — the same privacy argument as
  the order chat: the call exists so nobody has to hand over a number.

## Why it belongs beside the chat

The chat and the call answer the same need — «فين الأكل» — and the same rule
keeps them safe: **the parties on the order can reach each other, and nobody
else can.** A call is the chat with voices and no record; the chat is the call
with a record. Both exist because not every cook types, and not every customer
reads.

## The record: the fact, never the content

**A call leaves a record on the order** — who called whom, when, and how long.
The chat is «مسجل فى الرحلة»; **a call that vanishes is the same event with the
evidence removed**, and the first dispute where somebody says «كلمتك ومردتش» is
the moment it matters.

**No audio, and no column for audio.** A recorded phone call between a customer
and a captain is a different product with different obligations. If he ever
wants it, that is his explicit decision, not something that arrives with a
migration.

## The seam, and why it is still a stub

There is no provider to buy — the call is WebRTC over a relay — but the relay
still costs money, so **nothing is opened or paid without his approval**. Until
then the seam answers «الخدمة مش مفعّلة». The seam is:

```sql
public.start_masked_call(p_order_kind, p_order_id, p_callee) returns jsonb
```

It checks that both people are parties of that order, that the order is live,
writes the attempt to `call_records`, and answers:

```json
{ "ok": false, "error": "provider_not_configured", "message": "الخدمة مش مفعّلة" }
```

**When a provider is chosen, only that body changes.** The screen, the record
and the permission check are done.

**The honest state to hold: the call is designed, the record is defined, the
seam exists, and what is missing is a small fixed hosting cost he has to approve
— not code and not a per-minute bill.**

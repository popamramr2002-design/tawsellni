# Calls: a masked call between the parties on an order

Decided 25 Dec 2026. **Not built.** Recorded here because it is the thing his
sentence «يفضل ان تترك مفتوحة لحين انتهاء المكالمة» was actually about — it was
answered as if it were a voice-note length, and it was not.

## The rule he set

**A call runs until somebody hangs up.** No two-minute cut, no timer that ends
it. That is the whole instruction.

## Zero cost to start

«انا مش عايز تكلفة فى الاول» (25 Dec, final). So the call costs nothing to start
and nothing new is opened:

- **Signalling on Supabase** — which he already pays for. No new service.
- **STUN free** (the standard public ones) — that alone completes most calls.
- **TURN on a free tier** with a monthly cap, for the calls a carrier network
  forces through a relay.
- Transport is **WebRTC**. No telephony provider, no per-minute cost, **and no
  phone number anywhere in the path**.

**That makes the privacy stronger, not weaker:** with a proxy number the two
parties still exchange a number, a temporary one; with an internet call there is
no number to exchange at all. That is the best argument for the choice he made.

### The engineering fact that must not be discovered later

**Egyptian carrier networks frequently block direct peer-to-peer connections, so
a large share of calls will fall to TURN — not a small tail.** A free tier is
enough to start and to test, **and will not be enough at volume.**

**And when it runs out, calls start failing rather than degrading.** That is the
worst possible failure for a feature whose whole job is «أنا واقف بره ومش لاقي
المكان»: not slow, not choppy — silent, for everybody at once.

**So the note carries a threshold, not a promise:**

> صفر تكلفة للبداية والاختبار، وقرار التكلفة يتأجل لحد ما يبقى فيه استخدام حقيقي.

**And one metric to watch: the relayed-call share, not the total number of
calls.** Total calls say how popular the feature is; the relayed share says when
the free tier is about to run out. Whoever owns this watches the second number.

## What follows from it

- **Cost does not depend on call length**, so there is no argument for a timer
  at all — and at the start it does not depend on anything, because the start is
  free. **The only future lever is the relay's tier**, never cutting somebody
  off.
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
seam exists, and it costs nothing to start.** What is deferred is the decision
about paying for TURN volume — and the signal that it is time is the
**relayed-call share**, not the invoice.

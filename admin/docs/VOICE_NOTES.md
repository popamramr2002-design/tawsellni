# Voice notes in the chat

Decided 25 Dec 2026. Applies to **both** conversations: support (person ↔ admin)
and order chat (the parties on an order).

His ask: «هل هناك امكانية لارسال رسائل صوتية داخل الشات».

**His later «يفضل ان تترك مفتوحة لحين انتهاء المكالمة» was about a CALL, not a
voice note** — see `CALLS.md`. The five-minute cap below belongs to the voice
note and stays; the call has no timer at all.

## Why it is necessary, not pleasant

**The cook is a woman cooking at home, and not every one of them is comfortable
typing on a phone.** A voice note lets her hear «مش عايزة بصل» and answer in her
own voice. The product already favours voice elsewhere for the same reason.

## A message kind, never a separate feature

- `support_messages` and `order_messages` carry `kind` (`text` | `voice`),
  `media_path`, `duration_seconds`. **The RLS is unchanged**: a voice note is a
  row in the same table with the same `from_user` / `to_user` / order, so it is
  exactly as private as a text — the cook still cannot see a pair she is not in.
- A text row needs words, a voice row needs a file; neither can be empty.

## The file

- Bucket `chat-voice`: **private**, 5 MB, audio types only. **No update and no
  delete policy** — a recording of somebody is not something a client can
  overwrite or erase.
- Playback is a **signed URL minted when somebody presses play**, valid five
  minutes. An audio file in a public bucket is a recording of a customer that
  anyone with the link can play, and that is the whole reason the bucket is
  private.
- **The path carries the audience**: `support/<user_id>/…` or
  `order/<kind>/<order_id>/…`. The storage policy answers with the same party
  check the message policy uses, and a trigger refuses a row whose path does not
  start with its own conversation prefix — so a message can never point at
  somebody else's recording.

## The length: two minutes, and it is a network decision

**The cap is two minutes** — «الرسالة الصوتية ممكن تكون اقل» (25 Dec, final; it
was five minutes for a few hours and that number is superseded). A long recording on a weak connection
takes time to upload and fails halfway, and **a message that never arrives is
worse than one never sent**. Two minutes is more than anyone says into a
delivery chat.

**It is a network decision, not a conversation decision:** the cap exists
because a long recording on a weak connection fails on upload. If he ever wants
longer, the answer is to raise the number, not to change how the chat works.
Raising it later invalidates nothing; lowering it only refuses new recordings
past the new ceiling.

**On `main` today the constraint says 300.** It needs a file numbered **above
`20270179`** to bring it to 120 — never an edit to the shipped file.

### What must be true at the limit

- **The person is told before they reach it.** A visible timer that turns amber
  near the end, not a recording that stops with no explanation.
- **When it stops, the recording is kept and can be sent.** A recording is never
  discarded because it ran one second long. Losing two minutes of a woman
  explaining an order is how somebody stops using voice for good.

## Two rules for the recorder

1. **The recording never leaves the phone before send.** A cancelled recording
   is deleted locally, never uploaded and hidden.
2. **The person can always tell it is recording** — a clear indicator and a way
   out. A chat that records by accident is the one defect in this product that
   would be unforgivable.

## Status

- **Built:** the schema, the constraints, the trigger, the storage rule, and
  playback in the panel. Not one line of this SQL has run yet — see the
  migrations note in the handoff.
- **Not built:** the recorder in the app, the app's voice message model and
  screen, and the amber timer. Those need a real device to be honest about.

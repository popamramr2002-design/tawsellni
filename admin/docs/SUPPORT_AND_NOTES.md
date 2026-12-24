# Support conversations and admin notes

Decided 25 Dec 2026, after his message: «عادة المندوب والعميل بيقيموا بعد انتهاء الخدمة ولكن عند حدوث نزاع او الكابتن العى رحلات كتير يسمح للادمن كتابة ملاحظات … واريد ان يكون هناك اتصال بين العميل والادمن كشات للدعم بخصوص الرحلة وايضا المندوب», then «شات عام … اى شخص داخل البرنامج عميل او راكب او كابتن او مندوب او طباخة».

## The two things, and why they are two things

**Notes are the admin's own record of a person.** They are internal, never
shown to the person, and they accumulate on the account: «ألغى ٤ رحلات في
أسبوع», «نزاع مفتوح على شحنة». A note written while looking at an order keeps a
reference to that order, so it appears both on the person and on the order it
came from. It is still one note on one person, not a copy per order.

**Ratings are not notes.** `ratings` stays the customer↔captain record written
after the service ends. A note never becomes a rating and a rating never
becomes a note.

**One support conversation per person, not per order.** This was the design
decision his answer settled. Two chats about the same subject — one hanging off
the order, one off the person — is how a thread gets lost and how somebody gets
asked the same question twice. So:

- `support_threads` has `unique (user_id)`: one row per account, for every role
  (customer, captain, delivery agent, cook).
- `support_messages` may carry `order_kind` + `order_id`. That is a reference
  inside the single conversation, rendered as «بخصوص شحنة 3f9c1a2b».
- The order detail is a view onto the person: notes on each side of the order,
  the state of that person's conversation, and links through to the person page
  and the conversation.

The in-trip rider↔captain chat (`public.messages`) is a different thing and is
untouched: that is two parties talking to each other during a ride. Support is
the person talking to the admin.

## Where it lives

| Piece | Where |
| --- | --- |
| Tables, RLS, trigger, queue view | `supabase/migrations/20270176_support_threads_and_person_notes.sql` |
| The conversation component (panel) | `admin/components/support-thread.tsx` |
| The order detail block (panel) | `admin/components/order-support.tsx` |
| The queue page (panel) | `admin/app/support/page.tsx` → `/support` |
| Person page conversation | `admin/components/users-view.tsx` (deep link `/users?user=<id>`) |
| The person's screen (app) | `lib/features/support/presentation/support_chat_screen.dart` → `/support/chat` |

## Rules the implementation follows

- **The queue beats a search box.** `/support` opens on «محتاج رد» — every
  conversation with an unanswered message from the person, newest first. An
  unanswered conversation is the thing that goes stale.
- **A reply reaches the person.** An admin message queues a row in
  `notifications` («رد من دعم عمهم») through a trigger, so the person sees it
  without sitting on the thread.
- **A failed send never loses the text.** Panel and app both keep the typed text
  in the box and say the message did not go.
- **The person needs no order number.** `/support/chat` in the app opens the
  conversation directly; the support screen has «محادثة مع الدعم» at the top.
- **Admins read everything; a person reads only their own thread.** RLS:
  `is_admin()` or `user_id = auth.uid()`.

## Not built yet

- Push notification for an admin reply (it queues in-app only).
- Attachments inside a support message.
- Closing a conversation (`status = 'closed'` exists; no UI).
- Opening the support conversation from an order *in the app* with the order
  reference prefilled (`SupportChatScreen(orderKind:, orderId:)` already accepts
  it; no entry point is wired yet).

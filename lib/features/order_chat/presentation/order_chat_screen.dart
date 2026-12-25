import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/order_chat_models.dart';
import '../providers/order_chat_providers.dart';

/// `/order-chat/:kind/:id`, the conversation between the parties on one order.
///
/// The rules are not here. `20270178_order_chat.sql` decides who may read a
/// pair and who may write, and refuses a message whose `sender_role` does not
/// match the sender's role on the order. This screen shows what came back and
/// offers an input box only while the order is live.
///
/// One order can hold more than one conversation: the customer talks to the
/// cook and to the courier, and the cook never sees what the customer and the
/// courier say to each other. So the screen is a thread per counterpart, with
/// a row of names when there is more than one.
class OrderChatScreen extends ConsumerStatefulWidget {
  const OrderChatScreen({
    super.key,
    required this.kind,
    required this.orderId,
    this.reference,
  });

  /// Builds the screen from raw route parameters, so a URL with a kind the app
  /// does not know says so instead of opening an empty conversation.
  static Widget fromRoute({required String? kind, required String? id}) {
    final OrderChatKind? parsed = OrderChatKind.fromDb(kind);
    if (parsed == null || id == null || id.isEmpty) {
      return const _UnknownConversation();
    }
    return OrderChatScreen(kind: parsed, orderId: id);
  }

  static const String screenKey = 'order-chat-screen';

  final OrderChatKind kind;
  final String orderId;

  /// The order's reference (`K-0008`) when the screen that opened it has one.
  /// Shown under the title so the conversation is recognisably the order the
  /// person was looking at, not a thread floating on its own.
  final String? reference;

  @override
  ConsumerState<OrderChatScreen> createState() => _OrderChatScreenState();
}

class _OrderChatScreenState extends ConsumerState<OrderChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();

  int _selected = 0;
  int _lastCount = -1;
  bool _sending = false;

  /// The last message id already marked read, per counterpart. Marking read on
  /// every rebuild would be a write per frame.
  final Set<String> _marked = <String>{};

  OrderChatOrder get _key => OrderChatOrder(kind: widget.kind, orderId: widget.orderId);

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<OrderChatThread>> async = ref.watch(orderChatThreadsProvider(_key));
    final bool open = ref.watch(orderChatOpenProvider(_key)).valueOrNull ?? true;
    final OrderChatRole? myRole = ref.watch(orderChatMyRoleProvider(_key));
    final List<OrderChatThread>? loaded = async.valueOrNull;

    // One counterpart, named in the title. With a single thread there is no
    // picker to say who this is, and a conversation with an unnamed stranger
    // is worse than no title at all.
    final String title = loaded != null && loaded.length == 1
        ? context.l10n.t('orderChatWith', <String, Object?>{
            'name': _partyLabel(context, loaded.first.party),
          })
        : context.l10n.t('orderChatTitle');

    return Scaffold(
      key: const ValueKey<String>(OrderChatScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title, style: AppTextStyles.h4(AppColors.textPrimary)),
            if ((widget.reference ?? '').trim().isNotEmpty)
              Text(
                widget.reference!.trim(),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
          ],
        ),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('order-chat-support'),
            tooltip: context.l10n.t('orderChatSupport'),
            onPressed: () => context.push(AppRoutes.supportChat),
            icon: const Icon(Icons.support_agent_rounded, size: 21),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 5, height: 46),
          error: (Object error, _) => ErrorState(
            message: context.l10n.t('orderChatLoadFailed'),
            onRetry: () => ref.invalidate(orderChatThreadsProvider(_key)),
          ),
          data: (List<OrderChatThread> threads) {
            if (threads.isEmpty) {
              return EmptyState(
                title: context.l10n.t('orderChatEmptyTitle'),
                message: context.l10n.t('orderChatNoParty'),
                icon: Icons.forum_outlined,
              );
            }
            final int index = _selected.clamp(0, threads.length - 1);
            final OrderChatThread thread = threads[index];
            _markRead(thread);

            if (thread.messages.length != _lastCount) {
              _lastCount = thread.messages.length;
              WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
            }

            return Column(
              children: <Widget>[
                if (threads.length > 1) _threadPicker(threads, index),
                Expanded(child: _messages(thread)),
                if (!open)
                  _closedBanner()
                else if (thread.canReply)
                  _Composer(
                    controller: _controller,
                    sending: _sending,
                    onSend: () => _send(thread, myRole),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The counterparts on this order. A chip row rather than tabs: two names
  /// fit on a phone, and a chip row scrolls instead of squeezing when a third
  /// party appears (customer, cook, courier on one food order).
  Widget _threadPicker(List<OrderChatThread> threads, int index) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16, vertical: AppSpacing.s8),
        itemCount: threads.length,
        separatorBuilder: (_, __) => AppSpacing.w8,
        itemBuilder: (BuildContext context, int i) {
          final bool active = i == index;
          final int unread = threads[i].unreadFor(ref.watch(orderChatMyIdProvider));
          return ChoiceChip(
            key: ValueKey<String>('order-chat-thread-$i'),
            selected: active,
            onSelected: (_) => setState(() {
              _selected = i;
              _lastCount = -1;
            }),
            label: Text(
              unread > 0
                  ? '${_partyLabel(context, threads[i].party)} ($unread)'
                  : _partyLabel(context, threads[i].party),
              style: AppTextStyles.caption11(active ? Colors.white : AppColors.textPrimary),
            ),
            selectedColor: AppColors.primary,
            backgroundColor: AppColors.surface,
            side: BorderSide(color: active ? AppColors.primary : AppColors.border),
            showCheckmark: false,
          );
        },
      ),
    );
  }

  Widget _messages(OrderChatThread thread) {
    if (thread.messages.isEmpty) {
      return EmptyState(
        title: context.l10n.t('orderChatEmptyTitle'),
        message: context.l10n.t('orderChatEmptyBody'),
        icon: Icons.chat_bubble_outline_rounded,
      );
    }
    final String? myId = ref.watch(orderChatMyIdProvider);
    return ListView.builder(
      key: const ValueKey<String>('order-chat-list'),
      controller: _scroll,
      padding: AppSpacing.page,
      itemCount: thread.messages.length,
      itemBuilder: (BuildContext context, int index) {
        final OrderChatMessage message = thread.messages[index];
        return _Bubble(
          key: ValueKey<String>('order-chat-bubble-${message.id}'),
          message: message,
          mine: message.isMine(myId),
          speaker: message.role == OrderChatRole.support
              ? context.l10n.t('orderChatRoleSupport')
              : _partyLabel(context, thread.party),
        );
      },
    );
  }

  Widget _closedBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.s12),
      color: AppColors.surfaceMuted,
      child: Text(
        context.l10n.t('orderChatClosed'),
        key: const ValueKey<String>('order-chat-closed'),
        style: AppTextStyles.caption11(AppColors.textSecondary),
      ),
    );
  }

  /// Marks the selected thread read, once per new message from the other side.
  void _markRead(OrderChatThread thread) {
    final String? myId = ref.watch(orderChatMyIdProvider);
    if (!thread.canReply || myId == null) return;
    final OrderChatMessage? last = thread.last;
    if (last == null || last.toUser != myId || last.readAt != null) return;
    final String stamp = '${thread.party.userId}:${last.id}';
    if (!_marked.add(stamp)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(orderChatRepositoryProvider).markRead(
            kind: widget.kind,
            orderId: widget.orderId,
            peerId: thread.party.userId,
          );
    });
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _send(OrderChatThread thread, OrderChatRole? myRole) async {
    final String text = _controller.text.trim();
    if (text.isEmpty || _sending || myRole == null) return;
    setState(() => _sending = true);
    try {
      await ref.read(orderChatRepositoryProvider).send(
            kind: widget.kind,
            orderId: widget.orderId,
            toUserId: thread.party.userId,
            role: myRole,
            body: text,
          );
      _controller.clear();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.t('orderChatSendFailed'))),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

/// What to call one party on screen.
///
/// The server sends a name when the row has one. When it does not, the Arabic
/// noun for the role comes from the ARB, not from the model: the same word
/// written in two places is the word that drifts.
String _partyLabel(BuildContext context, OrderChatParty party) {
  final String name = party.displayName;
  if (name.isNotEmpty) return name;
  return context.l10n.t(switch (party.role) {
    OrderChatRole.cook => 'orderChatRoleCook',
    OrderChatRole.courier => 'orderChatRoleCourier',
    OrderChatRole.support => 'orderChatRoleSupport',
    OrderChatRole.customer => 'orderChatRoleCustomer',
  });
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.message,
    required this.mine,
    required this.speaker,
  });

  final OrderChatMessage message;
  final bool mine;
  final String speaker;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.s8),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12,
          vertical: AppSpacing.s8,
        ),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.76),
        decoration: BoxDecoration(
          color: mine ? AppColors.primary : AppColors.surface,
          borderRadius: AppRadius.lgAll,
          border: Border.all(color: mine ? AppColors.primary : AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // Who said it, on the other side's bubbles only: on my own it is
            // always me, and a label repeating that is noise.
            if (!mine) ...<Widget>[
              Text(
                speaker,
                style: AppTextStyles.micro9(AppColors.textTertiary),
              ),
              const SizedBox(height: AppSpacing.s2),
            ],
            if (message.isVoice)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.graphic_eq_rounded,
                    size: 16,
                    color: mine ? Colors.white : AppColors.primary,
                  ),
                  AppSpacing.w4,
                  Flexible(
                    child: Text(
                      context.l10n.t('orderChatVoice', <String, Object?>{
                        'seconds': message.durationSeconds ?? 0,
                      }),
                      style: AppTextStyles.body13(mine ? Colors.white : AppColors.textPrimary),
                    ),
                  ),
                ],
              )
            else
              Text(
                message.body,
                style: AppTextStyles.body13(mine ? Colors.white : AppColors.textPrimary),
              ),
            const SizedBox(height: AppSpacing.s2),
            Text(
              _time(message.createdAt),
              style: AppTextStyles.micro9(
                mine ? Colors.white.withValues(alpha: 0.75) : AppColors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: AppTextField(
              fieldKey: const ValueKey<String>('order-chat-input'),
              controller: controller,
              hint: context.l10n.t('orderChatHint'),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
            ),
          ),
          AppSpacing.w8,
          Semantics(
            button: true,
            label: context.l10n.t('send'),
            child: IconButton.filled(
              key: const ValueKey<String>('order-chat-send'),
              onPressed: sending ? null : onSend,
              icon: sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 19),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnknownConversation extends StatelessWidget {
  const _UnknownConversation();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('orderChatTitle')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: EmptyState(
          title: context.l10n.t('orderChatEmptyTitle'),
          message: context.l10n.t('orderChatNoParty'),
          icon: Icons.forum_outlined,
        ),
      ),
    );
  }
}

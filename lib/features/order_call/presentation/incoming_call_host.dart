import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../order_chat/domain/order_chat_models.dart';
import '../../order_chat/providers/order_chat_providers.dart';
import '../domain/order_call_models.dart';
import '../providers/order_call_providers.dart';
import 'order_call_screen.dart';

/// Shows a ringing call wherever the person happens to be.
///
/// It sits above the router rather than inside a screen, because a call does not
/// wait for somebody to open the right order. Answering opens the call screen in
/// its incoming form; declining records the refusal on the server, which is the
/// only way the caller learns the other side said no rather than nobody being
/// there.
class IncomingCallHost extends ConsumerStatefulWidget {
  const IncomingCallHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<IncomingCallHost> createState() => _IncomingCallHostState();
}

class _IncomingCallHostState extends ConsumerState<IncomingCallHost> {
  /// Calls already dealt with on this device, so a decline does not flash back
  /// while the server row catches up.
  final Set<String> _dismissed = <String>{};

  @override
  Widget build(BuildContext context) {
    final OrderCall? call = ref.watch(orderCallIncomingGlobalProvider).valueOrNull;
    final String? myId = ref.watch(orderChatMyIdProvider);
    final bool show = call != null && call.isMine(myId) && !_dismissed.contains(call.id);

    return Stack(
      children: <Widget>[
        widget.child,
        if (show)
          PositionedDirectional(
            top: 0,
            start: 0,
            end: 0,
            child: SafeArea(
              bottom: false,
              child: _IncomingCard(
                onAnswer: () => _answer(call),
                onDecline: () => _decline(call),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _answer(OrderCall call) async {
    final OrderChatOrder key = OrderChatOrder(kind: call.kind, orderId: call.orderId);
    final List<OrderChatParty> parties =
        ref.read(orderChatPartiesProvider(key)).valueOrNull ?? const <OrderChatParty>[];
    String name = '';
    for (final OrderChatParty party in parties) {
      if (party.userId == call.callerId) {
        name = party.name.trim();
        break;
      }
    }
    setState(() => _dismissed.add(call.id));
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderCallScreen(
          kind: call.kind,
          orderId: call.orderId,
          peerId: call.callerId ?? '',
          peerName: name.isEmpty ? context.l10n.t('callUnknownCaller') : name,
          callId: call.id,
        ),
      ),
    );
  }

  Future<void> _decline(OrderCall call) async {
    setState(() => _dismissed.add(call.id));
    await ref.read(orderCallRepositoryProvider).end(call.id, status: 'declined');
  }
}

class _IncomingCard extends StatelessWidget {
  const _IncomingCard({required this.onAnswer, required this.onDecline});

  final VoidCallback onAnswer;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('incoming-call-card'),
      margin: const EdgeInsets.all(AppSpacing.s12),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.lgAll,
        border: Border.all(color: AppColors.primary),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.phone_in_talk_rounded, color: AppColors.primary, size: 22),
          AppSpacing.w8,
          Expanded(
            child: Text(
              context.l10n.t('callIncoming'),
              style: AppTextStyles.body13Strong(AppColors.textPrimary),
            ),
          ),
          IconButton.filledTonal(
            key: const ValueKey<String>('incoming-call-decline'),
            tooltip: context.l10n.t('callDecline'),
            onPressed: onDecline,
            icon: const Icon(Icons.call_end_rounded, size: 18),
          ),
          AppSpacing.w8,
          IconButton.filled(
            key: const ValueKey<String>('incoming-call-answer'),
            tooltip: context.l10n.t('callAnswer'),
            onPressed: onAnswer,
            icon: const Icon(Icons.call_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

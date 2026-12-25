import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../order_chat/domain/order_chat_models.dart';
import '../../order_chat/providers/order_chat_providers.dart';
import 'order_call_screen.dart';

/// One button that calls the other side of an order, wherever it is placed.
///
/// It exists so the eight places that used to dial a real number can all say
/// the same thing and behave the same way. The number is not here and never was
/// the point: what a call needs is the person, and the parties function already
/// answers who the other side of this order is.
///
/// The button is disabled, not hidden, while the parties are unknown: a button
/// that appears a second after the screen settles looks like a bug.
class OrderCallButton extends ConsumerWidget {
  const OrderCallButton({
    super.key,
    required this.kind,
    required this.orderId,
    required this.peerRole,
    this.reference,
    this.filled = true,
    this.iconOnly = false,
  });

  final OrderChatKind kind;
  final String orderId;

  /// Who to call on this order: the cook, the courier, or the customer.
  final OrderChatRole peerRole;
  final String? reference;

  /// Filled for the primary action on a card, outlined for a secondary one.
  final bool filled;

  /// An icon button for a row that has no space for a label.
  final bool iconOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final OrderChatOrder key = OrderChatOrder(kind: kind, orderId: orderId);
    final List<OrderChatParty>? parties = ref.watch(orderChatPartiesProvider(key)).valueOrNull;
    OrderChatParty? peer;
    for (final OrderChatParty party in parties ?? const <OrderChatParty>[]) {
      if (party.role == peerRole) {
        peer = party;
        break;
      }
    }

    void open() {
      final OrderChatParty? target = peer;
      if (target == null) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OrderCallScreen(
            kind: kind,
            orderId: orderId,
            peerId: target.userId,
            peerName: target.name.trim().isEmpty
                ? context.l10n.t(_roleKey(target.role))
                : target.name.trim(),
            reference: reference,
          ),
        ),
      );
    }

    final Key buttonKey =
        ValueKey<String>('order-call-${kind.db}-$orderId-${peerRole.db}');
    final String label = context.l10n.t('callStart');

    if (iconOnly) {
      return IconButton.filledTonal(
        key: buttonKey,
        tooltip: label,
        onPressed: peer == null ? null : open,
        icon: const Icon(Icons.call_rounded, size: 18),
      );
    }
    // `minimumSize` is set explicitly: the app's button theme asks for an
    // infinite minimum width, which is right for a full-width primary action
    // and wrong for a button that sits in a row beside text. Without this the
    // layout asserts the moment the button lands in a Row.
    final ButtonStyle style = ButtonStyle(
      minimumSize: WidgetStateProperty.all(const Size(0, 44)),
    );
    return filled
        ? FilledButton.icon(
            key: buttonKey,
            style: style,
            onPressed: peer == null ? null : open,
            icon: const Icon(Icons.call_rounded, size: 18),
            label: Text(label),
          )
        : OutlinedButton.icon(
            key: buttonKey,
            style: style,
            onPressed: peer == null ? null : open,
            icon: const Icon(Icons.call_rounded, size: 18),
            label: Text(label),
          );
  }

  String _roleKey(OrderChatRole role) => switch (role) {
        OrderChatRole.cook => 'orderChatRoleCook',
        OrderChatRole.courier => 'orderChatRoleCourier',
        OrderChatRole.support => 'orderChatRoleSupport',
        OrderChatRole.customer => 'orderChatRoleCustomer',
      };
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/environment.dart';
import '../../../core/network/bounded_read.dart';
import '../../../core/network/supabase_providers.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../data/demo_order_chat_repository.dart';
import '../data/order_chat_repository.dart';
import '../data/supabase_order_chat_repository.dart';
import '../domain/order_chat_models.dart';

/// Which conversation: one order, of one kind.
///
/// A class rather than a pair of arguments because a family needs one key with
/// value equality, and `(kind, id)` as a string would make two different orders
/// with the same id in different tables collide.
class OrderChatOrder {
  const OrderChatOrder({required this.kind, required this.orderId});

  final OrderChatKind kind;
  final String orderId;

  @override
  bool operator ==(Object other) =>
      other is OrderChatOrder && other.kind == kind && other.orderId == orderId;

  @override
  int get hashCode => Object.hash(kind, orderId);

  @override
  String toString() => 'OrderChatOrder(${kind.db}, $orderId)';
}

/// Demo when there is no project (or `DEMO_MODE`), Supabase otherwise — the
/// same switch the kitchen and grocery flows make.
final Provider<OrderChatRepository> orderChatRepositoryProvider =
    Provider<OrderChatRepository>((Ref ref) {
  final client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(currentUserProvider)?.id;
  if (!EnvironmentConfig.useBackend || client == null || ref.watch(demoModeProvider)) {
    return DemoOrderChatRepository(userId: userId ?? 'demo-me');
  }
  return SupabaseOrderChatRepository(client: client, userId: userId);
});

/// The signed-in person's id, which is how a message knows it is mine.
final Provider<String?> orderChatMyIdProvider =
    Provider<String?>((Ref ref) => ref.watch(currentUserProvider)?.id);

/// Who is on the order. Empty means "not a party, or no answer" and the screen
/// says so instead of showing a thread with nobody in it.
final FutureProviderFamily<List<OrderChatParty>, OrderChatOrder> orderChatPartiesProvider =
    FutureProvider.family<List<OrderChatParty>, OrderChatOrder>(
  (Ref ref, OrderChatOrder key) => boundedRead(
    ref.watch(orderChatRepositoryProvider).parties(key.kind, key.orderId),
    operation: 'order_chat_parties',
  ),
);

/// Every message on the order the caller may read, live.
final StreamProviderFamily<List<OrderChatMessage>, OrderChatOrder> orderChatMessagesProvider =
    StreamProvider.family<List<OrderChatMessage>, OrderChatOrder>(
  (Ref ref, OrderChatOrder key) =>
      ref.watch(orderChatRepositoryProvider).watchMessages(key.kind, key.orderId),
);

/// Whether the parties may still write on this order. Read is never gated by
/// it: a finished order keeps its conversation.
final FutureProviderFamily<bool, OrderChatOrder> orderChatOpenProvider =
    FutureProvider.family<bool, OrderChatOrder>(
  (Ref ref, OrderChatOrder key) =>
      ref.watch(orderChatRepositoryProvider).isOpen(key.kind, key.orderId),
);

/// What the signed-in person is on this order, which is the role the database
/// re-checks when a message is written. Null means the parties list has not
/// arrived yet, or the caller is the admin rather than a party.
final ProviderFamily<OrderChatRole?, OrderChatOrder> orderChatMyRoleProvider =
    Provider.family<OrderChatRole?, OrderChatOrder>((Ref ref, OrderChatOrder key) {
  final List<OrderChatParty>? parties = ref.watch(orderChatPartiesProvider(key)).valueOrNull;
  final String? myId = ref.watch(orderChatMyIdProvider);
  if (parties == null || myId == null) return null;
  for (final OrderChatParty party in parties) {
    if (party.userId == myId) return party.role;
  }
  return null;
});

/// The order's messages grouped into one thread per counterpart.
///
/// Grouping happens here rather than in the database because the privacy rule
/// is already applied on read: what arrives is exactly the pairs this person is
/// in. Splitting it is presentation, and it keeps the send path free of a
/// second query.
final ProviderFamily<AsyncValue<List<OrderChatThread>>, OrderChatOrder> orderChatThreadsProvider =
    Provider.family<AsyncValue<List<OrderChatThread>>, OrderChatOrder>(
  (Ref ref, OrderChatOrder key) {
    final AsyncValue<List<OrderChatParty>> parties = ref.watch(orderChatPartiesProvider(key));
    final AsyncValue<List<OrderChatMessage>> messages = ref.watch(orderChatMessagesProvider(key));
    final String? myId = ref.watch(orderChatMyIdProvider);

    if (parties.hasError) {
      return AsyncValue<List<OrderChatThread>>.error(parties.error!, parties.stackTrace!);
    }
    if (messages.hasError) {
      return AsyncValue<List<OrderChatThread>>.error(messages.error!, messages.stackTrace!);
    }
    if (parties.isLoading || messages.isLoading) {
      return const AsyncValue<List<OrderChatThread>>.loading();
    }

    final List<OrderChatParty> all = parties.valueOrNull ?? const <OrderChatParty>[];
    final List<OrderChatMessage> said = messages.valueOrNull ?? const <OrderChatMessage>[];
    final List<OrderChatThread> threads = <OrderChatThread>[];
    for (final OrderChatParty party in all) {
      if (party.userId == myId) continue;
      final List<OrderChatMessage> pair = <OrderChatMessage>[
        for (final OrderChatMessage m in said)
          if ((m.fromUser == party.userId && m.toUser == myId) ||
              (m.fromUser == myId && m.toUser == party.userId))
            m,
      ];
      threads.add(OrderChatThread(party: party, messages: pair));
    }

    // The admin writes to one party at a time and never as one of them, so his
    // rows match no pair above. They are collected into their own thread
    // instead of being dropped: a message from support that nobody can see is
    // worse than no support at all.
    final List<OrderChatMessage> support = <OrderChatMessage>[
      for (final OrderChatMessage m in said)
        if (m.role == OrderChatRole.support && (m.toUser == myId || m.fromUser == myId)) m,
    ];
    if (support.isNotEmpty) {
      threads.add(
        OrderChatThread(
          // No name: the screen names a support thread from the ARB
          // (`orderChatRoleSupport`), so the word is written once.
          party: const OrderChatParty(
            userId: '',
            role: OrderChatRole.support,
            name: '',
          ),
          messages: support,
        ),
      );
    }
    return AsyncValue<List<OrderChatThread>>.data(threads);
  },
);

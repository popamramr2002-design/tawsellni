import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/demo_handyman_repository.dart';
import '../data/handyman_repository.dart';
import '../domain/entities/handyman_models.dart';

/// Where the صنايعي screens read and write.
///
/// The demo repository is the only implementation until the handyman tables
/// exist, so this provider is the single line that changes when they do: swap
/// the returned class for a Supabase one and every screen follows.
final Provider<HandymanRepository> handymanRepositoryProvider =
    Provider<HandymanRepository>((ref) => DemoHandymanRepository.instance);

final FutureProvider<List<HandymanTrade>> handymanTradesProvider =
    FutureProvider<List<HandymanTrade>>(
  (ref) => ref.watch(handymanRepositoryProvider).trades(),
);

/// The trade the customer is browsing, `null` for every trade.
final StateProvider<String?> handymanTradeProvider =
    StateProvider<String?>((ref) => null);

final FutureProviderFamily<List<Handyman>, String?> handymenProvider =
    FutureProvider.family<List<Handyman>, String?>(
  (ref, String? tradeId) =>
      ref.watch(handymanRepositoryProvider).handymen(tradeId: tradeId),
);

final FutureProviderFamily<Handyman?, String> handymanProvider =
    FutureProvider.family<Handyman?, String>(
  (ref, String id) => ref.watch(handymanRepositoryProvider).handyman(id),
);

/// The signed-in handyman's own profile, for `/handyman/provider`.
final FutureProvider<Handyman?> handymanProfileProvider =
    FutureProvider<Handyman?>(
  (ref) => ref.watch(handymanRepositoryProvider).myProfile(),
);

/// The requests waiting for him, newest first.
final FutureProvider<List<HandymanJobRequest>> handymanRequestsProvider =
    FutureProvider<List<HandymanJobRequest>>(
  (ref) => ref.watch(handymanRepositoryProvider).incomingRequests(),
);

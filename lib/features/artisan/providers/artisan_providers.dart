import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/presentation/providers/auth_controller.dart';
import '../data/artisan_repository.dart';
import '../data/supabase_artisan_repository.dart';
import '../domain/entities/artisan_models.dart';

/// Where the صنايعي customer screens read and write.
final Provider<ArtisanRepository> artisanRepositoryProvider =
    Provider<ArtisanRepository>((ref) {
  final String userId = ref.watch(currentUserProvider)?.id ?? '';
  return SupabaseArtisanRepository(
    client: Supabase.instance.client,
    userId: userId,
  );
});

/// The signed-in customer's own requests, each with the answers on it.
final StreamProvider<List<ArtisanRequest>> myArtisanRequestsProvider =
    StreamProvider<List<ArtisanRequest>>(
  (ref) => ref.watch(artisanRepositoryProvider).watchMyRequests(),
);

/// The jobs a craftsman can answer.
final StreamProvider<List<ArtisanRequest>> openArtisanRequestsProvider =
    StreamProvider<List<ArtisanRequest>>(
  (ref) => ref.watch(artisanRepositoryProvider).watchOpenRequests(),
);

/// One request's answers, for the board: his own price is marked on the card.
final ProviderFamily<List<ArtisanQuote>, String> artisanQuotesForProvider =
    Provider.family<List<ArtisanQuote>, String>((ref, String requestId) {
  final List<ArtisanRequest> open =
      ref.watch(openArtisanRequestsProvider).valueOrNull ?? const <ArtisanRequest>[];
  for (final ArtisanRequest request in open) {
    if (request.id == requestId) return request.quotes;
  }
  return const <ArtisanQuote>[];
});

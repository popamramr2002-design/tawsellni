import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

/// Null when the app runs in demo mode (no Supabase credentials configured).
final Provider<SupabaseClient?> supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  if (!AppConfig.hasSupabase) return null;
  return Supabase.instance.client;
});

final Provider<bool> demoModeProvider = Provider<bool>((ref) => AppConfig.demoMode);

/// Exposes the signed-in Supabase user id, refreshed on auth events.
final StreamProvider<AuthState> authEventsProvider = StreamProvider<AuthState>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null) return const Stream<AuthState>.empty();
  return client.auth.onAuthStateChange;
});

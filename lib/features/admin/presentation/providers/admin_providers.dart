import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../data/admin_repository.dart';
import '../../domain/entities/admin_models.dart';

final adminRepositoryProvider = Provider<AdminRepository?>((ref) {
  try { return AdminRepository(Supabase.instance.client); } catch (_) { return null; }
});

final adminServiceTypesProvider = FutureProvider.autoDispose<List<AdminServiceType>>((ref) async {
  final repo = ref.watch(adminRepositoryProvider);
  if (repo == null) return const [];
  return repo.serviceTypes();
});

final adminServiceCardsProvider = FutureProvider.autoDispose<List<AdminServiceCard>>((ref) async {
  final repo = ref.watch(adminRepositoryProvider);
  if (repo == null) return const [];
  return repo.serviceCards();
});

final adminVehiclesProvider = FutureProvider.autoDispose<List<AdminVehicle>>((ref) async {
  final repo = ref.watch(adminRepositoryProvider);
  if (repo == null) return const [];
  return repo.vehicles();
});

final adminSettingsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, key) async {
  final repo = ref.watch(adminRepositoryProvider);
  if (repo == null) return const {};
  return repo.loadSetting(key);
});

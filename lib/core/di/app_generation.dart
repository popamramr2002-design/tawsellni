import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bumped whenever the backend connection changes (project linked, unlinked).
///
/// `main.dart` uses it as the key of the root `MaterialApp.router`, so the whole
/// tree is rebuilt against the new client instead of showing stale demo data.
final StateProvider<int> appGenerationProvider = StateProvider<int>((ref) => 0);

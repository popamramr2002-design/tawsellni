import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One saved address: the name the rider gave it, the map label, and the
/// coordinates used to prefill a booking.
///
/// An entry written by an older build has no coordinates; [hasCoordinates] is
/// then `false` and the picker geocodes the text instead.
class SavedAddress {
  const SavedAddress({required this.label, required this.address, this.lat, this.lng, this.notes});

  final String label;
  final String address;
  final double? lat;
  final double? lng;
  final String? notes;

  bool get hasCoordinates => lat != null && lng != null;

  SavedAddress copyWith({String? label, String? address, double? lat, double? lng, String? notes}) => SavedAddress(
        label: label ?? this.label,
        address: address ?? this.address,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        notes: notes ?? this.notes,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'label': label,
        'address': address,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (notes != null) 'notes': notes,
      };

  /// Tolerant: a row written by an older build has no coordinates.
  factory SavedAddress.fromJson(Map<String, dynamic> json) => SavedAddress(
        label: json['label']?.toString() ?? '',
        address: json['address']?.toString() ?? '',
        lat: json['lat'] is num ? (json['lat'] as num).toDouble() : null,
        lng: json['lng'] is num ? (json['lng'] as num).toDouble() : null,
        notes: json['notes']?.toString(),
      );
}

/// Offline-first saved addresses (device storage) used to prefill pickup/drop-off.
class SavedAddressesController extends StateNotifier<List<SavedAddress>> {
  SavedAddressesController({this.userId}) : super(const <SavedAddress>[]) {
    _load();
  }

  /// The signed-in user this controller belongs to. `null` for guests /
  /// signed-out sessions; the storage key is namespaced so one account never
  /// sees another account's addresses.
  final String? userId;

  String get _key => 'saved_addresses_${userId ?? 'anon'}';

  static String keyFor(String? userId) => 'saved_addresses_${userId ?? 'anon'}';

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw == null || !mounted) return;
      final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
      final List<SavedAddress> stored = decoded
          .map((dynamic item) =>
              SavedAddress.fromJson(Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
          .toList();
      if (!mounted) return;
      // A save that landed while the read was in flight must not be dropped.
      final List<SavedAddress> merged = <SavedAddress>[...stored];
      for (final SavedAddress address in state) {
        final bool known = merged.any((SavedAddress other) =>
            other.label == address.label && other.address == address.address);
        if (!known) merged.add(address);
      }
      state = merged;
    } catch (_) {
      if (mounted && state.isEmpty) state = const <SavedAddress>[];
    }
  }

  /// Adds the address. A second address with the same name replaces the first,
  /// so «المنزل» is one card and never two.
  Future<void> add(SavedAddress address) async {
    if (!mounted) return;
    state = <SavedAddress>[
      for (final SavedAddress other in state)
        if (other.label != address.label) other,
      address,
    ];
    await _persist();
  }

  Future<void> remove(int index) async {
    if (!mounted || index < 0 || index >= state.length) return;
    final List<SavedAddress> next = List<SavedAddress>.of(state)..removeAt(index);
    state = next;
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(state.map((SavedAddress a) => a.toJson()).toList()));
    } catch (_) {
      // The card stays on screen; the next save tries again.
    }
  }
}

final StateNotifierProviderFamily<SavedAddressesController, List<SavedAddress>, String?>
    savedAddressesProvider =
    StateNotifierProvider.family<SavedAddressesController, List<SavedAddress>, String?>(
  (ref, String? userId) => SavedAddressesController(userId: userId),
);

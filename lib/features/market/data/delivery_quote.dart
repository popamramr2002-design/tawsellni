/// What the server says one delivery costs.
///
/// `delivery_quote` answers the whole question — which region priced it, or how
/// far it is and what that distance costs — so the cart never computes a fee.
/// Two rules the rest of the app leans on:
///
///  * [byZone] means a region covers the point and [fee] is its fixed fee.
///  * [beyondMax] means the point is real and priced, but past the ceiling the
///    panel set. The server still answers; the client is what refuses, and it
///    refuses with the distance and the limit in the message.
class DeliveryQuote {
  const DeliveryQuote({
    required this.pricedBy,
    required this.fee,
    this.zoneName,
    this.distanceKm,
    this.minutes,
    this.maxKm,
    this.beyondMax = false,
  });

  /// `zone` or `distance`.
  final String pricedBy;

  final double fee;

  /// The covering region's name, when [byZone].
  final String? zoneName;

  /// Straight-line kilometres, when [byDistance].
  final double? distanceKm;

  /// Minutes at the panel's average speed, when [byDistance].
  final int? minutes;

  /// The ceiling the panel set, when [byDistance].
  final double? maxKm;

  /// Past [maxKm]: priced, but not delivered.
  final bool beyondMax;

  bool get byZone => pricedBy == 'zone';

  bool get byDistance => pricedBy == 'distance';

  factory DeliveryQuote.fromMap(Map<String, dynamic> map) => DeliveryQuote(
        pricedBy: '${map['priced_by'] ?? ''}',
        fee: _num(map['fee']) ?? 0,
        zoneName: map['zone']?.toString(),
        distanceKm: _num(map['distance_km']),
        minutes: _num(map['minutes'])?.round(),
        maxKm: _num(map['max_km']),
        beyondMax: map['beyond_max'] == true,
      );

  static double? _num(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }
}

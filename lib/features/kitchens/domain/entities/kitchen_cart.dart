import 'dart:convert';

import 'kitchen_models.dart';

/// One cart row: a whole [KitchenDish] snapshot plus its quantity.
///
/// The dish is copied, not referenced, so a price the operator edits after the
/// dish entered the cart does not silently change the pending total — and so the
/// cart can be rebuilt from disk before any request completes.
class KitchenCartLine {
  const KitchenCartLine({required this.dish, required this.qty});

  final KitchenDish dish;
  final int qty;

  double get total => dish.price * qty;

  KitchenCartLine copyWith({int? qty}) => KitchenCartLine(dish: dish, qty: qty ?? this.qty);

  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish': dish.toMap(),
        'qty': qty,
      };

  factory KitchenCartLine.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> dish = Map<String, dynamic>.from(
      map['dish'] as Map? ?? const <String, dynamic>{},
    );
    return KitchenCartLine(
      dish: KitchenDish.fromMap(<String, dynamic>{
        'id': dish['dish_id'],
        'kitchen_id': dish['kitchen_id'],
        'name': dish['name'],
        'price': dish['price'],
        'photo_url': dish['photo_url'],
      }),
      qty: (map['qty'] as num?)?.toInt() ?? 1,
    );
  }
}

/// The kitchen cart.
///
/// A home kitchen is one cook working in one kitchen, so an order belongs to
/// exactly one kitchen: the cart carries [kitchenId] and refuses a dish from a
/// different one instead of silently mixing two cooks into a single receipt.
/// The screen asks before replacing, which is why [accepts] exists separately
/// from [add].
class KitchenCart {
  const KitchenCart({
    this.kitchenId,
    this.kitchenName = '',
    this.lines = const <String, KitchenCartLine>{},
  });

  final String? kitchenId;
  final String kitchenName;
  final Map<String, KitchenCartLine> lines;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  int get itemCount =>
      lines.values.fold<int>(0, (int sum, KitchenCartLine line) => sum + line.qty);

  double get subtotal =>
      lines.values.fold<double>(0, (double sum, KitchenCartLine line) => sum + line.total);

  List<KitchenCartLine> get items => lines.values.toList(growable: false);

  int qtyOf(String dishId) => lines[dishId]?.qty ?? 0;

  /// Whether [dish] can join this cart without emptying it first.
  bool accepts(KitchenDish dish) => kitchenId == null || kitchenId == dish.kitchenId;

  KitchenCart add(KitchenDish dish, {int qty = 1}) {
    if (qty <= 0 || !dish.available) return this;
    if (!accepts(dish)) return this;
    final KitchenCartLine? existing = lines[dish.id];
    final int next = (existing?.qty ?? 0) + qty;
    return _with(
      dish.kitchenId,
      dish,
      KitchenCartLine(dish: dish, qty: next.clamp(1, 20).toInt()),
    );
  }

  KitchenCart setQty(String dishId, int qty) {
    final KitchenCartLine? existing = lines[dishId];
    if (existing == null) return this;
    if (qty <= 0) {
      final Map<String, KitchenCartLine> next = Map<String, KitchenCartLine>.of(lines)
        ..remove(dishId);
      if (next.isEmpty) return const KitchenCart();
      return KitchenCart(kitchenId: kitchenId, kitchenName: kitchenName, lines: next);
    }
    return _with(
      existing.dish.kitchenId,
      existing.dish,
      existing.copyWith(qty: qty.clamp(1, 20).toInt()),
    );
  }

  KitchenCart remove(String dishId) => setQty(dishId, 0);

  KitchenCart clear() => const KitchenCart();

  KitchenCart _with(String id, KitchenDish dish, KitchenCartLine line) => KitchenCart(
        kitchenId: id,
        kitchenName: kitchenName.isEmpty ? '' : kitchenName,
        lines: Map<String, KitchenCartLine>.of(lines)..[line.dish.id] = line,
      );

  /// Names the kitchen the cart belongs to, for the cart header. Called when the
  /// first dish of a kitchen goes in.
  KitchenCart named(String name) =>
      KitchenCart(kitchenId: kitchenId, kitchenName: name, lines: lines);

  String encode() => jsonEncode(<String, dynamic>{
        'kitchen_id': kitchenId,
        'kitchen_name': kitchenName,
        'lines': items.map((KitchenCartLine line) => line.toMap()).toList(),
      });

  /// Never throws: anything that is not the expected shape yields `null`, and a
  /// single malformed line is skipped so it cannot discard the rest of the cart.
  static KitchenCart? decode(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
    final Map<String, KitchenCartLine> lines = <String, KitchenCartLine>{};
    final Object? rawLines = map['lines'];
    if (rawLines is List) {
      for (final Object? entry in rawLines) {
        if (entry is! Map) continue;
        try {
          final KitchenCartLine line =
              KitchenCartLine.fromMap(Map<String, dynamic>.from(entry));
          if (line.dish.id.isEmpty || line.qty <= 0) continue;
          lines[line.dish.id] = line;
        } catch (_) {
          // Skip only the line that does not parse.
        }
      }
    }
    final String id = (map['kitchen_id'] ?? '').toString();
    return KitchenCart(
      kitchenId: id.isEmpty ? null : id,
      kitchenName: (map['kitchen_name'] ?? '').toString(),
      lines: lines,
    );
  }
}

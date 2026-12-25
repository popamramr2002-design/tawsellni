import 'dart:convert';

import 'kitchen_models.dart';

/// One cart row: a whole [KitchenDish] snapshot plus its quantity.
///
/// The dish is copied, not referenced, so a price the operator edits after the
/// dish entered the cart does not silently change the pending total — and so the
/// cart can be rebuilt from disk before any request completes.
class KitchenCartLine {
  const KitchenCartLine({
    required this.dish,
    required this.qty,
    this.size,
    this.addons = const <DishAddon>[],
  });

  final KitchenDish dish;
  final int qty;

  /// The size she chose (20270215). Null means the dish's own price and unit.
  final DishSize? size;

  /// The extras she ticked, with their prices. Charged once per line.
  final List<DishAddon> addons;

  /// The line's identity in the cart. Two sizes of one dish are two lines; the
  /// same size with the same extras twice is one line with a bigger quantity.
  /// The add-ons are sorted so the order they were ticked cannot split a line.
  String get signature => keyOf(dish.id, size, addons);

  /// The key a line lives under: the dish, the size and the sorted extras. Static
  /// because the cart and the screens both need to name a line without holding
  /// the whole line.
  static String keyOf(String dishId, DishSize? size, List<DishAddon> addons) {
    final List<String> ids = addons.map((DishAddon a) => a.id).toList()..sort();
    return '$dishId|${size?.id ?? ''}|${ids.join(',')}';
  }

  /// What one of these costs: the size's price when there is a size.
  double get unitPrice => size?.price ?? dish.price;

  /// The unit that goes on the receipt: the size's, never the dish's, when a
  /// size was chosen.
  String get unit => size?.unit ?? dish.unit;

  double get addonsTotal => addons.fold<double>(0, (double sum, DishAddon a) => sum + a.price);

  /// Extras are charged once per line, not once per unit.
  double get total => (unitPrice * qty) + addonsTotal;

  KitchenCartLine copyWith({int? qty}) =>
      KitchenCartLine(dish: dish, qty: qty ?? this.qty, size: size, addons: addons);

  Map<String, dynamic> toMap() => <String, dynamic>{
        'dish': dish.toMap(),
        'qty': qty,
        if (size != null)
          'size': <String, dynamic>{
            'id': size!.id,
            'name': size!.name,
            'unit': size!.unit,
            'price': size!.price,
          },
        'addons': <Map<String, dynamic>>[
          for (final DishAddon a in addons)
            <String, dynamic>{'id': a.id, 'name': a.name, 'price': a.price},
        ],
      };

  factory KitchenCartLine.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> dish = Map<String, dynamic>.from(
      map['dish'] as Map? ?? const <String, dynamic>{},
    );
    final Map<String, dynamic>? rawSize =
        map['size'] is Map ? Map<String, dynamic>.from(map['size'] as Map) : null;
    final List<DishAddon> addons = <DishAddon>[
      for (final Object? entry in (map['addons'] as List? ?? const <Object?>[]))
        if (entry is Map)
          DishAddon(
            id: (entry['id'] ?? '').toString(),
            name: (entry['name'] ?? '').toString(),
            price: (entry['price'] as num?)?.toDouble() ?? 0,
          ),
    ];
    return KitchenCartLine(
      dish: KitchenDish.fromMap(<String, dynamic>{
        'id': dish['dish_id'],
        'kitchen_id': dish['kitchen_id'],
        'name': dish['name'],
        'price': dish['price'],
        'photo_url': dish['photo_url'],
        'unit': dish['unit'] ?? '',
        // The dish's own unit is kept so a line with no size still prints one;
        // the size's unit overrides it when there is a size.
      }),
      qty: (map['qty'] as num?)?.toInt() ?? 1,
      // A cart saved before sizes existed has neither key, and restores exactly
      // as it did: the dish's price, the dish's unit, no extras.
      size: rawSize == null
          ? null
          : DishSize(
              id: (rawSize['id'] ?? '').toString(),
              name: (rawSize['name'] ?? '').toString(),
              unit: (rawSize['unit'] ?? '').toString(),
              price: (rawSize['price'] as num?)?.toDouble() ?? 0,
            ),
      addons: addons,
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

  /// How many of this dish are in the cart, across every size and extra set —
  /// the number the dish tile's badge shows.
  int qtyOf(String dishId) => lines.values
      .where((KitchenCartLine line) => line.dish.id == dishId)
      .fold<int>(0, (int sum, KitchenCartLine line) => sum + line.qty);

  /// The line for one dish + size + extras, if it is in the cart.
  KitchenCartLine? lineFor(
    String dishId, {
    DishSize? size,
    List<DishAddon> addons = const <DishAddon>[],
  }) =>
      lines[KitchenCartLine.keyOf(dishId, size, addons)];

  /// Whether [dish] can join this cart without emptying it first.
  bool accepts(KitchenDish dish) => kitchenId == null || kitchenId == dish.kitchenId;

  KitchenCart add(
    KitchenDish dish, {
    int qty = 1,
    DishSize? size,
    List<DishAddon> addons = const <DishAddon>[],
  }) {
    if (qty <= 0 || !dish.available) return this;
    if (!accepts(dish)) return this;
    final KitchenCartLine candidate =
        KitchenCartLine(dish: dish, qty: qty, size: size, addons: addons);
    final KitchenCartLine? existing = lines[candidate.signature];
    final int next = (existing?.qty ?? 0) + qty;
    return _with(
      dish.kitchenId,
      candidate.copyWith(qty: next.clamp(1, 20).toInt()),
    );
  }

  /// Sets a line's quantity by its [KitchenCartLine.signature] — the only key
  /// that can tell «ملوخية طبق» from «ملوخية كيلو».
  KitchenCart setQty(String signature, int qty) {
    final KitchenCartLine? existing = lines[signature];
    if (existing == null) return this;
    if (qty <= 0) {
      final Map<String, KitchenCartLine> next = Map<String, KitchenCartLine>.of(lines)
        ..remove(signature);
      if (next.isEmpty) return const KitchenCart();
      return KitchenCart(kitchenId: kitchenId, kitchenName: kitchenName, lines: next);
    }
    return _with(existing.dish.kitchenId, existing.copyWith(qty: qty.clamp(1, 20).toInt()));
  }

  KitchenCart remove(String signature) => setQty(signature, 0);

  KitchenCart clear() => const KitchenCart();

  KitchenCart _with(String id, KitchenCartLine line) => KitchenCart(
        kitchenId: id,
        kitchenName: kitchenName.isEmpty ? '' : kitchenName,
        lines: Map<String, KitchenCartLine>.of(lines)..[line.signature] = line,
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
          lines[line.signature] = line;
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

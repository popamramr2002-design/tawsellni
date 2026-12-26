import 'package:flutter/foundation.dart';
import '../../../../core/settings/address_rules.dart';
import '../../../../core/utils/json_utils.dart';
import '../../../../core/l10n/app_ar_strings.dart';
import '../../../../core/utils/formatters.dart';

/// Arabic copy for the address book, read from the generated string map so no
/// new literal enters the i18n baseline.
String _copy(String key) => kArabicStrings[key] ?? key;

/// One row of the rider's address book.
///
/// The shape is the Egyptian one: a building number, a floor (which can be
/// «أرضي»), an apartment (which can carry a letter: «١٢أ»), and a landmark
/// («علامة مميزة») — the field a driver actually asks for on the phone. There is
/// no postcode: Egypt does not deliver by one.
///
/// [label] is not decoration. It is what the checkout list shows first, so the
/// rider recognises where the order is going before reading a street; that is
/// why it is required.
///
/// Coordinates ([lat], [lng]) are the map pin. They are stored so the driver's
/// navigation has a target, and they are never the thing the rider reads or
/// edits: [summary] and [unitLine] are the readable address, and the form only
/// ever shows the text the reverse geocoder returned.
@immutable
class DeliveryAddress {
  const DeliveryAddress({
    required this.id,
    required this.label,
    required this.area,
    required this.street,
    required this.building,
    this.floor = '',
    this.apartment = '',
    this.landmark = '',
    this.lat,
    this.lng,
    this.formattedAddress = '',
    this.phone = '',
    this.isDefault = false,
  });

  /// How many addresses one account may keep. The operator sets it in the panel
  /// (`app_settings.booking_rules.max_saved_addresses`); this reads the value
  /// the app last loaded, so the number is never written in a widget.
  static int get maxAddresses => AddressRules.maxSaved;

  /// The two labels riders use most. Any other name is typed by hand.
  static List<String> get labelPresets => <String>[
        _copy('addressLabelHome'),
        _copy('addressLabelWork'),
      ];

  /// The stored id, or empty for a row the form has not saved yet.
  final String id;

  /// «البيت»، «العمل» or a name the rider typed. Required.
  final String label;

  /// The area / neighbourhood («المعادي», «مدينة نصر»). Required.
  final String area;

  /// The street name. Required.
  final String street;

  /// The building number («12», «12أ»). Required.
  final String building;

  /// The floor. Empty means not given; «أرضي» is a valid floor.
  final String floor;

  /// The apartment. Empty means not given; a letter is allowed («12أ»).
  final String apartment;

  /// «علامة مميزة» — the landmark. Optional and often the most useful line.
  final String landmark;

  /// The map pin, when the rider dropped one. Never shown as numbers.
  final double? lat;
  final double? lng;

  /// The readable address the reverse geocoder returned for the pin, kept
  /// beside the pin so the rider reads text and not coordinates.
  final String formattedAddress;

  /// The number the driver calls, chosen from the account's numbers.
  final String phone;

  /// Exactly one saved address is the default; the checkout preselects it.
  final bool isDefault;

  bool get hasPin => lat != null && lng != null;

  /// The readable street line: «12 شارع 9، المعادي».
  String get summary {
    final String buildingPart = building.trim();
    final String streetPart = street.trim();
    final List<String> parts = <String>[];
    if (streetPart.isEmpty) {
      if (buildingPart.isNotEmpty) parts.add('${_copy('addressBuildingPrefix')}$buildingPart');
    } else if (buildingPart.isEmpty) {
      parts.add(streetPart);
    } else {
      parts.add('$buildingPart $streetPart');
    }
    final String areaPart = area.trim();
    if (areaPart.isNotEmpty) parts.add(areaPart);
    return parts.join('، ');
  }

  /// Floor, apartment and landmark, in the order a driver asks for them.
  String get unitLine {
    final List<String> parts = <String>[];
    if (floor.trim().isNotEmpty) parts.add('${_copy('addressFloorPrefix')}${floor.trim()}');
    if (apartment.trim().isNotEmpty) parts.add('${_copy('addressApartmentPrefix')}${apartment.trim()}');
    if (landmark.trim().isNotEmpty) parts.add('${_copy('addressLandmarkPrefix')}${landmark.trim()}');
    return parts.join(' · ');
  }

  /// Everything the rider reads on one line, without a coordinate in sight.
  String get oneLine {
    final List<String> parts = <String>[
      if (summary.isNotEmpty) summary,
      if (unitLine.isNotEmpty) unitLine,
      if (formattedAddress.trim().isNotEmpty) formattedAddress.trim(),
    ];
    return parts.join(' — ');
  }

  /// The text stored on an order row and shown to the driver.
  String get deliveryText => oneLine;

  DeliveryAddress copyWith({
    String? id,
    String? label,
    String? area,
    String? street,
    String? building,
    String? floor,
    String? apartment,
    String? landmark,
    double? lat,
    double? lng,
    String? formattedAddress,
    String? phone,
    bool? isDefault,
    bool clearPin = false,
  }) =>
      DeliveryAddress(
        id: id ?? this.id,
        label: label ?? this.label,
        area: area ?? this.area,
        street: street ?? this.street,
        building: building ?? this.building,
        floor: floor ?? this.floor,
        apartment: apartment ?? this.apartment,
        landmark: landmark ?? this.landmark,
        lat: clearPin ? null : (lat ?? this.lat),
        lng: clearPin ? null : (lng ?? this.lng),
        formattedAddress: formattedAddress ?? this.formattedAddress,
        phone: phone ?? this.phone,
        isDefault: isDefault ?? this.isDefault,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'label': label,
        'area': area,
        'street': street,
        // The table checks these three with ASCII digits (`building ~ '[0-9]'`,
        // a floor shape, an apartment shape) while the form accepts what an
        // Egyptian keypad types — ٠١٢٣. Normalising here is what makes the row
        // the app validated the row the table accepts: a floor typed «٣» used
        // to pass validation, fail the check constraint on upload, and vanish
        // into a swallowed error, leaving the address on the device only.
        'building': Digits.latin(building),
        'floor': Digits.latin(floor),
        'apartment': Digits.latin(apartment),
        'landmark': landmark,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'formatted_address': formattedAddress,
        'phone': phone,
        'is_default': isDefault,
      };

  /// Tolerant of rows written by an older build: a missing field is empty, not
  /// a crash.
  factory DeliveryAddress.fromMap(Map<String, dynamic> map) => DeliveryAddress(
        id: Json.str(map['id']),
        label: Json.str(map['label']),
        area: Json.str(map['area']),
        street: Json.str(map['street']),
        building: Json.str(map['building']),
        floor: Json.str(map['floor']),
        apartment: Json.str(map['apartment']),
        landmark: Json.str(map['landmark']),
        lat: map['lat'] is num ? (map['lat'] as num).toDouble() : null,
        lng: map['lng'] is num ? (map['lng'] as num).toDouble() : null,
        formattedAddress: Json.str(map['formatted_address']),
        phone: Json.str(map['phone']),
        isDefault: Json.boolean(map['is_default']),
      );

  // ---------------------------------------------------------------------------
  // Validation. Every rule below is a rule the checkout depends on: a building
  // number is what the driver looks for, a floor may be the ground floor, and an
  // apartment may be «12أ». A message returned here is shown under its field.
  // ---------------------------------------------------------------------------

  static String? validateLabel(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) return _copy('addressLabelRequired');
    if (value.length > 24) return _copy('addressLabelTooLong');
    return null;
  }

  static String? validateArea(String raw) =>
      raw.trim().isEmpty ? _copy('addressAreaRequired') : null;

  static String? validateStreet(String raw) =>
      raw.trim().isEmpty ? _copy('addressStreetRequired') : null;

  /// A building number is required and must carry a digit: «12», «12أ» and
  /// «12/3» pass, «عمارة» does not (the landmark field is where that goes).
  static String? validateBuilding(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) return _copy('addressBuildingRequired');
    if (value.length > 12) return _copy('addressBuildingTooLong');
    if (!RegExp(r'[0-9]').hasMatch(value)) return _copy('addressBuildingNeedsDigit');
    return null;
  }

  /// Empty is allowed (nobody is forced to say), but a value must be a floor:
  /// «أرضي», a number, or a number with a letter («3أ»).
  static String? validateFloor(String raw) {
    // An Egyptian keypad types ٠١٢٣. A floor field that refuses those refuses
    // the people it was built for, so the digits are normalised before the rule
    // is applied — and stored that way, so two spellings are one value.
    final String value = Digits.latin(raw).trim();
    if (value.isEmpty) return null;
    if (value == _copy('addressFloorGround') || value == 'ground') return null;
    if (RegExp(r'^[0-9]{1,2}[a-zA-Z\u0621-\u064A]?$').hasMatch(value)) return null;
    return _copy('addressFloorInvalid');
  }

  /// Empty is allowed; a value may carry one letter after the digits («12أ»).
  static String? validateApartment(String raw) {
    final String value = Digits.latin(raw).trim();
    if (value.isEmpty) return null;
    if (RegExp(r'^[0-9]{1,4}[a-zA-Z\u0621-\u064A]?$').hasMatch(value)) return null;
    return _copy('addressApartmentInvalid');
  }

  /// An Egyptian mobile: 11 digits starting 010/011/012/015. The same rule the
  /// sign-in flow uses, so a number saved here is a number that can be called.
  static String? validatePhone(String raw) {
    final String value = Digits.only(raw);
    if (value.isEmpty) return _copy('addressPhoneRequired');
    if (!RegExp(r'^01[0125][0-9]{8}$').hasMatch(value)) {
      return _copy('addressPhoneInvalid');
    }
    return null;
  }

  /// The whole form, in field order, so the sheet can stop at the first problem
  /// and put the message under the right field.
  String? validate() =>
      validateLabel(label) ??
      validateArea(area) ??
      validateStreet(street) ??
      validateBuilding(building) ??
      validateFloor(floor) ??
      validateApartment(apartment) ??
      (phone.isEmpty ? null : validatePhone(phone));
}

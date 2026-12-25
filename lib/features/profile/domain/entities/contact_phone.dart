import 'package:flutter/foundation.dart';
import '../../../../core/utils/json_utils.dart';
import '../../../../core/l10n/app_ar_strings.dart';
import '../../../../core/utils/formatters.dart';

/// Arabic copy for the address book, read from the generated string map so no
/// new literal enters the i18n baseline.
String _copy(String key) => kArabicStrings[key] ?? key;

/// A number the driver may call about an order.
///
/// One account has several: the login number ([isPrimary], the one the OTP flow
/// signs in with, which can never be edited or removed from here) and any
/// additional numbers the rider adds («المنزل»، «الشغل»، «رقم تاني»). Additional
/// numbers are contact details only — nothing in the sign-in path reads them, so
/// adding one cannot break the OTP login the primary number drives.
@immutable
class ContactPhone {
  const ContactPhone({
    required this.id,
    required this.label,
    required this.number,
    this.isPrimary = false,
  });

  /// How many extra numbers one account may keep. The primary is not counted.
  static const int maxExtraNumbers = 4;

  static List<String> get labelPresets => <String>[
        _copy('phoneLabelMobile'),
        _copy('phoneLabelHome'),
        _copy('phoneLabelWork'),
      ];

  final String id;

  /// «الموبايل»، «البيت»، «الشغل» or a name the rider typed. Required.
  final String label;

  /// 11 digits, 01x. Stored as typed minus spaces.
  final String number;

  /// The login number. Read from the account, never written from here.
  final bool isPrimary;

  ContactPhone copyWith({String? label, String? number, bool? isPrimary}) => ContactPhone(
        id: id,
        label: label ?? this.label,
        number: number ?? this.number,
        isPrimary: isPrimary ?? this.isPrimary,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'label': label,
        'number': number,
        'is_primary': isPrimary,
      };

  factory ContactPhone.fromMap(Map<String, dynamic> map) => ContactPhone(
        id: Json.str(map['id']),
        label: Json.str(map['label']),
        number: Json.str(map['number']),
        isPrimary: Json.boolean(map['is_primary']),
      );

  /// The same rule the sign-in flow applies, so a number that passes here is a
  /// number that can be dialled.
  static String? validateNumber(String raw) {
    final String value = normalise(raw);
    if (value.isEmpty) return _copy('phoneNumberRequired');
    if (!RegExp(r'^01[0125][0-9]{8}$').hasMatch(value)) {
      return _copy('addressPhoneInvalid');
    }
    return null;
  }

  static String? validateLabel(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) return _copy('phoneLabelRequired');
    if (value.length > 24) return _copy('phoneLabelTooLong');
    return null;
  }

  /// Digits only, so «010 1234 5678» and «01012345678» are the same number and
  /// a duplicate cannot slip in through a space.
  static String normalise(String raw) =>
      Digits.only(raw).trim();

  /// The number as a person writes it: 011… , not 2011… .
  ///
  /// Sign-in stores the account number in its international form, and the chip
  /// was printing that next to a hint saying a mobile starts with 010/011/012/015.
  /// A field whose own helper text contradicts its own value is wrong whichever
  /// way it is read.
  String get displayNumber =>
      number.startsWith('20') && number.length == 12 ? '0${number.substring(2)}' : number;

  /// The last four digits, for a list row that must not print the whole number.
  String get lastFour => number.length <= 4 ? number : number.substring(number.length - 4);
}

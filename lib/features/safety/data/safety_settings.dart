import 'package:material_ui/material_ui.dart';

import '../../../core/utils/json_utils.dart';
import '../../../core/utils/formatters.dart';

/// The twelve switches stored in `public.user_safety_settings` (0024 + 0032).
///
/// [SafetyToggle.dbColumn] is the column name, so the model, the SQL and the
/// dashboard all use one spelling. Eleven are user-facing (ten for men —
/// [femaleDriverOnly] is offered to women only); the twelfth
/// ([sosOnRouteDeviation]) is an automatic rule that only travels in the
/// snapshot (see [SafetySettings.getSnapshot]).
enum SafetyToggle {
  shareTripLink('share_trip_link', SafetySection.sharing),
  shareLiveLocation('share_live_location', SafetySection.personal),
  notifyTrustedContacts('notify_trusted_contacts', SafetySection.sharing),
  autoCallEmergency('auto_call_emergency', SafetySection.emergency),
  hidePhoneNumber('hide_phone_number', SafetySection.personal),
  requireRidePin('require_ride_pin', SafetySection.emergency),
  recordAudio('record_audio', SafetySection.personal),
  nightSafetyChecks('night_safety_checks', SafetySection.personal),
  verifiedCaptainsOnly('verified_captains_only', SafetySection.personal),
  femaleDriverOnly('female_driver_only', SafetySection.personal),
  shareEta('share_eta', SafetySection.sharing),
  sosOnRouteDeviation('sos_on_route_deviation', SafetySection.automatic);

  const SafetyToggle(this.dbColumn, this.section);

  final String dbColumn;
  final SafetySection section;

  /// Every switch the Safety screen and the panel may render (eleven).
  static List<SafetyToggle> get visible =>
      values.where((SafetyToggle t) => t.section != SafetySection.automatic).toList(growable: false);

  /// What one account actually sees: the female-driver preference is only
  /// offered to women. `gender == null` (profile not filled yet) keeps it with a
  /// "for women only" note instead of hiding it silently — hiding it would make
  /// the feature undiscoverable for the users it exists for.
  /// [femalePreferenceStoredOn] is the one exception to "never for men": a row
  /// written before the gate existed (or by the API) can hold
  /// `female_driver_only = true` for an account whose gender is male. Hiding the
  /// row left him holding a preference he could not see and could not switch
  /// off, so it appears for that account only, and only while the stored value is
  /// true, with the lever and the line that explains it. Clearing the stored
  /// value behind his back would have been the other way, and the wrong one.
  static List<SafetyToggle> visibleFor(String? gender, {bool femalePreferenceStoredOn = false}) =>
      visible
          .where((SafetyToggle t) =>
              t != SafetyToggle.femaleDriverOnly ||
              gender == null ||
              gender == 'female' ||
              femalePreferenceStoredOn)
          .toList(growable: false);

  /// True when [femaleDriverOnly] should carry the "متاح فقط للنساء" hint.
  static bool needsFemaleOnlyNote(String? gender) => gender == null;

  static SafetyToggle? fromColumn(String column) {
    for (final SafetyToggle toggle in values) {
      if (toggle.dbColumn == column) return toggle;
    }
    return null;
  }
}

/// Where a toggle appears on the Safety screen (5 / 3 / 2 layout).
enum SafetySection {
  personal('الحماية الشخصية'),
  sharing('المشاركة والأمان'),
  emergency('الطوارئ'),
  automatic('تلقائي');

  const SafetySection(this.title);

  final String title;
}

/// Arabic label, explanation and icon for one toggle.
@immutable
class SafetyToggleMeta {
  const SafetyToggleMeta({
    required this.label,
    required this.description,
    required this.icon,
  });

  final String label;
  final String description;
  final IconData icon;

  static const Map<SafetyToggle, SafetyToggleMeta> catalog = <SafetyToggle, SafetyToggleMeta>{
    SafetyToggle.shareTripLink: SafetyToggleMeta(
      label: 'مشاركة رابط الرحلة',
      description: 'أرسل رابط متابعة مباشر لأي شخص تثق به',
      icon: Icons.link_rounded,
    ),
    SafetyToggle.shareLiveLocation: SafetyToggleMeta(
      label: 'مشاركة الموقع المباشر',
      description: 'يظهر موقعك أثناء الرحلة لجهاتك الموثوقة',
      icon: Icons.my_location_rounded,
    ),
    SafetyToggle.notifyTrustedContacts: SafetyToggleMeta(
      label: 'إبلاغ جهات الاتصال',
      description: 'أرسل تنبيهًا لجهاتك عند بدء الرحلة أو تأخرها',
      icon: Icons.notifications_active_rounded,
    ),
    SafetyToggle.autoCallEmergency: SafetyToggleMeta(
      label: 'اتصال طوارئ تلقائي',
      description: 'اتصل بالطوارئ إذا لم يستجب أحد خلال دقيقتين',
      icon: Icons.emergency_share_rounded,
    ),
    SafetyToggle.hidePhoneNumber: SafetyToggleMeta(
      label: 'إخفاء رقم الهاتف',
      description: 'يتواصل معك الكابتن عبر التطبيق دون رؤية رقمك',
      icon: Icons.phonelink_lock_rounded,
    ),
    SafetyToggle.requireRidePin: SafetyToggleMeta(
      label: 'رمز تأكيد الرحلة',
      description: 'لا تبدأ الرحلة قبل إدخال كابتنك رمزًا من 4 أرقام',
      icon: Icons.password_rounded,
    ),
    SafetyToggle.recordAudio: SafetyToggleMeta(
      label: 'تسجيل صوتي للرحلة',
      description: 'تسجيل مشفّر يُحذف تلقائيًا بعد 7 أيام',
      icon: Icons.mic_rounded,
    ),
    SafetyToggle.nightSafetyChecks: SafetyToggleMeta(
      label: 'تحقق ليلي',
      description: 'سؤال سريع بعد منتصف الليل أثناء الرحلة',
      icon: Icons.nightlight_round,
    ),
    SafetyToggle.verifiedCaptainsOnly: SafetyToggleMeta(
      label: 'كباتن موثّقون فقط',
      description: 'لا يظهر لك إلا كابتن معتمد الوثائق بالكامل',
      icon: Icons.verified_user_rounded,
    ),
    SafetyToggle.femaleDriverOnly: SafetyToggleMeta(
      label: 'سائقة فقط',
      description: 'لا يظهر لك إلا كابتن أنثى موثّقة الوثائق',
      icon: Icons.female_rounded,
    ),
    SafetyToggle.shareEta: SafetyToggleMeta(
      label: 'مشاركة وقت الوصول',
      description: 'أرسل وقت الوصول المتوقع تلقائيًا لمن تختار',
      icon: Icons.schedule_rounded,
    ),
    SafetyToggle.sosOnRouteDeviation: SafetyToggleMeta(
      label: 'تنبيه عند الانحراف',
      description: 'ينطلق SOS تلقائيًا إذا خرج المسار عن الطريق',
      icon: Icons.alt_route_rounded,
    ),
  };

  static SafetyToggleMeta of(SafetyToggle toggle) => catalog[toggle]!;
}

/// One trusted contact stored in `user_safety_settings.emergency_contacts`.
@immutable
class EmergencyContact {
  const EmergencyContact({required this.name, required this.phone, this.relation = ''});

  final String name;
  final String phone;
  final String relation;

  EmergencyContact copyWith({String? name, String? phone, String? relation}) => EmergencyContact(
        name: name ?? this.name,
        phone: phone ?? this.phone,
        relation: relation ?? this.relation,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'phone': phone,
        'relation': relation,
      };

  factory EmergencyContact.fromJson(Map<String, dynamic> json) => EmergencyContact(
        name: Json.str(json['name']).trim(),
        phone: Json.str(json['phone']).trim(),
        relation: Json.str(json['relation']).trim(),
      );

  @override
  bool operator ==(Object other) =>
      other is EmergencyContact &&
      other.name == name &&
      other.phone == phone &&
      other.relation == relation;

  @override
  int get hashCode => Object.hash(name, phone, relation);

  @override
  String toString() => 'EmergencyContact($name, $phone)';
}

/// Egyptian mobile number check used by the contacts form and the repository.
///
/// Eleven digits starting with `01` (010/011/012/015 …). Returns `null` when the
/// number is acceptable, otherwise an Arabic message.
String? egyptianPhoneError(String raw) {
  final String digits = Digits.only(raw);
  if (digits.isEmpty) return 'أدخل رقم الهاتف';
  if (digits.length != 11) return 'الرقم لازم يكون 11 رقمًا';
  if (!digits.startsWith('01')) return 'الرقم يبدأ بـ 01';
  return null;
}

/// Which toggle is on by default — mirrors the `default` of every column in 0024.
bool defaultSafetyValue(SafetyToggle toggle) => switch (toggle) {
      SafetyToggle.shareTripLink => true,
      SafetyToggle.shareLiveLocation => true,
      SafetyToggle.notifyTrustedContacts => true,
      SafetyToggle.autoCallEmergency => false,
      SafetyToggle.hidePhoneNumber => false,
      SafetyToggle.requireRidePin => true,
      SafetyToggle.recordAudio => false,
      SafetyToggle.nightSafetyChecks => true,
      SafetyToggle.verifiedCaptainsOnly => false,
      SafetyToggle.femaleDriverOnly => false,
      SafetyToggle.shareEta => true,
      SafetyToggle.sosOnRouteDeviation => true,
    };

/// The rider's safety preferences: eleven switches plus up to three contacts.
@immutable
class SafetySettings {
  const SafetySettings({
    required this.toggles,
    required this.contacts,
    this.updatedAt,
  });

  final Map<SafetyToggle, bool> toggles;
  final List<EmergencyContact> contacts;
  final DateTime? updatedAt;

  /// The database caps the contacts list at three (UI + repository agree).
  static const int maxContacts = 3;

  factory SafetySettings.defaults() => SafetySettings(
        toggles: <SafetyToggle, bool>{
          for (final SafetyToggle toggle in SafetyToggle.values)
            toggle: defaultSafetyValue(toggle),
        },
        contacts: const <EmergencyContact>[],
      );

  bool isOn(SafetyToggle toggle) => toggles[toggle] ?? defaultSafetyValue(toggle);

  int get enabledCount => SafetyToggle.values.where(isOn).length;

  int get visibleEnabledCount => SafetyToggle.visible.where(isOn).length;

  /// Enabled switches among the ones this account can see (gender-aware).
  int visibleEnabledCountFor(String? gender) =>
      SafetyToggle.visibleFor(gender).where(isOn).length;

  SafetySettings withToggle(SafetyToggle toggle, bool value) => copyWith(
        toggles: <SafetyToggle, bool>{...toggles, toggle: value},
      );

  SafetySettings copyWith({
    Map<SafetyToggle, bool>? toggles,
    List<EmergencyContact>? contacts,
    DateTime? updatedAt,
    bool clearUpdatedAt = false,
  }) =>
      SafetySettings(
        toggles: toggles ?? this.toggles,
        contacts: contacts ?? this.contacts,
        updatedAt: clearUpdatedAt ? null : (updatedAt ?? this.updatedAt),
      );

  /// Column-per-toggle JSON, matching `user_safety_settings` one-to-one.
  Map<String, dynamic> toJson() => <String, dynamic>{
        for (final SafetyToggle toggle in SafetyToggle.values) toggle.dbColumn: isOn(toggle),
        'emergency_contacts': <Map<String, dynamic>>[
          for (final EmergencyContact contact in contacts) contact.toJson(),
        ],
        if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
      };

  /// Tolerant parser: a missing/unknown column keeps its default, a malformed
  /// contact is dropped (never throws — a bad row must not break the screen).
  factory SafetySettings.fromJson(Map<String, dynamic> json) {
    final Map<SafetyToggle, bool> toggles = <SafetyToggle, bool>{};
    for (final SafetyToggle toggle in SafetyToggle.values) {
      toggles[toggle] = Json.boolean(json[toggle.dbColumn], defaultSafetyValue(toggle));
    }
    final List<EmergencyContact> contacts = <EmergencyContact>[];
    for (final Map<String, dynamic> raw in Json.maps(json['emergency_contacts'])) {
      final EmergencyContact contact = EmergencyContact.fromJson(raw);
      if (contact.name.isEmpty || contact.phone.isEmpty) continue;
      contacts.add(contact);
      if (contacts.length == maxContacts) break;
    }
    return SafetySettings(
      toggles: toggles,
      contacts: List<EmergencyContact>.unmodifiable(contacts),
      // Normalised to UTC so a parsed document equals the one it came from.
      updatedAt: Json.dateOrNull(json['updated_at'])?.toUtc(),
    );
  }

  /// The immutable copy frozen into `requests.safety_snapshot` at booking time,
  /// so a later toggle change cannot rewrite what was promised on that trip.
  Map<String, dynamic> getSnapshot() => <String, dynamic>{
        ...toJson(),
        'enabled_count': enabledCount,
        'visible_enabled_count': visibleEnabledCount,
        'contact_count': contacts.length,
        'captured_at': (updatedAt ?? DateTime.now().toUtc()).toIso8601String(),
      };

  @override
  bool operator ==(Object other) {
    if (other is! SafetySettings) return false;
    if (other.updatedAt != updatedAt) return false;
    if (other.contacts.length != contacts.length) return false;
    for (int i = 0; i < contacts.length; i++) {
      if (other.contacts[i] != contacts[i]) return false;
    }
    for (final SafetyToggle toggle in SafetyToggle.values) {
      if (other.isOn(toggle) != isOn(toggle)) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        updatedAt,
        Object.hashAll(contacts),
        Object.hashAll(<bool>[for (final SafetyToggle t in SafetyToggle.values) isOn(t)]),
      );

  @override
  String toString() => 'SafetySettings(enabled: $enabledCount, contacts: ${contacts.length})';
}

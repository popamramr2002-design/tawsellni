import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/observability/app_logger.dart';
import '../../../core/format/numbers.dart';

/// What a rider sees after tapping a vehicle card: a short description of the
/// vehicle, the load it can carry and how many people fit beside the driver.
///
/// Every value is administered from the dashboard (`vehicle_details` row in
/// `app_settings`, one entry per catalogue key such as `freight:تروسيكل`), so
/// the weight limits shown to the rider are the limits the operation follows.
/// Missing keys fall back to [VehicleDetailsSettings.defaults] by label.
class VehicleDetail {
  const VehicleDetail({
    this.description = '',
    this.minWeightKg = 0,
    this.maxWeightKg = 0,
    this.seats = 0,
    this.note = '',
    this.baseFare = 0,
    this.perKm = 0,
  });

  /// One or two sentences about what this vehicle is good for.
  final String description;

  /// Lightest load the vehicle is booked for; zero when weight does not apply.
  final double minWeightKg;

  /// Heaviest load the vehicle can carry; zero when weight does not apply.
  final double maxWeightKg;

  /// Passengers that fit beside the driver (including the driver).
  final int seats;

  /// Extra handling / packing instruction shown to the rider and captain.
  final String note;

  /// Base fare and per-kilometre rate the admin set for this vehicle inside this
  /// service. Zero means "not set": the `service_types` scope row then decides,
  /// and only when that row is empty too does the app's built-in fare apply.
  final double baseFare;
  final double perKm;

  /// True when the admin priced this vehicle on its own.
  bool get hasFare => baseFare > 0 || perKm > 0;

  bool get hasWeight => maxWeightKg > 0;

  /// «من 20 إلى 400 كجم» — hidden when the admin left the limits empty.
  String get weightLabel {
    if (!hasWeight) return '';
    final String max = _kg(maxWeightKg);
    if (minWeightKg <= 0) return 'حتى $max كجم';
    return 'من ${_kg(minWeightKg)} إلى $max كجم';
  }

  factory VehicleDetail.fromMap(Map<String, dynamic> map) => VehicleDetail(
        description: (map['description'] ?? '').toString().trim(),
        minWeightKg: _num(map['min_weight_kg'] ?? map['minWeightKg']),
        maxWeightKg: _num(map['max_weight_kg'] ?? map['maxWeightKg']),
        seats: _num(map['seats']).round(),
        note: (map['note'] ?? '').toString().trim(),
        baseFare: _num(map['base_fare'] ?? map['baseFare']),
        perKm: _num(map['per_km'] ?? map['perKm']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'description': description,
        'min_weight_kg': minWeightKg,
        'max_weight_kg': maxWeightKg,
        'seats': seats,
        'note': note,
        'base_fare': baseFare,
        'per_km': perKm,
      };

  static double _num(Object? raw) {
    if (raw is num) return raw.toDouble();
    return double.tryParse('$raw') ?? 0;
  }

  static String _kg(double value) =>
      value == value.roundToDouble() ? value.fmt(0) : value.fmt(1);
}

class VehicleDetailsSettings {
  const VehicleDetailsSettings._();

  static const String rowKey = 'vehicle_details';

  static Map<String, VehicleDetail> _details = const <String, VehicleDetail>{};

  /// Built-in copy and load limits, used until the admin saves their own. The
  /// numbers are deliberately conservative: a rider who books a تروسيكل sees the
  /// same ceiling the captain's vehicle is expected to respect.
  static const Map<String, VehicleDetail> defaults = <String, VehicleDetail>{
    'موتوسيكل': VehicleDetail(
      description: 'موتوسيكل سريع للمستندات والطرود الصغيرة، يتجاوز الزحام ويسلّم في أسرع وقت.',
      minWeightKg: 1,
      maxWeightKg: 25,
      seats: 1,
      note: 'لا يصلح للأجهزة الكبيرة أو الأثاث.',
    ),
    'سكوتر': VehicleDetail(
      description: 'سكوتر كهربائي خفيف للطلبات القريبة والأكياس الصغيرة داخل الأحياء.',
      minWeightKg: 1,
      maxWeightKg: 20,
      seats: 1,
      note: 'مناسب للمسافات القصيرة فقط.',
    ),
    'ملاكي': VehicleDetail(
      description: 'سيارة ملاكي مكيفة، شنطة متوسطة، مناسبة للركاب وللطرود التي تحتاج عناية.',
      minWeightKg: 1,
      maxWeightKg: 80,
      seats: 4,
      note: 'الشنطة تتسع لشنطتين متوسطتين.',
    ),
    'مميز': VehicleDetail(
      description: 'سيارة أحدث موديل بمستوى راحة أعلى، مناسبة للمواعيد والمطارات.',
      minWeightKg: 1,
      maxWeightKg: 90,
      seats: 4,
      note: 'تأتي مع مياه وحامل هاتف.',
    ),
    'فان': VehicleDetail(
      description: 'فان بصندوق مغلق واسع، يحفظ الشحنة من الشمس والتراب ويناسب الطلبات الكبيرة.',
      minWeightKg: 20,
      maxWeightKg: 1200,
      seats: 2,
      note: 'الباب الخلفي يتسع لطبليات صغيرة.',
    ),
    'طرود': VehicleDetail(
      description: 'توصيل طرود ومستندات داخل المدينة، مع تتبع الكابتن حتى التسليم.',
      minWeightKg: 1,
      maxWeightKg: 30,
      seats: 1,
      note: 'اكتب وصف الطرد وحجمه حتى يختار الكابتن المركبة المناسبة.',
    ),
    'تروسيكل': VehicleDetail(
      description: 'تروسيكل بصندوق مفتوح بحواف عالية، الأفضل للمشاوير الضيقة والمناطق الشعبية.',
      minWeightKg: 20,
      maxWeightKg: 400,
      seats: 1,
      note: 'يفضل تغليف الأجهزة القابلة للكسر وربط الشحنة.',
    ),
    'ربع نقل': VehicleDetail(
      description: 'سيارة ربع نقل بصندوق مفتوح، مناسبة للأثاث الصغير وأدوات البناء والطلبات المتوسطة.',
      minWeightKg: 50,
      maxWeightKg: 1000,
      seats: 2,
      note: 'يفتح الجانب للتحميل من الرصيف.',
    ),
    'نص نقل': VehicleDetail(
      description: 'نصف نقل بصندوق أطول وحمولة أكبر، يناسب نقل الأثاث والتجهيزات.',
      minWeightKg: 100,
      maxWeightKg: 2000,
      seats: 3,
      note: 'يمكن إرسال شخصين للمساعدة في التحميل.',
    ),
    'نقل': VehicleDetail(
      description: 'شاحنة نقل كبيرة بصندوق مغلق، لكل شحنة ثقيلة أو كمية كبيرة في مشوار واحد.',
      minWeightKg: 300,
      maxWeightKg: 5000,
      seats: 3,
      note: 'التسليم يحتاج ترتيب عمال تحميل عند الوصول.',
    ),
    'بيك اب': VehicleDetail(
      description: 'بيك اب بصندوق مفتوح متين، للحمولات التي تحتاج مساحة وارتفاعًا.',
      minWeightKg: 50,
      maxWeightKg: 900,
      seats: 2,
      note: 'يُربط الحمل بالحبال قبل الانطلاق.',
    ),
  };

  /// Admin entry saved for this catalogue key, or `null` when untouched.
  static VehicleDetail? forKey(String key) => _details[key];

  /// Detail for a vehicle card: the admin row first, then the built-in copy for
  /// its label, so a newly added vehicle still explains itself to the rider.
  static VehicleDetail resolve({required String key, required String label}) {
    final VehicleDetail? saved = _details[key];
    if (saved != null) return saved;
    final VehicleDetail? builtIn = defaults[label];
    if (builtIn != null) {
      // Loud on purpose: a renamed vehicle or a changed key silently showed the
      // built-in copy before, which is exactly how a stale value survived.
      AppLogger.instance.warning(
        'vehicle_details has no entry for «$key» — showing the built-in copy for «$label».',
      );
      return builtIn;
    }
    return const VehicleDetail();
  }

  /// Reads the admin row; called at startup and on pull-to-refresh.
  static Future<void> applyRemote() async {
    if (!AppConfig.hasSupabase) return;
    try {
      final SupabaseClient client = Supabase.instance.client;
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', rowKey)
          .maybeSingle();
      final Object? value = row?['value'];
      if (value is! Map) return;

      final Map<String, VehicleDetail> parsed = <String, VehicleDetail>{};
      value.forEach((Object? key, Object? raw) {
        if (key == null || raw is! Map) return;
        parsed[key.toString()] = VehicleDetail.fromMap(
          Map<String, dynamic>.from(raw),
        );
      });
      _details = parsed;
    } catch (_) {
      // Missing table or offline device: the built-in copy is still accurate.
    }
  }
}

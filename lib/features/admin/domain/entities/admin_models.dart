import 'dart:convert';

class AdminServiceType {
  final String id, code, name;
  final List<String> variants;
  final int sortOrder;
  final bool active;
  const AdminServiceType({required this.id, required this.code, required this.name, this.variants = const [], this.sortOrder = 0, this.active = true});
  factory AdminServiceType.fromMap(Map<String, dynamic> m) => AdminServiceType(
    id: (m['id'] ?? '').toString(), code: (m['code'] ?? '').toString(), name: (m['name'] ?? '').toString(),
    variants: (m['variants'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0, active: m['active'] != false);
  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name': name, 'variants': variants, 'sort_order': sortOrder, 'active': active};
}

class AdminServiceCard {
  final String code, nameAr;
  final String? nameEn, description, category, pricingModel, image;
  final bool active, requiresTracking, requiresApproval;
  final int sortOrder;
  const AdminServiceCard({required this.code, required this.nameAr, this.nameEn, this.description, this.category, this.pricingModel, this.active = true, this.requiresTracking = false, this.requiresApproval = false, this.sortOrder = 0, this.image});
  factory AdminServiceCard.fromMap(Map<String, dynamic> m) => AdminServiceCard(
    code: (m['code'] ?? '').toString(), nameAr: (m['name_ar'] ?? m['name'] ?? '').toString(),
    nameEn: m['name_en']?.toString(), description: m['description']?.toString(), category: m['category']?.toString(),
    pricingModel: m['pricing_model']?.toString(), active: m['active'] != false,
    requiresTracking: m['requires_tracking'] == true, requiresApproval: m['requires_approval'] == true,
    sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0, image: m['image']?.toString());
  Map<String, dynamic> toMap() => {'code': code, 'name_ar': nameAr, 'name_en': nameEn, 'description': description, 'category': category, 'pricing_model': pricingModel, 'active': active, 'requires_tracking': requiresTracking, 'requires_approval': requiresApproval, 'sort_order': sortOrder, 'image': image};
}

class AdminVehicleDetail {
  final int? seats; final double? maxWeightKg, minWeightKg; final String? description, note;
  const AdminVehicleDetail({this.seats, this.maxWeightKg, this.minWeightKg, this.description, this.note});
  factory AdminVehicleDetail.fromMap(Map<String, dynamic> m) => AdminVehicleDetail(
    seats: (m['seats'] as num?)?.toInt(), maxWeightKg: (m['max_weight_kg'] as num?)?.toDouble(),
    minWeightKg: (m['min_weight_kg'] as num?)?.toDouble(), description: m['description']?.toString(), note: m['note']?.toString());
}

class AdminVehicleOption { final bool visible; final double hourlyRate;
  const AdminVehicleOption({this.visible = true, this.hourlyRate = 0});
  factory AdminVehicleOption.fromMap(Map<String, dynamic> m) => AdminVehicleOption(visible: m['visible'] != false, hourlyRate: (m['hourly_rate'] as num?)?.toDouble() ?? 0);
  Map<String, dynamic> toMap() => {'visible': visible, 'hourly_rate': hourlyRate};
}

class AdminVehicle {
  final String key, name; final List<String> serviceCodes; final int? seats; final double? minWeight, maxWeight; final String description; final String? image; final bool visible; final double hourlyRate;
  const AdminVehicle({required this.key, required this.name, this.serviceCodes = const [], this.seats, this.minWeight, this.maxWeight, this.description = '', this.image, this.visible = true, this.hourlyRate = 0});
  AdminVehicle copyWith({String? name, List<String>? serviceCodes, int? seats, double? minWeight, double? maxWeight, String? description, String? image, bool? visible, double? hourlyRate}) =>
    AdminVehicle(key: key, name: name ?? this.name, serviceCodes: serviceCodes ?? this.serviceCodes, seats: seats ?? this.seats, minWeight: minWeight ?? this.minWeight, maxWeight: maxWeight ?? this.maxWeight, description: description ?? this.description, image: image ?? this.image, visible: visible ?? this.visible, hourlyRate: hourlyRate ?? this.hourlyRate);
}

String encodeJson(Object? v) => jsonEncode(v);

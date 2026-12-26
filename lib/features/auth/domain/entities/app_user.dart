import '../../../../core/l10n/app_ar_strings.dart';
import '../../../../core/utils/json_utils.dart';

enum UserRole { rider, captain, artisan, guardian, deliveryAgent, cook, merchant, admin }

extension UserRoleX on UserRole {
  /// The role's name, from the generated string map (`roleLabel_<name>` in
  /// `app_ar.arb`) rather than from a literal here. The i18n guard froze this
  /// file's literals; taking the labels out of it is the direction the guard
  /// asks for, and it lets a role be renamed without a code change.
  String get label => kArabicStrings['roleLabel_$name'] ?? name;
  String get apiValue => switch (this) {
        UserRole.deliveryAgent => 'delivery_agent',
        _ => name,
      };

  /// A shop owner: a supermarket, or any other shop. The shop's own type is a
  /// column on the shop, not a role.
  bool get isMerchant => this == UserRole.merchant;
}

class AppUser {
  const AppUser({
    required this.id,
    required this.phone,
    this.email,
    this.role = UserRole.rider,
    this.roles = const <UserRole>[UserRole.rider],
    this.name,
    this.photoUrl,
    this.nationality,
    this.birthDate,
    this.gender,
    this.genderVerified = false,
    this.rating = 0,
    this.ratingsCount = 0,
    this.status = 'active',
    this.lastOtpChannel = 'whatsapp',
    this.roleSelected = false,
    this.cashAllowed = true,
  });

  final String id;
  final String phone;

  /// Auth email for email accounts (`auth.users.email`); null for OTP-only accounts.
  final String? email;
  final UserRole role;
  final List<UserRole> roles;
  final String? name;
  final String? photoUrl;
  final String? nationality;
  final DateTime? birthDate;

  /// `male` | `female` | `null` (unknown — `users.gender`, migration 0032).
  final String? gender;

  /// True after an admin approves the national-ID gender verification.
  final bool genderVerified;

  final double rating;
  final int ratingsCount;
  final String status;
  final String lastOtpChannel;
  final bool roleSelected;

  /// `users.cash_allowed` (item 85). Off means this customer may not pay cash:
  /// the option is not offered, and the database refuses the request even if
  /// something older than this build tries to send one.
  final bool cashAllowed;

  bool get isNew => name == null || name!.trim().isEmpty;
  bool get needsRoleSelection => !roleSelected;
  bool get isCaptain => role == UserRole.captain;
  bool get isArtisan => role == UserRole.artisan;
  bool get isGuardian => role == UserRole.guardian;
  bool get isDeliveryAgent => role == UserRole.deliveryAgent;

  /// A home cook. She sees her own kitchen and nothing else; the database is
  /// what enforces that (`kitchen_members`), this getter only routes her.
  bool get isCook => role == UserRole.cook;
  bool hasRole(UserRole r) => roles.contains(r) || role == r;

  bool get isFemale => gender == 'female';
  bool get isAdmin => role == UserRole.admin;
  bool get isBlocked => status == 'suspended';

  factory AppUser.fromMap(Map<String, dynamic> map) => AppUser(
        id: Json.str(map['id']),
        phone: Json.str(map['phone']),
        // The same column, read the same way: `users.role` holds `delivery_agent`
        // too, so a cold start of an account acting as the delivery agent used
        // to come back as a rider.
        role: enumByApiValue(
          UserRole.values,
          map['role'],
          UserRole.rider,
          apiValueOf: (UserRole role) => role.apiValue,
        ),
        // The `roles` column holds api values (`delivery_agent`), exactly what
        // `toMap` writes; read it the same way it is written.
        roles: (map['roles'] as List<dynamic>?)
                ?.map((dynamic e) => enumByApiValue(
                      UserRole.values,
                      e,
                      UserRole.rider,
                      apiValueOf: (UserRole role) => role.apiValue,
                    ))
                .toList() ??
            <UserRole>[
              enumByApiValue(
                UserRole.values,
                map['role'],
                UserRole.rider,
                apiValueOf: (UserRole role) => role.apiValue,
              ),
            ],
        name: Json.strOrNull(map['name']),
        photoUrl: Json.strOrNull(map['photo_url']),
        nationality: Json.strOrNull(map['nationality']),
        birthDate: Json.dateOrNull(map['birth_date']),
        gender: Json.strOrNull(map['gender']),
        genderVerified: Json.boolean(map['gender_verified']),
        rating: Json.dbl(map['rating'], 0),
        ratingsCount: Json.integer(map['ratings_count']),
        status: Json.str(map['status'], 'active'),
        lastOtpChannel: Json.str(map['last_otp_channel'], 'whatsapp'),
        roleSelected: Json.boolean(map['role_selected']),
        // Absent reads as allowed: an older row, or a build talking to a
        // database without the column, must not silently take cash away from
        // everybody.
        cashAllowed: map['cash_allowed'] == null
            ? true
            : Json.boolean(map['cash_allowed']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'phone': phone,
        'role': role.name,
        'roles': roles.map((r) => r.apiValue).toList(),
        'name': name,
        'photo_url': photoUrl,
        'nationality': nationality,
        'birth_date': birthDate?.toIso8601String().split('T').first,
        'gender': gender,
        'gender_verified': genderVerified,
        'rating': rating,
        'ratings_count': ratingsCount,
        'status': status,
        'last_otp_channel': lastOtpChannel,
        'role_selected': roleSelected,
        'cash_allowed': cashAllowed,
      };

  AppUser copyWith({
    String? email,
    String? name,
    String? photoUrl,
    UserRole? role,
    List<UserRole>? roles,
    String? nationality,
    DateTime? birthDate,
    String? gender,
    bool? genderVerified,
    String? lastOtpChannel,
    String? status,
    bool? roleSelected,
  }) =>
      AppUser(
        id: id,
        phone: phone,
        email: email ?? this.email,
        role: role ?? this.role,
        roles: roles ?? this.roles,
        name: name ?? this.name,
        photoUrl: photoUrl ?? this.photoUrl,
        nationality: nationality ?? this.nationality,
        birthDate: birthDate ?? this.birthDate,
        gender: gender ?? this.gender,
        genderVerified: genderVerified ?? this.genderVerified,
        rating: rating,
        ratingsCount: ratingsCount,
        status: status ?? this.status,
        lastOtpChannel: lastOtpChannel ?? this.lastOtpChannel,
        roleSelected: roleSelected ?? this.roleSelected,
      );
}

enum OtpChannel { whatsapp, sms }

extension OtpChannelX on OtpChannel {
  String get label => this == OtpChannel.whatsapp ? 'واتساب' : 'رسالة قصيرة';
  String get apiValue => name;
}

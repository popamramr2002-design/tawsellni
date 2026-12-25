import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/app_user.dart';
import 'providers/auth_controller.dart';

/// What the person types in, after the picker has said who they are.
///
/// Three steps, one job each: the picker says who you are, this form takes what
/// you type, the documents screen takes what you upload.
///
/// The first three fields are the same for everyone — a picture, the name, and
/// the mobile he registered with — because they are one profile, not one per
/// role. Everything after them belongs to the trade, and only the trades that
/// need it see it. **The address is not here**: it is asked at the first order,
/// where it is needed, because asking for it at signup is a wall in front of
/// someone who has not decided to order yet.
class RoleDetailsScreen extends ConsumerStatefulWidget {
  const RoleDetailsScreen({super.key, this.roles = const <UserRole>[]});

  /// The roles the picker granted. A merged card grants two, and the vehicle
  /// block belongs to both of them.
  final List<UserRole> roles;

  @override
  ConsumerState<RoleDetailsScreen> createState() => _RoleDetailsScreenState();
}

class _RoleDetailsScreenState extends ConsumerState<RoleDetailsScreen> {
  late final TextEditingController _name;
  final TextEditingController _vehicleDetails = TextEditingController();
  final TextEditingController _licenceNumber = TextEditingController();
  final TextEditingController _vehicleLicence = TextEditingController();
  final TextEditingController _trade = TextEditingController();
  final TextEditingController _placeName = TextEditingController();
  String _vehicle = '';
  String _placeKind = '';
  DateTime? _expiry;

  /// The vehicle kinds the app already knows, by their ARB keys.
  static const List<String> _vehicleKeys = <String>[
    'roleDetailsVehicleMotorcycle',
    'roleDetailsVehicleTuktuk',
    'roleDetailsVehicleCar',
    'roleDetailsVehicleVan',
    'roleDetailsVehicleHalfTon',
    'roleDetailsVehicleTruck',
  ];

  bool get _drives => widget.roles.any((UserRole role) =>
      role == UserRole.captain || role == UserRole.deliveryAgent);

  bool get _isArtisan => widget.roles.contains(UserRole.artisan);

  bool get _isKitchen => widget.roles.contains(UserRole.cook);

  bool get _isMerchant => widget.roles.contains(UserRole.merchant);

  @override
  void initState() {
    super.initState();
    final AppUser? user = ref.read(currentUserProvider);
    _name = TextEditingController(text: user?.name ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _vehicleDetails.dispose();
    _licenceNumber.dispose();
    _vehicleLicence.dispose();
    _trade.dispose();
    _placeName.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _expiry ?? DateTime(now.year + 3, now.month, now.day),
      firstDate: now,
      lastDate: DateTime(now.year + 20),
      helpText: context.l10n.t('roleDetailsLicenceExpiry'),
    );
    if (picked != null) setState(() => _expiry = picked);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('roleDetailsTitle'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: <Widget>[
            Center(
              child: Column(
                children: <Widget>[
                  CircleAvatar(
                    radius: 40,
                    backgroundColor: AppColors.background,
                    child: Icon(Icons.person_rounded,
                        size: 40, color: AppColors.textSecondary),
                  ),
                  AppSpacing.h4,
                  TextButton(
                    key: const ValueKey<String>('role-details-photo'),
                    onPressed: () {},
                    child: Text(l10n.t('roleDetailsPhoto')),
                  ),
                ],
              ),
            ),
            AppSpacing.h12,
            AppTextField(
              key: const ValueKey<String>('role-details-name'),
              controller: _name,
              label: l10n.t('authRoleTypedName'),
            ),
            AppSpacing.h12,
            AppTextField(
              key: const ValueKey<String>('role-details-phone'),
              initialValue: user?.phone ?? '',
              label: l10n.t('authRoleTypedPhone'),
              readOnly: true,
            ),
            if (_drives) ...<Widget>[
              AppSpacing.h16,
              Text(l10n.t('roleDetailsVehicleSection'),
                  style: AppTextStyles.label14Strong()),
              AppSpacing.h8,
              Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s4,
                children: <Widget>[
                  for (final String key in _vehicleKeys)
                    ChoiceChip(
                      key: ValueKey<String>('role-details-vehicle-$key'),
                      label: Text(l10n.t(key)),
                      selected: _vehicle == key,
                      onSelected: (_) => setState(() => _vehicle = key),
                    ),
                ],
              ),
              AppSpacing.h12,
              AppTextField(
                key: const ValueKey<String>('role-details-vehicle-details'),
                controller: _vehicleDetails,
                label: l10n.t('roleDetailsPlate'),
              ),
              AppSpacing.h12,
              // Text, not a number: a licence number with a leading zero is
              // still a licence number.
              AppTextField(
                key: const ValueKey<String>('role-details-licence'),
                controller: _licenceNumber,
                label: l10n.t('roleDetailsLicenceNumber'),
                keyboardType: TextInputType.text,
              ),
              AppSpacing.h12,
              AppTextField(
                key: const ValueKey<String>('role-details-vehicle-licence'),
                controller: _vehicleLicence,
                label: l10n.t('roleDetailsVehicleLicence'),
                keyboardType: TextInputType.text,
              ),
              AppSpacing.h12,
              AppTextField(
                key: const ValueKey<String>('role-details-expiry'),
                label: l10n.t('roleDetailsLicenceExpiry'),
                readOnly: true,
                hint: l10n.t('roleDetailsPickDate'),
                initialValue: _expiry == null
                    ? ''
                    : '${_expiry!.year}-${_expiry!.month.toString().padLeft(2, '0')}-${_expiry!.day.toString().padLeft(2, '0')}',
                onTap: _pickExpiry,
              ),
            ],
            if (_isArtisan) ...<Widget>[
              AppSpacing.h16,
              AppTextField(
                key: const ValueKey<String>('role-details-trade'),
                controller: _trade,
                label: l10n.t('roleDetailsTrade'),
              ),
            ],
            if (_isKitchen || _isMerchant) ...<Widget>[
              AppSpacing.h16,
              AppTextField(
                key: const ValueKey<String>('role-details-place'),
                controller: _placeName,
                label: l10n.t('roleDetailsPlaceName'),
              ),
              AppSpacing.h12,
              Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s4,
                children: <Widget>[
                  if (_isKitchen)
                    for (final String key in <String>[
                      'roleDetailsHomeKitchen',
                      'roleDetailsRestaurant',
                    ])
                      ChoiceChip(
                        key: ValueKey<String>('role-details-kind-$key'),
                        label: Text(l10n.t(key)),
                        selected: _placeKind == key,
                        onSelected: (_) => setState(() => _placeKind = key),
                      ),
                  if (_isMerchant)
                    for (final String key in <String>[
                      'roleDetailsSupermarket',
                      'roleDetailsShop',
                    ])
                      ChoiceChip(
                        key: ValueKey<String>('role-details-kind-$key'),
                        label: Text(l10n.t(key)),
                        selected: _placeKind == key,
                        onSelected: (_) => setState(() => _placeKind = key),
                      ),
                ],
              ),
            ],
            AppSpacing.h24,
            Text(
              l10n.t('roleDetailsAddressDeferred'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h8,
            Text(
              l10n.t('roleDetailsPapersNote'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h12,
            AppButton(
              key: const ValueKey<String>('role-details-continue'),
              label: l10n.t('roleDetailsContinue'),
              icon: Icons.arrow_back_rounded,
              onPressed: () => context.go(AppRoutes.roleActivation),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/app_providers.dart';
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

/// What the person types in, once the picker has said who they are.
///
/// Three steps, one job each: the picker says who you are, this form collects
/// what you type, and the documents screen collects what you upload. The phone
/// is the number he registered with — it is shown, not asked for again, because
/// a second copy of it is a second thing to get wrong.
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
  late final TextEditingController _address;
  late final TextEditingController _plate;
  String _vehicle = '';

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

  @override
  void initState() {
    super.initState();
    final AppUser? user = ref.read(currentUserProvider);
    _name = TextEditingController(text: user?.name ?? '');
    _address = TextEditingController();
    _plate = TextEditingController();
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _plate.dispose();
    super.dispose();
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
            Text(l10n.t('roleDetailsIntro'), style: AppTextStyles.caption11()),
            AppSpacing.h16,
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
            AppSpacing.h12,
            AppTextField(
              key: const ValueKey<String>('role-details-address'),
              controller: _address,
              label: l10n.t('authRoleTypedAddress'),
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
                key: const ValueKey<String>('role-details-plate'),
                controller: _plate,
                label: l10n.t('roleDetailsPlate'),
              ),
            ],
            AppSpacing.h24,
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

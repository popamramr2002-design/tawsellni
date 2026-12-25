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

/// The door: a picture, the name, and the mobile he registered with.
///
/// That is the whole form for every role. His reason: the real work happens
/// inside the app — the kitchen or the shop is created there, its items are
/// added there, the rest of the details are filled in there. A signup that asks
/// for the business before the person has seen the app is a wall.
///
/// **كابتن / مندوب is the one exception**, and only because a vehicle is what
/// the role works with: he adds one here, and can add another, which is an
/// addition and not a requirement — one approved vehicle is enough to work.
class RoleDetailsScreen extends ConsumerStatefulWidget {
  const RoleDetailsScreen({super.key, this.roles = const <UserRole>[]});

  final List<UserRole> roles;

  @override
  ConsumerState<RoleDetailsScreen> createState() => _RoleDetailsScreenState();
}

class _RoleDetailsScreenState extends ConsumerState<RoleDetailsScreen> {
  late final TextEditingController _name;

  /// One entry per vehicle the person adds. Starts with one empty entry for a
  /// driver, so the first vehicle is a form he fills rather than a button he has
  /// to find.
  final List<_VehicleDraft> _vehicles = <_VehicleDraft>[];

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
    if (_drives) _vehicles.add(_VehicleDraft());
  }

  @override
  void dispose() {
    _name.dispose();
    for (final _VehicleDraft vehicle in _vehicles) {
      vehicle.dispose();
    }
    super.dispose();
  }

  void _addVehicle() {
    setState(() => _vehicles.add(_VehicleDraft()));
  }

  void _removeVehicle(int index) {
    if (_vehicles.length == 1) return;
    setState(() {
      _vehicles.removeAt(index).dispose();
    });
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
              AppSpacing.h24,
              Text(l10n.t('roleDetailsVehicleSection'),
                  style: AppTextStyles.label14Strong()),
              AppSpacing.h8,
              for (int i = 0; i < _vehicles.length; i++) ...<Widget>[
                _VehicleCard(
                  key: ValueKey<String>('role-details-vehicle-card-$i'),
                  index: i,
                  draft: _vehicles[i],
                  kinds: _vehicleKeys,
                  canRemove: _vehicles.length > 1,
                  onRemove: () => _removeVehicle(i),
                ),
                AppSpacing.h8,
              ],
              // A second vehicle is an addition, not a requirement: one approved
              // vehicle is enough to work.
              OutlinedButton.icon(
                key: const ValueKey<String>('role-details-add-vehicle'),
                onPressed: _addVehicle,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(l10n.t('roleDetailsAddVehicle')),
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

/// One vehicle being added: its kind and its plate.
class _VehicleDraft {
  _VehicleDraft();

  final TextEditingController plate = TextEditingController();
  String kind = '';

  void dispose() => plate.dispose();
}

class _VehicleCard extends StatelessWidget {
  const _VehicleCard({
    super.key,
    required this.index,
    required this.draft,
    required this.kinds,
    required this.canRemove,
    required this.onRemove,
  });

  final int index;
  final _VehicleDraft draft;
  final List<String> kinds;
  final bool canRemove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(l10n.t('roleDetailsVehicleNumber', <String, Object?>{
                'n': index + 1,
              }), style: AppTextStyles.label14Strong()),
              const Spacer(),
              if (canRemove)
                TextButton(
                  key: ValueKey<String>('role-details-remove-vehicle-$index'),
                  onPressed: onRemove,
                  child: Text(l10n.t('roleDetailsRemoveVehicle')),
                ),
            ],
          ),
          AppSpacing.h4,
          Wrap(
            spacing: AppSpacing.s8,
            runSpacing: AppSpacing.s4,
            children: <Widget>[
              for (final String key in kinds)
                ChoiceChip(
                  key: ValueKey<String>('role-details-vehicle-$index-$key'),
                  label: Text(l10n.t(key)),
                  selected: draft.kind == key,
                  onSelected: (_) => draft.kind = key,
                ),
            ],
          ),
          AppSpacing.h8,
          AppTextField(
            key: ValueKey<String>('role-details-plate-$index'),
            controller: draft.plate,
            label: l10n.t('roleDetailsPlate'),
          ),
        ],
      ),
    );
  }
}

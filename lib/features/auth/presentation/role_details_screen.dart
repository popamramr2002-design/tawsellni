import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../docs/data/documents_repository.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../kitchens/presentation/widgets/kitchen_widgets.dart';
import '../../navigation/role_navigation.dart';
import '../../vehicles/domain/entities/vehicle_type.dart';
import '../../vehicles/presentation/providers/vehicle_type_providers.dart';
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
/// the role works with: its kind, its plate and its papers. One vehicle is
/// enough to work; another is an addition, not a requirement.
class RoleDetailsScreen extends ConsumerStatefulWidget {
  const RoleDetailsScreen({super.key, this.roles = const <UserRole>[]});

  final List<UserRole> roles;

  @override
  ConsumerState<RoleDetailsScreen> createState() => _RoleDetailsScreenState();
}

class _RoleDetailsScreenState extends ConsumerState<RoleDetailsScreen> {
  late final TextEditingController _name;

  /// رخصة القيادة is his, not the vehicle's: one number and one expiry, and the
  /// papers table holds one row per role. They sit on the first vehicle card
  /// because that is the vehicle he works with.
  final TextEditingController _drivingLicence = TextEditingController();
  final TextEditingController _vehicleLicence = TextEditingController();
  DateTime? _expiry;

  /// One entry per vehicle the person adds. Starts with one empty entry for a
  /// driver, so the first vehicle is a form he fills rather than a button he has
  /// to find.
  final List<_VehicleDraft> _vehicles = <_VehicleDraft>[];

  bool _saving = false;

  /// Whether the picked roles owe a paper. Null until the requirement table
  /// answers; the button keeps the documents wording until then, because a door
  /// promised and then withdrawn is worse than one step too many.
  bool? _owePapers;

  /// The roles this person holds. The picker saves them on the account before it
  /// opens this screen, so the route needs no argument: a role that was just
  /// picked is already his, which is the rule he set. Read from the account on
  /// every build rather than once in `initState`, because the account is still
  /// settling when this screen arrives.
  List<UserRole> _rolesOf(AppUser? user) => widget.roles.isNotEmpty
      ? widget.roles
      : (user?.roles ?? const <UserRole>[]);

  static bool _drivesIn(List<UserRole> roles) => roles.any((UserRole role) =>
      role == UserRole.captain || role == UserRole.deliveryAgent);

  @override
  void initState() {
    super.initState();
    final AppUser? user = ref.read(currentUserProvider);
    _name = TextEditingController(text: user?.name ?? '');
    if (_drivesIn(_rolesOf(user))) _vehicles.add(_VehicleDraft());
    _loadPapers();
  }

  @override
  void dispose() {
    _name.dispose();
    _drivingLicence.dispose();
    _vehicleLicence.dispose();
    for (final _VehicleDraft vehicle in _vehicles) {
      vehicle.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPapers() async {
    final bool? owes = await ref
        .read(documentsRepositoryProvider)
        .rolesOwePapers(_rolesOf(ref.read(currentUserProvider)));
    if (!mounted || owes == null) return;
    setState(() => _owePapers = owes);
  }

  void _addVehicle() => setState(() => _vehicles.add(_VehicleDraft()));

  /// A picture is asked for and not yet stored: the upload path for a person's
  /// portrait belongs with the papers step, which is where the file lands today.
  void _pickPhoto() {}

  void _removeVehicle(int index) {
    if (_vehicles.length == 1) return;
    setState(() {
      _vehicles.removeAt(index).dispose();
    });
  }

  void _refuse(String message) {
    showAppSnack(context, message, error: true);
  }

  /// Writes what the form holds. The vehicle row is what the board matches on
  /// (`vehicles.type` is the catalogue key), so a kind the admin switched off
  /// can never reach it.
  Future<void> _continue() async {
    if (_saving || _owePapers == null) return;
    final AppLocalizations l10n = context.l10n;
    for (final _VehicleDraft vehicle in _vehicles) {
      if (vehicle.kind.isEmpty) {
        _refuse(l10n.t('roleDetailsNeedKind'));
        return;
      }
      if (vehicle.plate.text.trim().isEmpty) {
        _refuse(l10n.t('roleDetailsNeedPlate'));
        return;
      }
    }

    setState(() => _saving = true);
    final DocumentsRepository docs = ref.read(documentsRepositoryProvider);
    try {
      final String name = _name.text.trim();
      if (name.isNotEmpty) {
        await docs.saveCaptainBasics(fullName: name);
      }
      if (_drivesIn(_rolesOf(ref.read(currentUserProvider)))) {
        // Each vehicle gets its own row, and the paper that belongs to a vehicle
        // is filed against that vehicle — a second car brings its own licence.
        final List<String?> vehicleIds = <String?>[];
        for (final _VehicleDraft vehicle in _vehicles) {
          vehicleIds.add(await docs.saveVehicle(<String, dynamic>{
            'type': vehicle.kind,
            'plate': vehicle.plate.text.trim(),
          }, create: true));
        }
        final String driving = _drivingLicence.text.trim();
        final String vehicleLicence = _vehicleLicence.text.trim();
        // His licence is his, not the vehicle's: no vehicle on that row.
        if (driving.isNotEmpty || _expiry != null) {
          await docs.saveDocument(
            kind: DocumentKind.drivingLicense,
            side: DocumentSide.single,
            number: driving.isEmpty ? null : driving,
            expiresAt: _expiry,
            status: 'missing',
          );
        }
        // The vehicle licence belongs to the vehicle it was typed on: the first
        // card, which is the vehicle he works with.
        final String? firstVehicleId =
            vehicleIds.isEmpty ? null : vehicleIds.first;
        if (vehicleLicence.isNotEmpty || _expiry != null) {
          await docs.saveDocument(
            kind: DocumentKind.vehicleLicense,
            side: DocumentSide.single,
            number: vehicleLicence.isEmpty ? null : vehicleLicence,
            expiresAt: _expiry,
            status: 'missing',
            vehicleId: firstVehicleId,
          );
        }
      }
      if (!mounted) return;
      if (_owePapers ?? true) {
        context.go(AppRoutes.roleActivation);
      } else {
        // Nothing to photograph: the role opens and he goes to its screen. A
        // passenger is most of the app and must not be handed a papers step he
        // can do nothing with.
        final UserRole landing = _rolesOf(ref.read(currentUserProvider)).firstOrNull ??
            UserRole.rider;
        try {
          await ref
              .read(authControllerProvider.notifier)
              .switchActiveRole(landing);
        } catch (_) {
          // The role is already active, or the switch is not his to make yet;
          // either way the landing screen is still the right place to be.
        }
        if (!mounted) return;
        context.go(roleLanding(landing));
      }
    } catch (error) {
      if (!mounted) return;
      showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickExpiry() async {
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _expiry ?? DateTime(now.year + 1, now.month, now.day),
      firstDate: now,
      lastDate: DateTime(now.year + 10),
      locale: const Locale('ar', 'EG'),
    );
    if (picked != null) setState(() => _expiry = picked);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppUser? user = ref.watch(currentUserProvider);
    final bool drives = _drivesIn(_rolesOf(user));
    // The first vehicle is a form he fills, not a button he has to find: it is
    // added the moment the screen knows a vehicle is what this role works with.
    if (drives && _vehicles.isEmpty) _vehicles.add(_VehicleDraft());
    final List<VehicleType> catalogue =
        ref.watch(vehicleTypeCatalogueProvider).valueOrNull ??
            const <VehicleType>[];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('roleDetailsTitle'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: <Widget>[
            Center(
              child: Column(
                children: <Widget>[
                  KitchenPhotoTile(
                    tileKey: const ValueKey<String>('role-details-photo'),
                    radius: 40,
                    icon: Icons.person_rounded,
                    semanticsLabel: l10n.t('roleDetailsPhoto'),
                    onTap: _pickPhoto,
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
            if (drives) ...<Widget>[
              AppSpacing.h24,
              Text(l10n.t('roleDetailsVehicleSection'),
                  style: AppTextStyles.label14Strong()),
              if (catalogue.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.s8),
                  child: Text(
                    l10n.t('roleDetailsKindsEmpty'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
              AppSpacing.h8,
              for (int i = 0; i < _vehicles.length; i++) ...<Widget>[
                _VehicleCard(
                  key: ValueKey<String>('role-details-vehicle-card-$i'),
                  index: i,
                  draft: _vehicles[i],
                  catalogue: catalogue,
                  canRemove: _vehicles.length > 1,
                  onRemove: () => _removeVehicle(i),
                  drivingLicence: i == 0 ? _drivingLicence : null,
                  vehicleLicence: i == 0 ? _vehicleLicence : null,
                  expiry: i == 0 ? _expiry : null,
                  onPickExpiry: i == 0 ? _pickExpiry : null,
                  onKind: (String kind) => setState(() => _vehicles[i].kind = kind),
                ),
                AppSpacing.h8,
              ],
              // A second vehicle is an addition, not a requirement: one approved
              // vehicle is enough to work.
              AppButton(
                key: const ValueKey<String>('role-details-add-vehicle'),
                label: l10n.t('roleDetailsAddVehicle'),
                icon: Icons.add_rounded,
                expand: false,
                tone: AppButtonTone.neutral,
                onPressed: _saving ? null : _addVehicle,
              ),
              if (_vehicles.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.s8),
                  child: Text(
                    l10n.t('roleDetailsLicencesOnce'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ),
            ],
            AppSpacing.h24,
            Text(
              l10n.t('roleDetailsAddressDeferred'),
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            // Only when there is a papers step to talk about: telling a
            // passenger about «الخطوة اللي بعدها» that does not exist is the same
            // dead end as the button was.
            if (_owePapers ?? true) ...<Widget>[
              AppSpacing.h8,
              Text(
                l10n.t('roleDetailsPapersNote'),
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
            ],
            AppSpacing.h12,
            // The word and the destination both depend on whether the picked
            // roles owe a paper, so the button waits for that answer instead of
            // showing one word and then the other under his thumb. A spinner
            // cannot be misread and cannot be pressed.
            AppButton(
              key: const ValueKey<String>('role-details-continue'),
              label: _saving
                  ? l10n.t('roleDetailsSaving')
                  : (_owePapers ?? true)
                      ? l10n.t('roleDetailsContinue')
                      : l10n.t('roleDetailsStart'),
              icon: Icons.arrow_back_rounded,
              loading: _saving || _owePapers == null,
              onPressed: (_saving || _owePapers == null) ? null : _continue,
            ),
          ],
        ),
      ),
    );
  }
}

/// One vehicle being added: its kind, its plate, and — on the first card — the
/// two licence numbers and their expiry.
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
    required this.catalogue,
    required this.canRemove,
    required this.onRemove,
    required this.onKind,
    this.drivingLicence,
    this.vehicleLicence,
    this.expiry,
    this.onPickExpiry,
  });

  final int index;
  final _VehicleDraft draft;

  /// The types the admin kept active in `vehicle_types`. Nothing is hardcoded:
  /// a kind he switches off must not be offered here.
  final List<VehicleType> catalogue;
  final bool canRemove;
  final VoidCallback onRemove;
  final ValueChanged<String> onKind;
  final TextEditingController? drivingLicence;
  final TextEditingController? vehicleLicence;
  final DateTime? expiry;
  final VoidCallback? onPickExpiry;

  bool get _showsLicences => drivingLicence != null && vehicleLicence != null;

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
                IconButton(
                  key: ValueKey<String>('role-details-remove-vehicle-$index'),
                  tooltip: l10n.t('roleDetailsRemoveVehicle'),
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
            ],
          ),
          AppSpacing.h4,
          // The kinds are the admin's, so their words and their number are not
          // ours to shorten. The group carries its own label so a wrapped row
          // reads as the same choice continued rather than a chip left over, and
          // the chips are packed tight so the common four fit one row at 390.
          Text(
            l10n.t('roleDetailsVehicleKind'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h4,
          Wrap(
            spacing: AppSpacing.s4,
            runSpacing: AppSpacing.s4,
            children: <Widget>[
              for (final VehicleType type in catalogue)
                ChoiceChip(
                  key: ValueKey<String>('role-details-vehicle-$index-${type.key}'),
                  label: Text(type.nameAr),
                  selected: draft.kind == type.key,
                  onSelected: (_) => onKind(type.key),
                  labelPadding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
            ],
          ),
          AppSpacing.h8,
          AppTextField(
            key: ValueKey<String>('role-details-plate-$index'),
            controller: draft.plate,
            label: l10n.t('roleDetailsPlate'),
          ),
          if (_showsLicences) ...<Widget>[
            AppSpacing.h8,
            AppTextField(
              key: ValueKey<String>('role-details-driving-licence-$index'),
              controller: drivingLicence,
              label: l10n.t('roleDetailsDrivingLicence'),
            ),
            AppSpacing.h8,
            AppTextField(
              key: ValueKey<String>('role-details-vehicle-licence-$index'),
              controller: vehicleLicence,
              label: l10n.t('roleDetailsVehicleLicence'),
            ),
            AppSpacing.h8,
            InkWell(
              key: ValueKey<String>('role-details-licence-expiry-$index'),
              onTap: onPickExpiry,
              borderRadius: AppRadius.mdAll,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: l10n.t('roleDetailsLicenceExpiry'),
                  suffixIcon: const Icon(Icons.event_rounded, size: 18),
                ),
                child: Text(
                  expiry == null
                      ? l10n.t('roleDetailsPickDate')
                      : Dates.dayShort(expiry!),
                  style: AppTextStyles.body13(),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

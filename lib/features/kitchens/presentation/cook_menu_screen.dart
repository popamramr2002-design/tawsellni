import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:developer' as developer;

import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/state_views.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import '../../navigation/widgets/service_scaffold.dart';
import 'widgets/kitchen_widgets.dart';
import 'widgets/refresh_scope.dart';

/// `/cook/menu` — her menu, and today's switch.
///
/// Two things a cook changes without calling anyone: whether the kitchen is
/// taking orders today, and what is on it. A dish she runs out of is switched
/// off rather than deleted, so the price and the photo survive to tomorrow.
class CookMenuScreen extends ConsumerStatefulWidget {
  const CookMenuScreen({super.key});

  static const String screenKey = 'cook-menu-screen';

  @override
  ConsumerState<CookMenuScreen> createState() => _CookMenuScreenState();
}

class _CookMenuScreenState extends ConsumerState<CookMenuScreen> {
  String? _busyDishId;
  bool _savingKitchen = false;

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<CookKitchen>> kitchens =
        ref.watch(myKitchensProvider);

    return ServiceScaffold(
      serviceId: 'kitchens',
      title: context.l10n.t('cookMenuTitle'),
      bottomBar: NavigationBar(
        key: const ValueKey<String>('cook-nav-menu'),
        selectedIndex: 1,
        onDestinationSelected: (int index) {
          if (index == 0) context.pop();
        },
        destinations: <NavigationDestination>[
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_rounded),
            label: context.l10n.t('cookOrdersTitle'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.restaurant_menu_rounded),
            label: context.l10n.t('cookMenuTitle'),
          ),
        ],
      ),
      body: SafeArea(
        child: kitchens.when(
          loading: () => const LoadingSkeleton(itemCount: 4, height: 72),
          error: (Object error, StackTrace _) => ErrorState(
            message: kitchenErrorText(
                context, error is KitchenException ? error.code : 'generic'),
            onRetry: () => ref.invalidate(myKitchensProvider),
          ),
          data: (List<CookKitchen> list) {
            if (list.isEmpty) {
              return EmptyState(
                title: context.l10n.t('cookPendingTitle'),
                message: context.l10n.t('cookPendingBody'),
                icon: Icons.hourglass_top_rounded,
              );
            }
            final CookKitchen kitchen = list.first;
            return Column(
              children: <Widget>[
                _OpenTodaySwitch(
                  kitchen: kitchen,
                  busy: _savingKitchen,
                  onChanged: (bool open) => _setOpen(kitchen, open),
                ),
                Expanded(child: _menu(kitchen)),
              ],
            );
          },
        ),
      ),
      floatingActionButton: kitchens.valueOrNull?.isEmpty ?? true
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey<String>('cook-add-dish'),
              backgroundColor: AppColors.secondary,
              foregroundColor: Colors.white,
              onPressed: () => _edit(kitchens.value!.first, null),
              icon: const Icon(Icons.add_rounded),
              label: Text(context.l10n.t('cookMenuAdd'),
                  style: AppTextStyles.h4(Colors.white)),
            ),
    );
  }

  Widget _menu(CookKitchen kitchen) {
    final AsyncValue<List<KitchenDish>> menu =
        ref.watch(cookMenuProvider(kitchen.id));
    return menu.when(
      loading: () => const LoadingSkeleton(itemCount: 4, height: 72),
      error: (Object error, StackTrace _) => ErrorState(
        message: kitchenErrorText(
            context, error is KitchenException ? error.code : 'generic'),
        onRetry: () => ref.invalidate(cookMenuProvider(kitchen.id)),
      ),
      data: (List<KitchenDish> dishes) {
        if (dishes.isEmpty) {
          return EmptyState(
            title: context.l10n.t('cookMenuEmpty'),
            message: context.l10n.t('cookMenuEmptyHint'),
            icon: Icons.restaurant_menu_rounded,
          );
        }
        return ListView.separated(
          key: const ValueKey<String>('cook-menu-list'),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.s16,
            AppSpacing.s12,
            AppSpacing.s16,
            AppSpacing.s48 + AppSpacing.s32,
          ),
          itemCount: dishes.length,
          separatorBuilder: (_, __) => AppSpacing.h8,
          itemBuilder: (BuildContext context, int index) {
            final KitchenDish dish = dishes[index];
            return _DishRow(
              dish: dish,
              busy: _busyDishId == dish.id,
              onAvailable: (bool value) => _setAvailable(kitchen, dish, value),
              onEdit: () => _edit(kitchen, dish),
              onDelete: () => _delete(kitchen, dish),
            );
          },
        );
      },
    );
  }

  Future<void> _setOpen(CookKitchen kitchen, bool open) async {
    if (_savingKitchen) return;
    setState(() => _savingKitchen = true);
    // Taken before the await: a refusal can tear this screen down while the
    // request is open, and then `ref.invalidate` throws and the bar comes back
    // showing the old state although the write landed.
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref
          .read(kitchenRepositoryProvider)
          .setKitchenOpen(kitchen.id, open);
      refresh.invalidate(myKitchensProvider);
    } on KitchenException catch (error, stack) {
      developer.log('set_kitchen_open failed: ${error.code}',
          name: 'kitchens', error: error, stackTrace: stack);
      if (mounted) _say(kitchenErrorText(context, error.code));
    } catch (error, stack) {
      developer.log('set_kitchen_open threw',
          name: 'kitchens', error: error, stackTrace: stack);
      if (mounted) _say(kitchenErrorText(context, 'offline'));
    } finally {
      if (mounted) setState(() => _savingKitchen = false);
    }
  }

  Future<void> _setAvailable(
      CookKitchen kitchen, KitchenDish dish, bool available) async {
    if (_busyDishId != null) return;
    setState(() => _busyDishId = dish.id);
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref
          .read(kitchenRepositoryProvider)
          .setDishAvailable(dish.id, available);
      refresh.invalidate(cookMenuProvider(kitchen.id));
    } on KitchenException catch (error) {
      if (mounted) _say(kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted) _say(kitchenErrorText(context, 'offline'));
    } finally {
      if (mounted) setState(() => _busyDishId = null);
    }
  }

  Future<void> _delete(CookKitchen kitchen, KitchenDish dish) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        content: Text(context.l10n.t('cookDishDeleteConfirm')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.t('cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('cook-dish-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.t('cookDishDelete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref.read(kitchenRepositoryProvider).deleteDish(dish.id);
      refresh.invalidate(cookMenuProvider(kitchen.id));
      if (mounted) _say(context.l10n.t('cookDishDeleted'));
    } on KitchenException catch (error) {
      if (mounted) _say(kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted) _say(kitchenErrorText(context, 'offline'));
    }
  }

  Future<void> _edit(CookKitchen kitchen, KitchenDish? dish) async {
    final KitchenDishDraft? draft =
        await showModalBottomSheet<KitchenDishDraft>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: _DishEditor(
          kitchenId: kitchen.id,
          dish: dish,
          // The heads of her own menu, minus the dish being edited: a unit is
          // filed under a dish she already has, never under itself.
          heads: headDishes(
            ref.read(cookMenuProvider(kitchen.id)).valueOrNull ??
                const <KitchenDish>[],
          )
              .where((KitchenDish head) => head.id != dish?.id)
              .toList(growable: false),
        ),
      ),
    );
    if (draft == null) return;
    if (!mounted) return;
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref.read(kitchenRepositoryProvider).saveDish(draft);
      refresh.invalidate(cookMenuProvider(kitchen.id));
    } on KitchenException catch (error) {
      if (mounted) _say(kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted) _say(kitchenErrorText(context, 'offline'));
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _OpenTodaySwitch extends StatelessWidget {
  const _OpenTodaySwitch({
    required this.kitchen,
    required this.busy,
    required this.onChanged,
  });

  final CookKitchen kitchen;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.s16, AppSpacing.s12, AppSpacing.s16, 0),
      child: Material(
        color: kitchen.isOpen ? AppColors.successBg : AppColors.dangerBg,
        borderRadius: AppRadius.mdAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // The whole bar is the control, not only the switch: a 32px thumb is a
          // small target for the one thing she opens the screen to do.
          onTap: busy ? null : () => onChanged(!kitchen.isOpen),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.s12,
              AppSpacing.s12,
              AppSpacing.s8,
              AppSpacing.s12,
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  kitchen.isOpen
                      ? Icons.storefront_rounded
                      : Icons.storefront_outlined,
                  color: kitchen.isOpen ? AppColors.success : AppColors.danger,
                  size: 22,
                ),
                AppSpacing.w12,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // The state as a sentence, in its own colour. The switch
                      // is the action; the words are the message, and before
                      // this the words were the switch's grey caption and said
                      // nothing about what either state means.
                      Text(
                        context.l10n.t(
                          kitchen.isOpen
                              ? 'cookOpenBarOpen'
                              : 'cookOpenBarClosed',
                        ),
                        key: const ValueKey<String>('cook-open-sentence'),
                        style: AppTextStyles.h4(
                          kitchen.isOpen ? AppColors.success : AppColors.danger,
                        ),
                      ),
                      AppSpacing.h2,
                      Text(
                        context.l10n.t(
                          kitchen.isOpen
                              ? 'cookOpenBarHintOpen'
                              : 'cookOpenBarHintClosed',
                        ),
                        style: AppTextStyles.caption11(),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  key: const ValueKey<String>('cook-open-today'),
                  value: kitchen.isOpen,
                  onChanged: busy ? null : onChanged,
                  // A white thumb on the green track. `activeThumbColor` alone
                  // painted the thumb in the track's own colour, so the ON state
                  // was a solid pill with no thumb at all and the two states did
                  // not look like the same control.
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.success,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: AppColors.border,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DishRow extends StatelessWidget {
  const _DishRow({
    required this.dish,
    required this.busy,
    required this.onAvailable,
    required this.onEdit,
    required this.onDelete,
  });

  final KitchenDish dish;
  final bool busy;
  final ValueChanged<bool> onAvailable;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey<String>('cook-dish-${dish.id}'),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.s12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          KitchenImage(
              url: dish.photoUrl,
              height: 52,
              width: 52,
              radius: 10,
              fallbackLabel: dish.name),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  dish.name,
                  key: ValueKey<String>('cook-dish-name-${dish.id}'),
                  // Title size, not a 13px label: the name is what she scans for,
                  // and at 13/700 in Tajawal it still read as body copy.
                  style: AppTextStyles.h3(AppColors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                AppSpacing.h2,
                Text(
                  // The unit rides the price, not the name: her menu lists the
                  // same dish three times — a kilo, a half and a quarter — and
                  // three identical rows is a menu she cannot edit safely. On the
                  // name it was cut to «ملوخية بالدجاج — كي…», which is the one
                  // part that told them apart.
                  dish.unit.trim().isEmpty
                      ? kitchenMoney(dish.price)
                      : '${kitchenMoney(dish.price)} · ${dish.unit.trim()}',
                  key: ValueKey<String>('cook-dish-price-${dish.id}'),
                  style: AppTextStyles.body13(AppColors.textSecondary),
                ),
                AppSpacing.h2,
                // The switch alone said nothing about which state it was in, and
                // a row of them reads as decoration. The words say it.
                Text(
                  context.l10n.t(dish.available
                      ? 'cookDishAvailable'
                      : 'cookDishNotAvailable'),
                  key: ValueKey<String>('cook-dish-state-${dish.id}'),
                  style: AppTextStyles.caption11(
                    dish.available ? AppColors.success : AppColors.danger,
                  ),
                ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else ...<Widget>[
            Switch.adaptive(
              key: ValueKey<String>('cook-dish-available-${dish.id}'),
              value: dish.available,
              onChanged: onAvailable,
              activeThumbColor: Colors.white,
              activeTrackColor: AppColors.success,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: AppColors.border,
            ),
            PopupMenuButton<String>(
              key: ValueKey<String>('cook-dish-menu-${dish.id}'),
              onSelected: (String value) =>
                  value == 'edit' ? onEdit() : onDelete(),
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                    value: 'edit', child: Text(context.l10n.t('cookDishEdit'))),
                PopupMenuItem<String>(
                    value: 'delete',
                    child: Text(context.l10n.t('cookDishDelete'))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The add/edit sheet. It returns a [KitchenDishDraft] and nothing else; the
/// screen saves it, so the same code path runs for a new dish and an edited one.
class _DishEditor extends ConsumerStatefulWidget {
  const _DishEditor({
    required this.kitchenId,
    required this.heads,
    this.dish,
  });

  final String kitchenId;

  /// The dishes this one can be a unit of: the heads of her menu, minus herself.
  final List<KitchenDish> heads;

  final KitchenDish? dish;

  @override
  ConsumerState<_DishEditor> createState() => _DishEditorState();
}

class _DishEditorState extends ConsumerState<_DishEditor> {
  late final TextEditingController _name;
  late final TextEditingController _price;
  /// The section she picked, from the admin's list.
  String _section = '';
  List<String> _sections = const <String>[];
  late final TextEditingController _description;
  String? _photoUrl;
  bool _uploading = false;
  String? _error;

  /// The unit this dish is sold by, from the admin's list. Empty until she picks
  /// one — the column has no default any more (20270223), so an empty unit is a
  /// save that must not happen rather than a row that silently reads «كيلو».
  String _unit = '';

  /// The head dish this one is a unit of. Null means it stands alone.
  String? _parentId;

  /// The admin's `dish_units` list, as it arrives.
  List<String> _units = const <String>[];

  /// How long this dish takes, typed by the cook.
  ///
  /// Empty is a real state and it is refused on save: an order's preparation
  /// time is the longest of its dishes, and a dish with no time would make that
  /// estimate unknown rather than short.
  final TextEditingController _prep = TextEditingController();

  @override
  void initState() {
    super.initState();
    final KitchenDishDraft? draft =
        widget.dish == null ? null : KitchenDishDraft.fromDish(widget.dish!);
    _name = TextEditingController(text: draft?.name ?? '');
    _price = TextEditingController(
        text: draft == null ? '' : _priceField(draft.price));
    _section = draft?.section ?? '';
    _description = TextEditingController(text: draft?.description ?? '');
    _photoUrl = draft?.photoUrl;
    _unit = draft?.unit ?? '';
    _parentId = draft?.parentId;
    _prep.text = draft?.prepMinutes == null ? '' : '${draft!.prepMinutes}';
    _loadUnits();
    _loadSections();
  }

  /// The sections are the admin's, for the same reason the units are: the column
  /// is a foreign key to `dish_sections(name)`, so a name typed by hand is a row
  /// the database refuses. A new dish takes the first one.
  Future<void> _loadSections() async {
    try {
      final List<String> sections =
          await ref.read(kitchenRepositoryProvider).dishSections();
      if (!mounted) return;
      setState(() {
        _sections = sections;
        if (_section.isEmpty && sections.isNotEmpty) _section = sections.first;
      });
    } catch (_) {
      // Nothing to say: the editor still saves the section it already has.
    }
  }

  /// The unit list is the admin's, so it is read rather than typed. A failure
  /// leaves the dish's own unit in place instead of blocking the save.
  Future<void> _loadUnits() async {
    try {
      final List<String> units =
          await ref.read(kitchenRepositoryProvider).dishUnits();
      if (!mounted) return;
      setState(() => _units = units);
      // No unit is picked for her. The list's first entry is «كيلو», so
      // preselecting it would put the same word on every new dish that the
      // column default used to put there — the cook's choice would be a
      // coincidence, not a choice. The field keeps its «اختر» hint and the save
      // refuses with «الوحدة مطلوبة» until she picks one.
    } catch (_) {
      // Nothing to say: the editor still saves with the unit it already has.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _description.dispose();
    _prep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              context.l10n
                  .t(widget.dish == null ? 'cookMenuAdd' : 'cookDishEdit'),
              style: AppTextStyles.h3(AppColors.textPrimary),
              textAlign: TextAlign.start,
            ),
            AppSpacing.h12,
            _photo(context),
            AppSpacing.h12,
            // The shared field, not a bare TextField: `labelText` floats the
            // label onto the border and the border draws through the middle of
            // the word, which is exactly what «تعديل الطبق» looked like. This
            // screen had its own four fields, so the component fix never reached
            // it.
            // Name and price on one row: they are the two things the cook
            // changes every day, and stacking them put the price below the fold
            // of a short sheet. The name takes the wider share; the price only
            // ever holds a few digits.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  flex: 3,
                  child: AppTextField(
                    fieldKey: const ValueKey<String>('cook-dish-name'),
                    controller: _name,
                    label: context.l10n.t('cookDishName'),
                  ),
                ),
                AppSpacing.w12,
                Expanded(
                  flex: 2,
                  child: AppTextField(
                    fieldKey: const ValueKey<String>('cook-dish-price'),
                    controller: _price,
                    label: context.l10n.t('cookDishPrice'),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ],
            ),
            AppSpacing.h12,
            AppDropdown<String>(
              fieldKey: const ValueKey<String>('cook-dish-section'),
              label: context.l10n.t('cookDishSection'),
              value: _section.isEmpty ? null : _section,
              items: <String>[
                if (_section.isNotEmpty && !_sections.contains(_section)) _section,
                ..._sections,
                // The database list first; the ARB's copy of it when the read gave
                // nothing (demo mode, or a failed read). One key, one place.
                if (_sections.isEmpty)
                  ...context.l10n.t('dishSectionsFallback').split('|'),
              ],
              labelOf: (String section) => section,
              onChanged: (String? section) =>
                  setState(() => _section = section ?? ''),
            ),
            AppSpacing.h12,
            // The unit and the head dish, side by side: together they decide what
            // this row is. «نفس الصنف» is what makes three rows one dish with a
            // choice instead of three dishes with the same name.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: AppDropdown<String>(
                    fieldKey: const ValueKey<String>('cook-dish-unit'),
                    label: context.l10n.t('cookDishUnit'),
                    value: _unit.isEmpty ? null : _unit,
                    hint: context.l10n.t('cookDishUnitPick'),
                    items: <String>[
                      if (_unit.isNotEmpty && !_units.contains(_unit)) _unit,
                      ..._units,
                    ],
                    labelOf: (String unit) => unit,
                    onChanged: (String? unit) =>
                        setState(() => _unit = unit ?? ''),
                  ),
                ),
                AppSpacing.w12,
                Expanded(
                  child: AppDropdown<String>(
                    fieldKey: const ValueKey<String>('cook-dish-parent'),
                    label: context.l10n.t('cookDishParent'),
                    value: _parentId ?? '',
                    items: <String>[
                      '',
                      for (final KitchenDish head in widget.heads) head.id,
                    ],
                    labelOf: (String id) => id.isEmpty
                        ? context.l10n.t('cookDishParentNone')
                        : widget.heads
                            .firstWhere((KitchenDish head) => head.id == id,
                                orElse: () => widget.heads.first)
                            .name,
                    onChanged: (String? id) => setState(
                      () => _parentId = (id == null || id.isEmpty) ? null : id,
                    ),
                  ),
                ),
              ],
            ),
            AppSpacing.h12,
            // How long it takes. The order's preparation time is the longest of
            // its dishes, so the number the customer is promised starts here.
            AppTextField(
              fieldKey: const ValueKey<String>('cook-dish-prep'),
              controller: _prep,
              label: context.l10n.t('cookDishPrep'),
              hint: context.l10n.t('cookDishPrepHint'),
              keyboardType: TextInputType.number,
            ),
            AppSpacing.h12,
            AppTextField(
              fieldKey: const ValueKey<String>('cook-dish-description'),
              controller: _description,
              label: context.l10n.t('cookDishDescription'),
              minLines: 1,
              maxLines: 3,
            ),
            if (_error != null) ...<Widget>[
              AppSpacing.h8,
              Text(_error!, style: AppTextStyles.caption11(AppColors.danger)),
            ],
            AppSpacing.h16,
            SizedBox(
              height: 54,
              child: FilledButton(
                key: const ValueKey<String>('cook-dish-save'),
                onPressed: _uploading ? null : _save,
                child: Text(context.l10n.t('cookDishSave')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The photo is the control.
  ///
  /// It used to be a 72-point thumbnail beside a full-width «غيّر الصورة»
  /// button, which makes the small square look like the picture and the wide bar
  /// the only thing you can press. `KitchenPhotoTile` is that rule in one place:
  /// the picture box itself opens the gallery, and the label rides on it. The key
  /// `cook-dish-photo` stays on the tap target, so the tests that press it still
  /// press the same thing.
  Widget _photo(BuildContext context) {
    final bool hasPhoto = _photoUrl?.trim().isNotEmpty ?? false;
    // The box is the customer's box: the same ratio as the dish photo on the
    // kitchen card (104 × 76), filled with `cover`. A fixed 132 against the full
    // width made a 2.5:1 slot, so `cover` cut the top and bottom off every
    // picture she chose and the preview promised a crop nobody would see.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          KitchenPhotoTile(
        tileKey: const ValueKey<String>('cook-dish-photo'),
        url: _photoUrl,
        height: constraints.maxWidth / kDishCardPhotoAspect,
        width: double.infinity,
        radius: 12,
        label: context.l10n
            .t(hasPhoto ? 'cookDishPhotoChange' : 'cookDishPhotoAdd'),
        busy: _uploading,
        onTap: _pickPhoto,
      ),
    );
  }

  Future<void> _pickPhoto() async {
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null) return;
      final Uint8List bytes = await picked.readAsBytes();
      final String rawExtension = picked.name.contains('.')
          ? picked.name.split('.').last.toLowerCase()
          : 'jpg';
      final String extension =
          <String>['jpg', 'jpeg', 'png', 'webp'].contains(rawExtension)
              ? rawExtension
              : 'jpg';
      final String contentType = switch (extension) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      setState(() {
        _uploading = true;
        _error = null;
      });
      final String url = await ref
          .read(kitchenRepositoryProvider)
          .uploadKitchenPhoto(widget.kitchenId, bytes, extension, contentType);
      if (mounted) setState(() => _photoUrl = url);
    } on KitchenException catch (error) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, 'upload_failed'));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _save() {
    final double? price =
        double.tryParse(_price.text.trim().replaceAll(',', '.'));
    if (price == null || price < 0) {
      setState(() => _error = kitchenErrorText(context, 'invalid_price'));
      return;
    }
    final KitchenDishDraft draft = KitchenDishDraft(
      id: widget.dish?.id,
      kitchenId: widget.kitchenId,
      name: _name.text,
      description: _description.text,
      section: _section,
      unit: _unit,
      prepMinutes: int.tryParse(_prep.text.trim()),
      parentId: _parentId,
      price: price,
      photoUrl: _photoUrl,
      available: widget.dish?.available ?? true,
      sortOrder: widget.dish?.sortOrder ?? 0,
    );
    final String? problem = draft.firstProblem;
    if (problem != null) {
      setState(() => _error = kitchenErrorText(context, problem));
      return;
    }
    Navigator.of(context).pop(draft);
  }
}

/// A price as it goes into an editable field: plain digits, no currency, no
/// grouping — the customer's formatter would make it unparseable.
///
/// `// format-ok:` because the formatting gate is right in general and wrong
/// here: this string is never shown as money, it is the text of a field.
String _priceField(double price) =>
    // format-ok: the text of an editable field, never shown as money
    price.toStringAsFixed(price == price.roundToDouble() ? 0 : 2);

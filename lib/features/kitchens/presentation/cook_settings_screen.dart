import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/router/routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../../core/widgets/state_views.dart';
import '../../navigation/widgets/service_scaffold.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../data/kitchen_photo_upload.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart';
import 'widgets/refresh_scope.dart';

/// Her shop's settings, and the queue every edit goes through.
///
/// A home kitchen is live the moment the operator approves it, so a change to
/// what customers see — her name, her area, her description, her photos — is a
/// request, not an edit. The shop keeps serving the values it has until an
/// operator approves, which is why this screen always draws the live row and
/// never what the form last sent.
///
/// Four states, one body:
///   editable  no request waiting: the form, prefilled from the live values
///   waiting   a request is with the operator: what she asked for, since when,
///             and a way to take it back
///   rejected  the operator's note, and the form prefilled with what she sent so
///             she can fix it rather than retype it
///   approved  the same as editable, with a line saying the change landed
class CookSettingsScreen extends ConsumerWidget {
  const CookSettingsScreen({super.key});

  static const String screenKey = 'cook-settings-screen';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<CookKitchen>> kitchens =
        ref.watch(myKitchensProvider);
    return ServiceScaffold(
      serviceId: 'cook-shop',
      // «إعدادات المطبخ», not the app's «الإعدادات»: the drawer shows
      // both rows, and one word for two screens is the defect.
      title: context.l10n.t('cookSettingsTitle'),
      screenKey: const ValueKey<String>(screenKey),
      body: kitchens.when(
        loading: () => const LoadingSkeleton(itemCount: 3, height: 120),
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
              icon: Icons.storefront_outlined,
            );
          }
          return _Body(kitchen: list.first);
        },
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.kitchen});

  final CookKitchen kitchen;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  late final TextEditingController _name;
  late final TextEditingController _area;
  late final TextEditingController _description;
  late final TextEditingController _cookName;
  late final TextEditingController _minOrder;
  late final TextEditingController _prep;
  late final TextEditingController _street;
  GeoPoint? _pin;
  bool _resolvingAddress = false;
  bool _addressLookupFailed = false;
  bool _locating = false;
  bool _locationFailed = false;
  String? _photoUrl;
  String? _portraitUrl;
  bool _uploadingPhoto = false;
  bool _uploadingPortrait = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.kitchen.name);
    _area = TextEditingController(text: widget.kitchen.area);
    _description = TextEditingController();
    _cookName = TextEditingController();
    _minOrder = TextEditingController();
    _prep = TextEditingController();
    _street = TextEditingController();
    // The save button is dead until something changed, so it cannot be pressed
    // into a message about an empty cart on a settings screen.
    _name.addListener(_onFieldChanged);
    _area.addListener(_onFieldChanged);
    _description.addListener(_onFieldChanged);
    _cookName.addListener(_onFieldChanged);
    _minOrder.addListener(_onFieldChanged);
    _prep.addListener(_onFieldChanged);
    _street.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _name.removeListener(_onFieldChanged);
    _area.removeListener(_onFieldChanged);
    _description.removeListener(_onFieldChanged);
    _cookName.removeListener(_onFieldChanged);
    _minOrder.removeListener(_onFieldChanged);
    _prep.removeListener(_onFieldChanged);
    _street.removeListener(_onFieldChanged);
    _cookName.dispose();
    _minOrder.dispose();
    _prep.dispose();
    _street.dispose();
    _name.dispose();
    _area.dispose();
    _description.dispose();
    super.dispose();
  }

  /// What she is asking for. A field she left at its live value is not part of
  /// the request, so the operator reads a change, not the whole row.
  KitchenChangeDraft get _draft => KitchenChangeDraft(
        name:
            _name.text.trim() == widget.kitchen.name ? null : _name.text.trim(),
        area:
            _area.text.trim() == widget.kitchen.area ? null : _area.text.trim(),
        cookName: _cookName.text.trim().isEmpty ? null : _cookName.text.trim(),
        description:
            _description.text.trim().isEmpty ? null : _description.text.trim(),
        coverUrl: _photoUrl,
        cookPortraitUrl: _portraitUrl,
        minOrder: double.tryParse(_minOrder.text.trim()),
        prepMinutes: int.tryParse(_prep.text.trim()),
        // Her door and her pin travel together: the model refuses a street
        // without a pin as `missing_location`, because a street nobody can find
        // on a map is a place nobody can deliver to.
        streetAddress: _street.text.trim().isEmpty ? null : _street.text.trim(),
        lat: _pin?.lat,
        lng: _pin?.lng,
      );

  /// Fills the form from a rejected request, so she corrects what she sent
  /// instead of typing it again.
  void _prefillFrom(KitchenChangeRequest request) {
    final KitchenChangeDraft draft =
        KitchenChangeDraft.fromPayload(request.payload);
    if (draft.name != null) _name.text = draft.name!;
    if (draft.area != null) _area.text = draft.area!;
    if (draft.description != null) _description.text = draft.description!;
    if (draft.coverUrl != null) _photoUrl = draft.coverUrl;
    if (draft.cookName != null) _cookName.text = draft.cookName!;
    if (draft.streetAddress != null) _street.text = draft.streetAddress!;
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<KitchenChangeRequest>> changes =
        ref.watch(myKitchenChangeRequestsProvider);
    return changes.when(
      loading: () => const LoadingSkeleton(itemCount: 2, height: 96),
      error: (Object error, StackTrace _) => ErrorState(
        message: kitchenErrorText(
            context, error is KitchenException ? error.code : 'generic'),
        onRetry: () => ref.invalidate(myKitchenChangeRequestsProvider),
      ),
      data: (List<KitchenChangeRequest> requests) {
        final KitchenChangeRequest? pending =
            requests.where((KitchenChangeRequest r) => r.isPending).firstOrNull;
        final KitchenChangeRequest? rejected = pending == null
            ? requests
                .where((KitchenChangeRequest r) => r.isRejected)
                .firstOrNull
            : null;
        final KitchenChangeRequest? approved =
            pending == null && rejected == null
                ? requests
                    .where((KitchenChangeRequest r) =>
                        r.status == KitchenChangeStatus.approved)
                    .firstOrNull
                : null;

        return ListView(
          padding: AppSpacing.page,
          children: <Widget>[
            if (pending != null)
              _Waiting(request: pending, onWithdraw: () => _withdraw(pending)),
            if (rejected != null) _Rejected(request: rejected),
            if (approved != null) _Approved(),
            if (pending == null) ...<Widget>[
              _form(context, prefill: rejected),
            ] else
              const SizedBox.shrink(),
          ],
        );
      },
    );
  }

  Widget _form(BuildContext context, {KitchenChangeRequest? prefill}) {
    if (prefill != null && _name.text == widget.kitchen.name) {
      // A rejected request opens with her own words in the fields, not the live
      // values, so the fix is a correction rather than a retype.
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _prefillFrom(prefill));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          context.l10n.t('kitchenChangeNeedsApproval'),
          key: const ValueKey<String>('cook-settings-needs-approval'),
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
        AppSpacing.h12,
        _HoursLink(kitchenId: widget.kitchen.id),
        AppSpacing.h12,
        AppTextField(
          fieldKey: const ValueKey<String>('cook-settings-name'),
          controller: _name,
          // The shop, not the woman: `cook_name` is the field below. Getting
          // these two the wrong way round renames her kitchen when she meant to
          // rename herself.
          label: context.l10n.t('kitchenNameLabel'),
        ),
        AppSpacing.h12,
        AppTextField(
          fieldKey: const ValueKey<String>('cook-settings-cook-name'),
          controller: _cookName,
          label: context.l10n.t('cookNameLabel'),
        ),
        AppSpacing.h12,
        AppTextField(
          fieldKey: const ValueKey<String>('cook-settings-area'),
          controller: _area,
          label: context.l10n.t('cookAreaLabel'),
          hint: context.l10n.t('cookAreaHint'),
        ),
        AppSpacing.h12,
        AppSpacing.h12,
        Row(
          children: <Widget>[
            Expanded(
              child: AppTextField(
                fieldKey: const ValueKey<String>('cook-settings-min-order'),
                controller: _minOrder,
                label: context.l10n.t('kitchenMinOrder'),
                unit: context.l10n.t('requestPrice'),
                keyboardType: TextInputType.number,
              ),
            ),
            AppSpacing.w12,
            Expanded(
              child: AppTextField(
                fieldKey: const ValueKey<String>('cook-settings-prep'),
                controller: _prep,
                label: context.l10n.t('kitchenPrep'),
                unit: context.l10n.t('minutes'),
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        AppSpacing.h12,
        AppTextField(
          fieldKey: const ValueKey<String>('cook-settings-description'),
          controller: _description,
          label: context.l10n.t('cookDishDescription'),
          minLines: 1,
          maxLines: 3,
        ),
        AppSpacing.h12,
        Text(context.l10n.t('cookPhotosLabel'),
            style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h8,
        Row(
          children: <Widget>[
            KitchenPhotoTile(
              tileKey: const ValueKey<String>('cook-settings-cover'),
              url: _photoUrl,
              label: context.l10n.t('cookAddPhoto'),
              busy: _uploadingPhoto,
              onTap: _pickCover,
            ),
            AppSpacing.w12,
            KitchenPhotoTile(
              tileKey: const ValueKey<String>('cook-settings-portrait'),
              url: _portraitUrl,
              radius: 40,
              // 80 against the cover's 72: a circle inscribed in a square gives
              // up its corners, so at equal diameter it carries about a fifth
              // less ink and the eye reads it as smaller. Equal area, not equal
              // bounds, is what makes the two read as a pair.
              height: 80,
              width: 80,
              // The same tile as the photo beside it, round and with the same
              // camera and the same target: her face is the brand of a home
              // kitchen, and the one picture that looked inert was this one.
              // «صورتك» is short enough to sit inside a 72 circle in one line.
              label: context.l10n.t('cookPortraitLabel'),
              semanticsLabel: context.l10n.t('cookAddPortrait'),
              busy: _uploadingPortrait,
              onTap: _pickPortrait,
            ),
          ],
        ),
        AppSpacing.h16,
        // The heading first, then the rule it explains. A helper line above its
        // own heading reads as if it belonged to the photo row above it.
        Text(context.l10n.t('cookAddressLabel'),
            style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h4,
        Text(
          // The rule, in her words: her door and her pin are the captain's, and
          // never on a page a customer reads.
          context.l10n.t('cookAddressPrivate'),
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
        AppSpacing.h8,
        AppTextField(
          fieldKey: const ValueKey<String>('cook-settings-street'),
          controller: _street,
          // No label: the heading above already names the section, and a label
          // with the same words under it reads as two headings.
          hint: context.l10n.t('cookAddressHint'),
          // The sentence is the privacy promise — «مش هيظهروا للعميل، بيوصل
          // الكابتن بس» — and one line cut it at «الكاب...», so the reassurance
          // that makes her willing to type her address was the part she never
          // read.
          maxLines: 2,
        ),
        if (_resolvingAddress) ...<Widget>[
          AppSpacing.h4,
          Text(
            context.l10n.t('cookAddressFetching'),
            key: const ValueKey<String>('cook-settings-address-fetching'),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
        ],
        if (_addressLookupFailed) ...<Widget>[
          AppSpacing.h4,
          Text(
            context.l10n.t('cookAddressLookupFailed'),
            key: const ValueKey<String>('cook-settings-address-lookup-failed'),
            style: AppTextStyles.caption11(AppColors.warning),
          ),
        ],
        AppSpacing.h12,
        Text(context.l10n.t('cookLocationLabel'),
            style: AppTextStyles.h4(AppColors.textPrimary)),
        AppSpacing.h4,
        Text(
          context.l10n.t('cookLocationHint'),
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
        AppSpacing.h8,
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const ValueKey<String>('cook-settings-use-my-location'),
            onPressed: _locating ? null : _useMyLocation,
            icon: const Icon(Icons.my_location_rounded, size: 18),
            label: Text(
              _locating
                  ? context.l10n.t('picker_searching')
                  : context.l10n.t('picker_my_location'),
            ),
          ),
        ),
        if (_locationFailed) ...<Widget>[
          AppSpacing.h4,
          Text(
            context.l10n.t('cookLocationFailed'),
            key: const ValueKey<String>('cook-settings-location-failed'),
            style: AppTextStyles.caption11(AppColors.danger),
          ),
        ],
        AppSpacing.h8,
        ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.s12),
          child: MapCanvas(
            key: const ValueKey<String>('cook-settings-pin-map'),
            pickup: _pin,
            height: 200,
            zoom: 14,
            onTap: _pinMoved,
          ),
        ),
        if (_pin != null) ...<Widget>[
          AppSpacing.h4,
          Row(
            children: <Widget>[
              Icon(Icons.check_circle_rounded,
                  size: 16, color: AppColors.success),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.l10n.t('cookLocationChosen'),
                  key: const ValueKey<String>('cook-settings-pin-chosen'),
                  style: AppTextStyles.caption11(AppColors.success),
                ),
              ),
            ],
          ),
        ],
        if (_error != null) ...<Widget>[
          AppSpacing.h8,
          Text(_error!, style: AppTextStyles.caption11(AppColors.danger)),
        ],
        AppSpacing.h16,
        SizedBox(
          height: 52,
          child: FilledButton(
            key: const ValueKey<String>('cook-settings-submit'),
            onPressed: _busy || _draft.toPayload().isEmpty ? null : _submit,
            child: Text(context.l10n.t('cookDishSave')),
          ),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    final KitchenChangeDraft draft = _draft;
    final String? problem = draft.firstProblem;
    if (problem != null) {
      setState(() => _error = kitchenErrorText(context, problem));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref
          .read(kitchenRepositoryProvider)
          .submitKitchenChange(widget.kitchen.id, draft);
      refresh.invalidate(myKitchenChangeRequestsProvider);
    } on KitchenException catch (error) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, 'offline'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The cover photo goes to the same public bucket the application used, under
  /// `changes/`, and only its URL travels in the request.
  Future<void> _pickCover() async {
    setState(() => _uploadingPhoto = true);
    try {
      final String? url = await pickAndUploadKitchenPhoto(
        ref,
        folder: 'kitchens/${widget.kitchen.id}',
        ownerId: widget.kitchen.id,
      );
      if (url != null && mounted) setState(() => _photoUrl = url);
    } catch (_) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, 'upload_failed'));
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _pickPortrait() async {
    setState(() => _uploadingPortrait = true);
    try {
      final String? url = await pickAndUploadKitchenPhoto(
        ref,
        folder: 'kitchens/${widget.kitchen.id}',
        ownerId: widget.kitchen.id,
      );
      if (url != null && mounted) setState(() => _portraitUrl = url);
    } catch (_) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, 'upload_failed'));
    } finally {
      if (mounted) setState(() => _uploadingPortrait = false);
    }
  }

  /// The pin she drops is her door. The street is filled from it only when she
  /// has not written one, so a geocoder never overwrites her own words.
  Future<void> _pinMoved(GeoPoint point) async {
    setState(() {
      _pin = point;
      _addressLookupFailed = false;
      _resolvingAddress = true;
    });
    final String? address = await ref
        .read(kitchenLocationServiceProvider)
        .reverseGeocodeOrNull(point.lat, point.lng);
    if (!mounted) return;
    setState(() {
      _resolvingAddress = false;
      if (address == null || address.trim().isEmpty) {
        _addressLookupFailed = true;
      } else if (_street.text.trim().isEmpty) {
        _street.text = address.trim();
      }
    });
  }

  Future<void> _useMyLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationFailed = false;
    });
    try {
      final GeoPoint point =
          await ref.read(kitchenLocationServiceProvider).currentPosition();
      if (!mounted) return;
      setState(() => _locating = false);
      await _pinMoved(point);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locating = false;
        _locationFailed = true;
      });
    }
  }

  Future<void> _withdraw(KitchenChangeRequest request) async {
    setState(() => _busy = true);
    final ProviderContainer refresh = refreshScope(context);
    try {
      await ref
          .read(kitchenRepositoryProvider)
          .withdrawKitchenChange(request.id);
      refresh.invalidate(myKitchenChangeRequestsProvider);
    } on KitchenException catch (error) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, error.code));
    } catch (_) {
      if (mounted)
        setState(() => _error = kitchenErrorText(context, 'offline'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// How old a waiting request is, in the unit the banner names it by.
enum KitchenWaitingAge { justNow, minutes, hours, days }

/// Which line the banner shows for a request sent [age] ago.
///
/// `kitchenWaitingMinutes` has no `zero` arm, so the branch has to happen before
/// the plural is called: a request sent ten seconds ago would otherwise read
/// «ابعت من 0 دقيقة». Anything under a minute is «حالًا» — including a request
/// stamped a few seconds in the future by clock skew, which is why the test is
/// on `inMinutes < 1` rather than on a positive duration.
KitchenWaitingAge kitchenWaitingAge(Duration age) {
  if (age.inMinutes < 1) return KitchenWaitingAge.justNow;
  if (age.inHours < 1) return KitchenWaitingAge.minutes;
  if (age.inDays < 1) return KitchenWaitingAge.hours;
  return KitchenWaitingAge.days;
}

/// A request is with the operator.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.request, required this.onWithdraw});

  final KitchenChangeRequest request;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('cook-settings-waiting'),
      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: AppRadius.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('kitchenChangePending'),
            style: AppTextStyles.h4(AppColors.textPrimary),
          ),
          AppSpacing.h4,
          // A request the server did not stamp with a time gets no age line
          // rather than a made-up one.
          if (request.submittedAt != null)
            _WaitingAge(submittedAt: request.submittedAt!),
          AppSpacing.h4,
          Text(
            // The fields she asked about, by name, so the banner says what is
            // waiting rather than only that something is.
            request.payload.keys
                .map((String field) => _fieldLabel(context, field))
                .join(' · '),
            style: AppTextStyles.caption11(AppColors.textSecondary),
          ),
          AppSpacing.h8,
          TextButton(
            key: const ValueKey<String>('cook-settings-withdraw'),
            onPressed: onWithdraw,
            child: Text(context.l10n.t('kitchenChangeWithdraw')),
          ),
        ],
      ),
    );
  }

  /// The name of the field she asked about, so the banner says what is waiting.
  /// A key with no label of its own falls back to the area's, which is the only
  /// field this screen can send that has no dedicated words yet.
  String _fieldLabel(BuildContext context, String field) => switch (field) {
        // `name` is the shop and `cook_name` is the woman: the banner names the
        // field she actually asked about, so the two labels stay apart here too.
        'name' => context.l10n.t('kitchenNameLabel'),
        'cook_name' => context.l10n.t('cookNameLabel'),
        'area' || 'city' => context.l10n.t('cookAreaLabel'),
        'min_order' => context.l10n.t('kitchenMinOrder'),
        'prep_minutes' => context.l10n.t('kitchenPrep'),
        'description' => context.l10n.t('cookDishDescription'),
        'cover_url' ||
        'photo_urls' ||
        'cook_portrait_url' =>
          context.l10n.t('cookPhotosLabel'),
        'street_address' ||
        'lat' ||
        'lng' =>
          context.l10n.t('cookAddressLabel'),
        _ => context.l10n.t('cookAreaLabel'),
      };
}

/// Since when it is waiting, in the one unit that reads naturally.
class _WaitingAge extends StatelessWidget {
  const _WaitingAge({required this.submittedAt});

  final DateTime submittedAt;

  @override
  Widget build(BuildContext context) {
    final Duration since = DateTime.now().difference(submittedAt);
    final KitchenWaitingAge age = kitchenWaitingAge(since);
    final String line = switch (age) {
      KitchenWaitingAge.justNow => context.l10n.t('kitchenWaitingJustNow'),
      KitchenWaitingAge.minutes =>
        context.l10n.plural('kitchenWaitingMinutes', since.inMinutes),
      KitchenWaitingAge.hours =>
        context.l10n.plural('kitchenWaitingHours', since.inHours),
      KitchenWaitingAge.days =>
        context.l10n.plural('kitchenWaitingDays', since.inDays),
    };
    return Text(
      line,
      // The branch is in the key, so a test pins which line was chosen without
      // depending on the Arabic words.
      key: ValueKey<String>('cook-settings-waiting-age-${age.name}'),
      style: AppTextStyles.caption11(AppColors.textSecondary),
    );
  }
}

/// The operator said no, and why.
class _Rejected extends StatelessWidget {
  const _Rejected({required this.request});

  final KitchenChangeRequest request;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('cook-settings-rejected'),
      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.dangerBg,
        borderRadius: AppRadius.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            context.l10n.t('kitchenChangeRejected'),
            style: AppTextStyles.h4(AppColors.danger),
          ),
          if ((request.adminNote ?? '').isNotEmpty) ...<Widget>[
            AppSpacing.h4,
            Text(
              request.adminNote!,
              key: const ValueKey<String>('cook-settings-reject-note'),
              style: AppTextStyles.body13(AppColors.textPrimary),
            ),
          ],
        ],
      ),
    );
  }
}

/// The last request landed.
class _Approved extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('cook-settings-approved'),
      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.successBg,
        borderRadius: AppRadius.mdAll,
      ),
      child: Text(
        context.l10n.t('kitchenChangeApproved'),
        style: AppTextStyles.body13(AppColors.success),
      ),
    );
  }
}

/// The way into her hours, from her settings.
///
/// A row, not a section: the hours have their own save, and a save inside a form
/// that already has one is how a cook loses an edit she made ten seconds ago.
/// The subtitle carries the week so she can read it without opening anything.
class _HoursLink extends ConsumerWidget {
  const _HoursLink({required this.kitchenId});

  final String kitchenId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<KitchenHours>> hours =
        ref.watch(myKitchenHoursProvider(kitchenId));
    final List<KitchenHours> week = hours.valueOrNull ?? const <KitchenHours>[];
    // A read that has not answered is not a «no»: while it is loading the row
    // shows no subtitle at all, and an empty week is the only thing allowed to
    // say «مفيش مواعيد لسه».
    final String? summary = hours.isLoading
        ? null
        : week.isEmpty
            ? context.l10n.t('cookHoursNone')
            : '${Dates.minutesOfDay(week.first.opensMinutes)} — '
                '${Dates.minutesOfDay(week.first.closesMinutes)}';
    return InkWell(
      key: const ValueKey<String>('cook-settings-hours-link'),
      onTap: () => context.push(AppRoutes.cookHours),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s12),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(context.l10n.t('cookHoursTitle'),
                      style: AppTextStyles.body13Strong(AppColors.textPrimary)),
                  if (summary != null) ...<Widget>[
                    AppSpacing.h4,
                    Text(summary,
                        style:
                            AppTextStyles.caption11(AppColors.textSecondary)),
                  ],
                ],
              ),
            ),
            const Icon(Icons.chevron_left_rounded, size: 20),
          ],
        ),
      ),
    );
  }
}

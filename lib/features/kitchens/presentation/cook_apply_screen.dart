import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/numbers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/environment.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/di/app_providers.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/services/location_service.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../docs/data/documents_repository.dart';
import '../../docs/domain/role_document_specs.dart';
import '../../docs/domain/entities/captain_document.dart';
import '../../rides/data/address_search_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/map_canvas.dart';
import '../../../core/widgets/state_views.dart';
import '../data/kitchen_repository.dart';
import '../domain/entities/kitchen_models.dart';
import '../providers/kitchen_providers.dart';
import 'widgets/kitchen_widgets.dart';

/// `/kitchens/apply` — the form a woman fills to open a kitchen.
///
/// It is the one public screen in the app: the link can be sent on WhatsApp and
/// opened without an account, because the woman this is for is not a rider and
/// asking her to register first would lose her. It asks for five things and no
/// more, it addresses nobody in particular — the form is public, and the person
/// filling it may be a man or a woman — and it says the one thing anyone needs
/// to hear before typing an area: the address is never shown to a customer.
class CookApplyScreen extends ConsumerStatefulWidget {
  const CookApplyScreen({super.key});

  static const String screenKey = 'cook-apply-screen';

  @override
  ConsumerState<CookApplyScreen> createState() => _CookApplyScreenState();
}

class _CookApplyScreenState extends ConsumerState<CookApplyScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _area = TextEditingController();
  final TextEditingController _cooks = TextEditingController();
  final TextEditingController _street = TextEditingController();

  /// The pin she dropped. Both null until she taps the map; the draft refuses to
  /// send without them, because a kitchen with no point can never be dispatched.
  GeoPoint? _pin;

  /// The way in that is not a map: a woman on a phone should not have to pan
  /// around her own neighbourhood to find her street. The field searches the
  /// same Nominatim service the customer's address picker uses, so the app has
  /// one geocoder and not two that disagree, and the button asks the phone for
  /// her position instead of making her hunt for it.
  final TextEditingController _search = TextEditingController();
  final AddressSearchService _searchService = AddressSearchService();
  final LocationService _locationService = LocationService();
  List<SearchResult> _results = const <SearchResult>[];
  bool _searching = false;
  bool _locating = false;

  /// Set when the phone would not give a position, so she is told why the button
  /// did nothing instead of tapping it again.
  bool _locationFailed = false;

  final List<String> _photoUrls = <String>[];

  /// Her own photograph, separate from the food. Optional on purpose: a woman
  /// who does not want her face on the internet can still open a kitchen, and
  /// her page falls back to the cover.
  String? _portraitUrl;
  bool _submitting = false;

  /// A pick or upload is running. The tile shows the spinner and stops taking
  /// taps, so a slow connection cannot queue the same photo three times.
  bool _uploadingPhoto = false;

  /// Her national ID, one path per side, and which side is uploading. The
  /// paper itself lives in the documents table; this only says what the form
  /// has already sent, so the tile can show «اترفعت».
  final Map<String, String?> _idPaths = <String, String?>{'front': null, 'back': null};
  String? _uploadingIdSide;
  bool _uploadingPortrait = false;

  /// A pin moved and the geocoder is being asked what is there.
  bool _resolvingAddress = false;

  /// The geocoder had nothing for the last pin. The field is empty and says so,
  /// because a stale address next to a new pin is two places at once.
  bool _addressLookupFailed = false;

  /// True when everything the server requires is present, including the pin.
  bool get _ready =>
      _draft.firstProblem == null &&
      (_declarationText == null || _declarationAccepted);

  KitchenApplicationDraft get _draft => KitchenApplicationDraft(
        fullName: _name.text,
        phone: _phone.text,
        area: _area.text,
        cooks: _cooks.text,
        photoUrls: _photoUrls,
        streetAddress: _street.text,
        lat: _pin?.lat,
        lng: _pin?.lng,
      );
  bool _sent = false;
  String? _error;

  /// The declaration's words, read from the server, and whether she accepted
  /// them. Both stay null/false when the matrix does not ask a cook for one.
  String? _declarationText;
  bool _declarationAccepted = false;

  /// Rebuilds the button and the «still missing» line as she types. Without it
  /// the line keeps naming whatever was empty on the first frame.
  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  /// Which field the error belongs to, so the sentence sits under the field she
  /// has to fix rather than at the bottom of the form.
  String? _errorField;

  /// Every pin move rewrites «عنوان البيت».
  ///
  /// A pin and an address describing two different places is the worst state
  /// this form can be in: the captain drives to the pin, the operator reads the
  /// address, and neither is wrong on its own. So the field is emptied the
  /// moment the pin moves — a stale address is worse than an empty one, because
  /// it looks like an answer — then filled with what the geocoder says, or left
  /// empty with a sentence when the geocoder has nothing.
  Future<void> _pinMoved(GeoPoint point) async {
    setState(() {
      _pin = point;
      _street.clear();
      _addressLookupFailed = false;
      _resolvingAddress = true;
      if (_errorField == 'location') {
        _error = null;
        _errorField = null;
      }
    });
    final String? address = await ref
        .read(kitchenLocationServiceProvider)
        .reverseGeocodeOrNull(point.lat, point.lng);
    if (!mounted) return;
    setState(() {
      _resolvingAddress = false;
      if (address == null || address.trim().isEmpty) {
        _addressLookupFailed = true;
      } else {
        _street.text = address.trim();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    for (final TextEditingController controller in <TextEditingController>[
      _name,
      _phone,
      _area,
      _street,
      _cooks,
    ]) {
      controller.addListener(_onFieldChanged);
    }
    _loadDeclaration();
  }

  /// Asks the matrix whether a cook owes a declaration, and the server for the
  /// words of the version this build shows.
  ///
  /// Both answers are needed. The row without the words is a checkbox over
  /// nothing; the words without the row is a rule the matrix does not have, and
  /// the form is not where a rule is invented. If either is missing the section
  /// does not appear and the application is not blocked on it.
  Future<void> _loadDeclaration() async {
    try {
      final Map<UserRole, List<RoleDocumentSpec>> papers =
          await ref.read(documentsRepositoryProvider).requiredPapers();
      final List<RoleDocumentSpec> owed =
          papers[UserRole.cook] ?? const <RoleDocumentSpec>[];
      final bool asks = owed
          .any((RoleDocumentSpec s) => s.kind == DocumentKind.foodSafetyDeclaration);
      if (!asks) return;
      final String? text = await ref
          .read(kitchenRepositoryProvider)
          .declarationText(kCookDeclarationVersion);
      if (!mounted || text == null || text.trim().isEmpty) return;
      setState(() => _declarationText = text);
    } catch (_) {
      // No matrix, no server, no connection: no section, and no invented words.
    }
  }

  /// The label for one missing code, short enough to sit in a sentence.
  String _missingLabel(BuildContext context, String code) => switch (code) {
        'missing_name' => context.l10n.t('cookNameLabel'),
        'invalid_phone' => context.l10n.t('cookPhoneLabel'),
        'missing_area' => context.l10n.t('cookAreaLabel'),
        'missing_address' => context.l10n.t('cookAddressLabel'),
        'missing_location' || 'invalid_location' => context.l10n.t('cookLocationLabel'),
        'missing_cooks' => context.l10n.t('cookFieldCooks'),
        _ => '',
      };

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    _phone.dispose();
    _area.dispose();
    _cooks.dispose();
    _street.dispose();
    super.dispose();
  }

  /// One side of her national ID: compressed and uploaded to the private
  /// documents bucket by the documents repository, then saved as the paper the
  /// cook role owes. Nothing here blocks the application — the kitchen simply
  /// stays a draft until the paper is approved.
  Future<void> _pickId(DocumentSide side) async {
    final String key = side.name;
    setState(() => _uploadingIdSide = key);
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null) return;
      final DocumentsRepository docs = ref.read(documentsRepositoryProvider);
      final String path = await docs.uploadDocument(
        kind: DocumentKind.nationalId,
        side: side,
        file: picked,
      );
      await docs.saveDocument(
        kind: DocumentKind.nationalId,
        side: side,
        storagePath: path,
        role: UserRole.cook,
      );
      if (mounted) setState(() => _idPaths[key] = path);
    } catch (_) {
      if (mounted) setState(() => _error = 'generic');
    } finally {
      if (mounted) setState(() => _uploadingIdSide = null);
    }
  }

  /// Uploads one photo to the public `kitchen-photos` bucket and returns its
  /// URL. A failed upload drops the photo and keeps the form usable — a woman on
  /// a weak connection must still be able to send the rest.
  Future<void> _pickPhoto() async {
    setState(() => _uploadingPhoto = true);
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null) return;
      final Uint8List bytes = await picked.readAsBytes();
      if (!EnvironmentConfig.useBackend) return;
      final SupabaseClient? client = ref.read(supabaseClientProvider);
      if (client == null) return;
      // A random name, never the file's own: the bucket is public to read, and
      // a photo called `sanaa-kitchen.jpg` would carry her name into a URL. The
      // extension is clamped to the three types the bucket accepts, so the
      // declared content type and the stored object always agree.
      final String rawExtension = picked.name.contains('.')
          ? picked.name.split('.').last.toLowerCase()
          : 'jpg';
      final String extension = <String>['jpg', 'jpeg', 'png', 'webp'].contains(rawExtension)
          ? rawExtension
          : 'jpg';
      final String contentType = switch (extension) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      final String path = 'applications/${const Uuid().v4()}.$extension';
      await client.storage.from('kitchen-photos').uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(upsert: false, contentType: contentType),
          );
      final String url = client.storage.from('kitchen-photos').getPublicUrl(path);
      if (mounted) setState(() => _photoUrls.add(url));
    } catch (_) {
      if (mounted) setState(() => _error = 'generic');
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  /// The portrait picker: one photo, replacing whatever was there. Same bucket,
  /// same random name, so her face never carries her name into a URL either.
  Future<void> _pickPortrait() async {
    setState(() => _uploadingPortrait = true);
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1200,
      );
      if (picked == null) return;
      final Uint8List bytes = await picked.readAsBytes();
      if (!EnvironmentConfig.useBackend) return;
      final SupabaseClient? client = ref.read(supabaseClientProvider);
      if (client == null) return;
      final String rawExtension = picked.name.contains('.')
          ? picked.name.split('.').last.toLowerCase()
          : 'jpg';
      final String extension = <String>['jpg', 'jpeg', 'png', 'webp'].contains(rawExtension)
          ? rawExtension
          : 'jpg';
      final String contentType = switch (extension) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      final String path = 'portraits/${const Uuid().v4()}.$extension';
      await client.storage.from('kitchen-photos').uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(upsert: false, contentType: contentType),
          );
      final String url = client.storage.from('kitchen-photos').getPublicUrl(path);
      if (mounted) setState(() => _portraitUrl = url);
    } catch (_) {
      if (mounted) setState(() => _error = 'generic');
    } finally {
      if (mounted) setState(() => _uploadingPortrait = false);
    }
  }

  /// Puts the pin down and closes the suggestion list. Her street field is only
  /// filled when she has not written one, so a search never overwrites her own
  /// words with a geocoder's.
  void _pinAt(GeoPoint point, {String? address}) {
    setState(() {
      _pin = point;
      _results = const <SearchResult>[];
      _search.clear();
      _locationFailed = false;
      if (_errorField == 'location') _error = null;
      final String? line = address?.trim();
      if (line != null && line.isNotEmpty && _street.text.trim().isEmpty) {
        _street.text = line;
      }
    });
  }

  /// Typing does nothing but clear a stale list.
  ///
  /// This was an 800 ms autocomplete — the same pattern the customer's picker
  /// used, and the public Nominatim forbids client-side autocomplete outright.
  /// The cook asks: type, then the keyboard's search key, one request.
  void _onSearchChanged(String value) {
    final String query = value.trim();
    if (query.length < 3 && (_results.isNotEmpty || _searching)) {
      setState(() {
        _results = const <SearchResult>[];
        _searching = false;
      });
    }
  }

  void _submitSearch(String value) {
    final String query = value.trim();
    if (query.length < 3) return;
    unawaited(_runSearch(query));
  }

  Future<void> _runSearch(String query) async {
    setState(() => _searching = true);
    final List<SearchResult> found = await _searchService.searchOnce(query);
    if (!mounted) return;
    setState(() {
      _results = found;
      _searching = false;
    });
  }

  Future<void> _useMyLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationFailed = false;
    });
    try {
      final GeoPoint point = await _locationService.currentPosition();
      if (!mounted) return;
      setState(() => _locating = false);
      _pinAt(point);
    } catch (_) {
      // Denied, GPS off, or outside Egypt: one sentence, and the map and the
      // search are both still there to use instead.
      if (!mounted) return;
      setState(() {
        _locating = false;
        _locationFailed = true;
      });
    }
  }

  Future<void> _submit() async {
    final KitchenApplicationDraft draft = KitchenApplicationDraft(
      fullName: _name.text,
      phone: _phone.text,
      area: _area.text,
      cooks: _cooks.text,
      streetAddress: _street.text,
      lat: _pin?.lat,
      lng: _pin?.lng,
      photoUrls: _photoUrls,
      cookPortraitUrl: _portraitUrl,
    );
    final String? problem = draft.firstProblem;
    if (problem != null) {
      setState(() {
        _error = problem;
        _errorField = KitchenApplicationDraft.fieldFor(problem);
      });
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final String applicationId =
          await ref.read(kitchenRepositoryProvider).submitApplication(draft);
      if (_declarationText != null) {
        try {
          await ref
              .read(kitchenRepositoryProvider)
              .recordDeclaration(kCookDeclarationVersion,
                  applicationId: applicationId);
        } catch (_) {
          // The application exists; the acceptance does not. Saying «تم» here
          // would be a lie about a record the kitchen is judged by, so she is
          // told the truth instead.
          if (mounted) setState(() => _error = 'declaration_not_recorded');
        }
      }
      if (!mounted) return;
      // The role sheet and the drawer read `kitchenOwnerStatusProvider`, which
      // had already answered `none` before she applied. Without this the answer
      // stays cached: the sheet still offers «كن طبّاخ» and her application is
      // invisible on her own phone while the panel holds it under «طلبات جديدة».
      ref.invalidate(kitchenOwnerStatusProvider);
      setState(() {
        _submitting = false;
        _sent = true;
      });
    } on KitchenException catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = error.code;
          _errorField = KitchenApplicationDraft.fieldFor(error.code);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = 'generic';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>(CookApplyScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('cookApplyTitle')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: _sent
            ? EmptyState(
                title: context.l10n.t('cookSubmittedTitle'),
                message: context.l10n.t('cookSubmittedBody'),
                icon: Icons.check_circle_outline_rounded,
              )
            : ListView(
                padding: AppSpacing.page,
                children: <Widget>[
                  // The paragraph lines up with the text inside the cards below,
                  // not with their border. Flush at the page margin it read as
                  // slipping off the right edge, because every other line on the
                  // form starts 16 further in.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
                    child: Text(
                      context.l10n.t('cookApplyIntro'),
                      key: const ValueKey<String>('cook-apply-intro'),
                      textAlign: TextAlign.start,
                      style: AppTextStyles.body13(),
                    ),
                  ),
                  AppSpacing.h12,
                  AppCard(
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.lock_outline_rounded, color: AppColors.primary, size: 20),
                        AppSpacing.w12,
                        Expanded(
                          child: Text(
                            context.l10n.t('cookApplyPrivacy'),
                            key: const ValueKey<String>('cook-privacy-note'),
                            style: AppTextStyles.caption11(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.h16,
                  AppTextField(
                    controller: _name,
                    label: context.l10n.t('cookNameLabel'),
                    fieldKey: const ValueKey<String>('cook-name'),
                    textInputAction: TextInputAction.next,
                  ),
                  AppTextField(
                    controller: _phone,
                    label: context.l10n.t('cookPhoneLabel'),
                    fieldKey: const ValueKey<String>('cook-phone'),
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                  ),
                  AppTextField(
                    controller: _area,
                    label: context.l10n.t('cookAreaLabel'),
                    hint: context.l10n.t('cookAreaHint'),
                    fieldKey: const ValueKey<String>('cook-area'),
                    textInputAction: TextInputAction.next,
                  ),
                  AppTextField(
                    controller: _street,
                    label: context.l10n.t('cookAddressLabel'),
                    hint: context.l10n.t('cookAddressHint'),
                    fieldKey: const ValueKey<String>('cook-street'),
                    textInputAction: TextInputAction.next,
                  ),
                  if (_resolvingAddress) ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      context.l10n.t('cookAddressFetching'),
                      key: const ValueKey<String>('cook-address-fetching'),
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ],
                  if (_addressLookupFailed) ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      context.l10n.t('cookAddressLookupFailed'),
                      key: const ValueKey<String>('cook-address-lookup-failed'),
                      style: AppTextStyles.caption11(AppColors.warning),
                    ),
                  ],
                  if (_errorField == 'address') ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      kitchenErrorText(context, _error),
                      key: const ValueKey<String>('cook-address-error'),
                      style: AppTextStyles.caption11(AppColors.danger),
                    ),
                  ],
                  AppSpacing.h16,
                  Text(
                    context.l10n.t('cookLocationLabel'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                  AppSpacing.h4,
                  Text(
                    context.l10n.t('cookLocationHint'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                  AppSpacing.h8,
                  AppTextField(
                    controller: _search,
                    label: context.l10n.t('cookLocationSearchLabel'),
                    hint: context.l10n.t('cookLocationSearchHint',
                        <String, Object?>{'n': Numbers.number(3)}),
                    fieldKey: const ValueKey<String>('cook-location-search'),
                    textInputAction: TextInputAction.search,
                    prefixIcon: Icons.search_rounded,
                    onChanged: _onSearchChanged,
                    onSubmitted: _submitSearch,
                  ),
                  if (_searching) ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      context.l10n.t('picker_searching'),
                      key: const ValueKey<String>('cook-location-searching'),
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ],
                  if (_results.isNotEmpty) ...<Widget>[
                    AppSpacing.h4,
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: <Widget>[
                          for (final SearchResult result in _results)
                            InkWell(
                              key: ValueKey<String>('cook-location-result-${result.lat}-${result.lng}'),
                              onTap: () => _pinAt(
                                GeoPoint(lat: result.lat, lng: result.lng),
                                address: result.address ?? result.displayName,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s12,
                                  vertical: AppSpacing.s10,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    const Icon(Icons.place_outlined, size: 16),
                                    AppSpacing.w8,
                                    Expanded(
                                      child: Text(
                                        result.displayName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.caption11(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  AppSpacing.h8,
                  OutlinedButton.icon(
                    key: const ValueKey<String>('cook-use-my-location'),
                    onPressed: _locating ? null : _useMyLocation,
                    icon: const Icon(Icons.my_location_rounded, size: 18),
                    label: Text(
                      _locating
                          ? context.l10n.t('picker_searching')
                          : context.l10n.t('picker_my_location'),
                    ),
                  ),
                  if (_locationFailed) ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      context.l10n.t('cookLocationFailed'),
                      key: const ValueKey<String>('cook-location-failed'),
                      style: AppTextStyles.caption11(AppColors.danger),
                    ),
                  ],
                  AppSpacing.h8,
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpacing.s12),
                    child: MapCanvas(
                      key: const ValueKey<String>('cook-pin-map'),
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
                        Icon(Icons.check_circle_rounded, size: 16, color: AppColors.success),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            // No coordinates: they were a debug line in front of
                            // a cook. The address she can check is above.
                            context.l10n.t('cookLocationChosen'),
                            key: const ValueKey<String>('cook-pin-chosen'),
                            style: AppTextStyles.caption11(AppColors.success),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_errorField == 'location') ...<Widget>[
                    AppSpacing.h4,
                    Text(
                      kitchenErrorText(context, _error),
                      key: const ValueKey<String>('cook-location-error'),
                      style: AppTextStyles.caption11(AppColors.danger),
                    ),
                  ],
                  AppSpacing.h16,
                  AppTextField(
                    controller: _cooks,
                    label: context.l10n.t('cookCooksLabel'),
                    hint: context.l10n.t('cookCooksHint'),
                    fieldKey: const ValueKey<String>('cook-cooks'),
                    maxLines: 3,
                  ),
                  AppSpacing.h16,
                  Text(
                    context.l10n.t('cookPhotosLabel'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                  AppSpacing.h8,
                  Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s8,
                    children: <Widget>[
                      for (final String url in _photoUrls)
                        KitchenImage(url: url, height: 72, width: 72, radius: 12),
                      // The empty box is the button, not a chip beside it.
                      KitchenPhotoTile(
                        tileKey: const ValueKey<String>('cook-add-photo'),
                        label: context.l10n.t('cookAddPhoto'),
                        busy: _uploadingPhoto,
                        onTap: _pickPhoto,
                      ),
                    ],
                  ),
                  AppSpacing.h4,
                  Text(
                    context.l10n.t('cookPhotoHint'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                  AppSpacing.h16,
                  Text(
                    context.l10n.t('cookPortraitLabel'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                  AppSpacing.h8,
                  Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      // One target: the circle. It holds her photograph when
                      // there is one and the empty slot when there is not, and
                      // both open the picker.
                      KitchenPhotoTile(
                        tileKey: const ValueKey<String>('cook-add-portrait'),
                        url: _portraitUrl,
                        radius: 36,
                        icon: Icons.person_outline_rounded,
                        // No words inside a 72 circle: «ضيفي صورتك» wraps to two
                        // lines and touches both edges. The section heading
                        // above already says «صورتك».
                        semanticsLabel: context.l10n.t('cookAddPortrait'),
                        busy: _uploadingPortrait,
                        onTap: _pickPortrait,
                      ),
                    ],
                  ),
                  AppSpacing.h4,
                  Text(
                    context.l10n.t('cookPortraitHint'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                  AppSpacing.h24,
                  // Her papers. The cook role requires her national ID on both
                  // sides, and her kitchen stays a draft until it is approved —
                  // so the form asks for it here rather than sending her to
                  // «مستنداتي» to find the first thing her role needs.
                  Text(
                    context.l10n.t('cookIdSection'),
                    style: AppTextStyles.h4(AppColors.textPrimary),
                  ),
                  AppSpacing.h4,
                  Text(
                    context.l10n.t('cookIdHint'),
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                  AppSpacing.h8,
                  _IdTile(
                    tileKey: const ValueKey<String>('cook-id-front'),
                    label: context.l10n.t('cookIdFront'),
                    uploaded: _idPaths['front'] != null,
                    busy: _uploadingIdSide == 'front',
                    onTap: () => _pickId(DocumentSide.front),
                  ),
                  AppSpacing.h8,
                  _IdTile(
                    tileKey: const ValueKey<String>('cook-id-back'),
                    label: context.l10n.t('cookIdBack'),
                    uploaded: _idPaths['back'] != null,
                    busy: _uploadingIdSide == 'back',
                    onTap: () => _pickId(DocumentSide.back),
                  ),
                  if (_declarationText != null) ...<Widget>[
                    AppSpacing.h16,
                    Text(
                      context.l10n.t('cookDeclarationTitle'),
                      style: AppTextStyles.h4(AppColors.textPrimary),
                    ),
                    AppSpacing.h8,
                    AppCard(
                      padding: const EdgeInsets.all(AppSpacing.s12),
                      child: Text(
                        _declarationText!,
                        key: const ValueKey<String>('cook-declaration-text'),
                        style: AppTextStyles.body13(AppColors.textPrimary),
                      ),
                    ),
                    AppSpacing.h4,
                    InkWell(
                      key: const ValueKey<String>('cook-declaration-accept'),
                      onTap: () => setState(
                          () => _declarationAccepted = !_declarationAccepted),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Checkbox(
                            value: _declarationAccepted,
                            onChanged: (bool? value) => setState(
                                () => _declarationAccepted = value ?? false),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: AppSpacing.s12),
                              child: Text(
                                context.l10n.t('cookDeclarationAccept'),
                                style: AppTextStyles.body13(AppColors.textPrimary),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!_declarationAccepted)
                      Text(
                        context.l10n.t('cookDeclarationMissing'),
                        key: const ValueKey<String>('cook-declaration-missing'),
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                  ],
                  if (_error != null && _errorField == null) ...<Widget>[
                    AppSpacing.h12,
                    Text(
                      kitchenErrorText(context, _error),
                      key: const ValueKey<String>('cook-error'),
                      style: AppTextStyles.caption11(AppColors.danger),
                    ),
                  ],
                  AppSpacing.h24,
                  // The server refuses without an address and a pin; the button
                  // agrees with it instead of letting her fill the form, tap, and
                  // be told no. `_ready` is the same check the draft runs.
                  PrimaryButton(
                    key: const ValueKey<String>('cook-submit'),
                    label: _submitting
                        ? context.l10n.t('cookSubmitting')
                        : context.l10n.t('cookSubmit'),
                    loading: _submitting,
                    onPressed: _submitting || !_ready ? null : _submit,
                  ),
                  // What is actually missing, in the order she fills it. A
                  // disabled button with a wrong reason is the worst version of
                  // this: she fixes what it names, taps, and nothing happens.
                  if (!_ready) ...<Widget>[
                    AppSpacing.h8,
                    Text(
                      context.l10n.t('cookFormMissing', <String, Object?>{
                        'fields': _draft.problems
                            .map((String code) => _missingLabel(context, code))
                            .where((String label) => label.isNotEmpty)
                            .join('، '),
                      }),
                      key: const ValueKey<String>('cook-form-incomplete'),
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  AppSpacing.h32,
                ],
              ),
      ),
    );
  }
}

/// One side of her national ID: a line that says which side it is, whether it
/// has been uploaded, and a spinner while it is on its way.
class _IdTile extends StatelessWidget {
  const _IdTile({
    required this.tileKey,
    required this.label,
    required this.uploaded,
    required this.busy,
    required this.onTap,
  });

  final Key tileKey;
  final String label;
  final bool uploaded;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: tileKey,
      onTap: busy ? null : onTap,
      borderRadius: AppRadius.mdAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
        child: Row(
          children: <Widget>[
            Icon(
              uploaded ? Icons.verified_rounded : Icons.badge_outlined,
              color: uploaded ? AppColors.accent : AppColors.textSecondary,
            ),
            const SizedBox(width: AppSpacing.s8),
            Expanded(
              child: Text(label, style: AppTextStyles.body13(AppColors.textPrimary)),
            ),
            if (busy)
              const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Text(
                uploaded
                    ? context.l10n.t('cookIdUploaded')
                    : context.l10n.t('cookIdTap'),
                style: AppTextStyles.caption11(
                  uploaded ? AppColors.accent : AppColors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

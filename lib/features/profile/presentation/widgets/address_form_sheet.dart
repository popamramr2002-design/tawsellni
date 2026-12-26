import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/buttons.dart';
import '../../../rides/domain/entities/ride_models.dart';
import '../../../rides/data/address_search_service.dart';
import '../../../rides/presentation/widgets/location_picker_sheet.dart';
import '../../../rides/providers/ride_providers.dart' show locationServiceProvider;
import '../../data/address_book_store.dart';
import '../../data/contact_phones_store.dart';
import '../../domain/entities/contact_phone.dart';
import '../../domain/entities/delivery_address.dart';
import '../../../../core/l10n/app_ar_strings.dart';

/// Arabic copy for the address book, read from the generated string map so no
/// new literal enters the i18n baseline.
String _copy(String key) => kArabicStrings[key] ?? key;

/// A sentence that carries the address limit: the number comes from the panel
/// (`DeliveryAddress.maxAddresses`), never from a literal in this file.
String _copyLimit(String key) =>
    _copy(key).replaceAll('{n}', '${DeliveryAddress.maxAddresses}');

/// Opens the address form for a new address or for editing [existing].
///
/// Returns the saved address, or `null` when the sheet was dismissed. The caller
/// owns what happens next: the address book screen refreshes from the provider,
/// and the checkout simply selects what came back, so adding an address never
/// costs the cart.
Future<DeliveryAddress?> showAddressFormSheet(
  BuildContext context, {
  DeliveryAddress? existing,
}) {
  return showModalBottomSheet<DeliveryAddress>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext context) => AddressFormSheet(existing: existing),
  );
}

/// The form that writes one address.
///
/// Field order follows how a driver asks: area, street, building, then floor and
/// apartment, then the landmark — the line that actually finds the door in
/// Egypt — and finally which of the rider's numbers the driver should call.
/// What a readable address says, in the form's own fields.
///
/// «12 شارع 9، المعادي» is building 12, street «شارع 9», area «المعادي». Each
/// field is filled on its own: the pin helps him type less, it does not argue
/// with what he already wrote, and nothing here overwrites typed text.
/// The address text of a picked place, or `null` when there is none to read.
///
/// A picker with no name for a point answers [kUnnamedPlaceLabel], and an empty
/// label is no better. Both are "nothing" here: the form says the map could not
/// read the address and lets the person type, instead of filling «اسم الشارع»
/// with a sentence about a map.
String? readableAddressOrNull(String? label) {
  final String text = (label ?? '').trim();
  if (text.isEmpty || text == kUnnamedPlaceLabel) return null;
  return text;
}

({String street, String area, String? building}) addressPartsFrom(
  String readable, {
  String governorateName = '',
}) {
  final List<String> parts = readable
      .split(RegExp(r'[،,]'))
      .map((String part) => part.trim())
      .where((String part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return (street: '', area: governorateName.trim(), building: null);
  // A leading number is the building: «12 شارع 9، المعادي».
  //
  // Geocoders write it two ways — «12 شارع السودان، فيصل» and «12، شارع السودان،
  // فيصل» — and the second one used to leave the street as «12» and the area as
  // the street. A part that is only a house number is consumed, not kept.
  String? building;
  final Match? leading = RegExp(r'^(\d{1,4})\b').firstMatch(parts.first);
  if (leading != null) {
    building = leading.group(1);
    final String rest = parts.first.substring(leading.end).trim();
    if (rest.isNotEmpty) {
      parts[0] = rest;
    } else if (parts.length > 1) {
      parts.removeAt(0);
    }
  }
  final String street = parts.first;
  final String area = parts.length > 1
      ? parts[1]
      : (governorateName.trim().isNotEmpty ? governorateName.trim() : '');
  return (street: street, area: area, building: building);
}

class AddressFormSheet extends ConsumerStatefulWidget {
  const AddressFormSheet({super.key, this.existing});

  final DeliveryAddress? existing;

  @override
  ConsumerState<AddressFormSheet> createState() => _AddressFormSheetState();
}

class _AddressFormSheetState extends ConsumerState<AddressFormSheet> {
  late final TextEditingController _label;
  late final TextEditingController _area;
  late final TextEditingController _street;
  late final TextEditingController _building;
  late final TextEditingController _floor;
  late final TextEditingController _apartment;
  late final TextEditingController _landmark;

  String? _labelError;
  String? _areaError;
  String? _streetError;
  String? _buildingError;
  String? _floorError;
  String? _apartmentError;

  String _phone = '';
  double? _lat;
  double? _lng;

  /// The readable address the geocoder returned for the pin. Shown as text; the
  /// coordinates themselves are never printed anywhere on this sheet.
  String _readable = '';
  String? _pinNote;
  bool _pinBusy = false;
  bool _saving = false;
  String? _saveError;

  /// The OpenStreetMap lookups for this form; the same service the map picker
  /// uses, so one place decides what a point is called.
  late final AddressSearchService _searchService = AddressSearchService();

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final DeliveryAddress? existing = widget.existing;
    _label = TextEditingController(text: existing?.label ?? '');
    _area = TextEditingController(text: existing?.area ?? '');
    _street = TextEditingController(text: existing?.street ?? '');
    _building = TextEditingController(text: existing?.building ?? '');
    _floor = TextEditingController(text: existing?.floor ?? '');
    _apartment = TextEditingController(text: existing?.apartment ?? '');
    _landmark = TextEditingController(text: existing?.landmark ?? '');
    _phone = existing?.phone ?? '';
    _lat = existing?.lat;
    _lng = existing?.lng;
    _readable = existing?.formattedAddress ?? '';
  }


  /// A field and its own message, in the theme's danger colour. `AppTextField`
  /// takes a `FieldError` enum; these rules are more specific than the enum
  /// ("the building number needs a digit"), so the message is rendered here.
  Widget _withError(Widget field, String? message) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          field,
          if (message != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                top: AppSpacing.s4,
                start: AppSpacing.s4,
                end: AppSpacing.s4,
              ),
              child: Text(message, style: AppTextStyles.caption11(AppColors.danger)),
            ),
        ],
      );

  @override
  void dispose() {
    _label.dispose();
    _area.dispose();
    _street.dispose();
    _building.dispose();
    _floor.dispose();
    _apartment.dispose();
    _landmark.dispose();
    super.dispose();
  }

  /// Drops the pin, then asks the geocoder for the readable address of that
  /// point. A failure is said out loud and the address can still be typed: the
  /// pin is kept for navigation, and the form never fills itself with
  /// coordinates pretending to be an address.
  Future<void> _pickPin() async {
    final RidePlace? place = await showRideLocationPicker(
      context,
      title: _copy('addressFormPinSheetTitle'),
      mode: LocationPickerMode.any,
    );
    if (place == null || !mounted) return;
    setState(() {
      _lat = place.lat;
      _lng = place.lng;
      _pinBusy = true;
      _pinNote = null;
    });
    // Three sources, in the order that actually answers on a phone and in a
    // browser: the label the picker already carries, then OpenStreetMap (no key,
    // works on the web, the same service as the search box), then the device
    // geocoder. The picker's «موقع على الخريطة» is not a label — it is what the
    // picker says when it has none — so it is filtered out here, or it would be
    // typed into the street field as if it were an address.
    String? readable = readableAddressOrNull(place.label);
    readable ??= await _searchService.reverseOnce(place.lat, place.lng);
    readable ??= await ref.read(locationServiceProvider).reverseGeocodeOrNull(place.lat, place.lng);
    if (!mounted) return;
    setState(() {
      _pinBusy = false;
      _readable = readable ?? '';
      if (readable == null) {
        _pinNote = _copy('addressFormPinFailed');
        return;
      }
      _pinNote = _copy('addressFormPinOk');
      _fillFromAddress(readable, place.governorateName);
    });
  }

  /// Writes what the map said into the fields that are still empty.
  ///
  /// Each field is filled on its own: the old code needed area *and* street to be
  /// empty before it wrote anything, so a person who had typed one of them got
  /// nothing from the pin. Nothing already typed is overwritten — the pin helps
  /// him type less, it does not argue with him.
  void _fillFromAddress(String readable, String governorateName) {
    final ({String street, String area, String? building}) parts =
        addressPartsFrom(readable, governorateName: governorateName);
    if (_street.text.trim().isEmpty && parts.street.isNotEmpty) _street.text = parts.street;
    if (_area.text.trim().isEmpty && parts.area.isNotEmpty) _area.text = parts.area;
    if (_building.text.trim().isEmpty && parts.building != null) _building.text = parts.building!;
  }

  Future<void> _save() async {
    if (_saving) return;
    final DeliveryAddress draft = DeliveryAddress(
      id: widget.existing?.id ?? '',
      label: _label.text.trim(),
      area: _area.text.trim(),
      street: _street.text.trim(),
      building: _building.text.trim(),
      floor: _floor.text.trim(),
      apartment: _apartment.text.trim(),
      landmark: _landmark.text.trim(),
      lat: _lat,
      lng: _lng,
      formattedAddress: _readable,
      phone: _phone,
      isDefault: widget.existing?.isDefault ?? false,
    );
    final String? labelError = DeliveryAddress.validateLabel(draft.label);
    final String? areaError = DeliveryAddress.validateArea(draft.area);
    final String? streetError = DeliveryAddress.validateStreet(draft.street);
    final String? buildingError = DeliveryAddress.validateBuilding(draft.building);
    final String? floorError = DeliveryAddress.validateFloor(draft.floor);
    final String? apartmentError = DeliveryAddress.validateApartment(draft.apartment);
    final List<ContactPhone> phones = ref.read(contactPhonesProvider.notifier).all;
    final String phoneError = draft.phone.isEmpty
        ? (phones.isEmpty ? _copy('addressPhoneNeededBeforeSave') : _copy('addressPhoneRequired'))
        : (DeliveryAddress.validatePhone(draft.phone) ?? '');
    setState(() {
      _labelError = labelError;
      _areaError = areaError;
      _streetError = streetError;
      _buildingError = buildingError;
      _floorError = floorError;
      _apartmentError = apartmentError;
      _saveError = phoneError.isEmpty ? null : phoneError;
    });
    if (labelError != null ||
        areaError != null ||
        streetError != null ||
        buildingError != null ||
        floorError != null ||
        apartmentError != null ||
        phoneError.isNotEmpty) {
      return;
    }

    setState(() {
      _saving = true;
      _saveError = null;
    });
    final AddressBookWrite result = await ref.read(addressBookProvider.notifier).save(draft);
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case AddressBookWrite.saved:
        Navigator.of(context).pop(draft);
      case AddressBookWrite.limitReached:
        setState(() => _saveError =
            _copyLimit('addressLimitReached'));
      case AddressBookWrite.notFound:
        setState(() => _saveError = _copy('addressNotFound'));
      case AddressBookWrite.duplicateLabel:
        // The table refuses two rows with one label per rider; saying so here is
        // the difference between a sentence and a save that vanishes on upload.
        setState(() => _saveError = _copy('addressLabelTaken'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<ContactPhone> phones = ref.watch(contactPhonesProvider.notifier).all;
    // The chip's value must be the number as a person writes it, because the
    // sheet validates and stores the local shape: `user_addresses_phone_shape`
    // in the database accepts `01[0125]xxxxxxxx` and nothing else, and
    // `DeliveryAddress.validatePhone` holds the same rule. The account number is
    // stored internationally (`201000000000`), so handing `phone.number` to the
    // field made every save fail with «رقم الموبايل 11 رقم…» while the chip right
    // above it printed `01000000000` — the same value in two shapes, and the
    // field was comparing against the wrong one.
    if (_phone.isEmpty && phones.isNotEmpty) _phone = phones.first.displayNumber;
    final ThemeData theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      _isEdit ? _copy('addressFormTitleEdit') : _copy('addressFormTitleNew'),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('address-form-close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.s16,
                  AppSpacing.s8,
                  AppSpacing.s16,
                  AppSpacing.s16,
                ),
                children: <Widget>[
                  Text(_copy('addressFormNameHeading'), style: AppTextStyles.h4(AppColors.textPrimary)),
                  AppSpacing.h8,
                  Wrap(
                    spacing: AppSpacing.s8,
                    runSpacing: AppSpacing.s8,
                    children: <Widget>[
                      for (final String preset in DeliveryAddress.labelPresets)
                        ChoiceChip(
                          key: ValueKey<String>('address-form-label-$preset'),
                          label: Text(preset),
                          selected: _label.text.trim() == preset,
                          onSelected: (_) => setState(() {
                            _label.text = preset;
                            _labelError = null;
                          }),
                        ),
                    ],
                  ),
                  AppSpacing.h8,
                  _withError(AppTextField(
                    controller: _label,
                    label: _copy('addressFormNameHint'),
                    fieldKey: const ValueKey<String>('address-form-label'),
                    maxLength: 24,
                    onChanged: (_) => setState(() => _labelError = null),
                  ), _labelError),
                  AppSpacing.h12,
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(Icons.map_rounded, color: AppColors.primary, size: 18),
                            AppSpacing.w8,
                            Expanded(
                              child: Text(
                                _lat == null
                                    ? _copy('addressFormPinTitle')
                                    : _copy('addressFormPinSaved'),
                                style: AppTextStyles.body13Strong(AppColors.textPrimary),
                              ),
                            ),
                          ],
                        ),
                        if (_pinBusy) ...<Widget>[
                          AppSpacing.h8,
                          const LinearProgressIndicator(),
                        ],
                        if (_readable.isNotEmpty) ...<Widget>[
                          AppSpacing.h8,
                          Text(
                            _readable,
                            key: const ValueKey<String>('address-form-readable'),
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                        ],
                        if (_pinNote != null) ...<Widget>[
                          AppSpacing.h8,
                          Text(
                            _pinNote!,
                            key: const ValueKey<String>('address-form-pin-note'),
                            style: AppTextStyles.caption11(AppColors.textSecondary),
                          ),
                        ],
                        AppSpacing.h8,
                        OutlinedButton.icon(
                          key: const ValueKey<String>('address-form-pin'),
                          onPressed: _pinBusy ? null : _pickPin,
                          icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
                          label: Text(_lat == null ? _copy('addressFormPickPin') : _copy('addressFormChangePin')),
                        ),
                      ],
                    ),
                  ),
                  AppSpacing.h12,
                  _withError(AppTextField(
                    controller: _area,
                    label: _copy('addressFormArea'),
                    hint: _copy('addressFormAreaHint'),
                    fieldKey: const ValueKey<String>('address-form-area'),
                    onChanged: (_) => setState(() => _areaError = null),
                  ), _areaError),
                  AppSpacing.h12,
                  _withError(AppTextField(
                    controller: _street,
                    label: _copy('addressFormStreet'),
                    hint: _copy('addressFormStreetHint'),
                    fieldKey: const ValueKey<String>('address-form-street'),
                    onChanged: (_) => setState(() => _streetError = null),
                  ), _streetError),
                  AppSpacing.h12,
                  _withError(AppTextField(
                    controller: _building,
                    label: _copy('addressFormBuilding'),
                    hint: _copy('addressFormBuildingHint'),
                    keyboardType: TextInputType.text,
                    fieldKey: const ValueKey<String>('address-form-building'),
                    onChanged: (_) => setState(() => _buildingError = null),
                  ), _buildingError),
                  AppSpacing.h12,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: _withError(AppTextField(
                          controller: _floor,
                          label: _copy('addressFormFloor'),
                          hint: _copy('addressFormFloorHint'),
                          fieldKey: const ValueKey<String>('address-form-floor'),
                          onChanged: (_) => setState(() => _floorError = null),
                        ), _floorError),
                      ),
                      AppSpacing.w8,
                      Expanded(
                        child: _withError(AppTextField(
                          controller: _apartment,
                          label: _copy('addressFormApartment'),
                          hint: _copy('addressFormApartmentHint'),
                          fieldKey: const ValueKey<String>('address-form-apartment'),
                          onChanged: (_) => setState(() => _apartmentError = null),
                        ), _apartmentError),
                      ),
                    ],
                  ),
                  AppSpacing.h12,
                  AppTextField(
                    controller: _landmark,
                    label: _copy('addressFormLandmark'),
                    hint: _copy('addressFormLandmarkHint'),
                    fieldKey: const ValueKey<String>('address-form-landmark'),
                    maxLines: 2,
                  ),
                  AppSpacing.h12,
                  Text(_copy('addressFormPhoneHeading'), style: AppTextStyles.h4(AppColors.textPrimary)),
                  AppSpacing.h8,
                  if (phones.isEmpty)
                    // Grey, not red: this is a fact about the account, not a
                    // mistake the person has made. Red before he has touched
                    // anything tells him he is wrong on a form he just opened.
                    Text(
                      _copy('addressFormPhoneEmpty'),
                      key: const ValueKey<String>('address-form-phone-empty'),
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    )
                  else
                    Wrap(
                      spacing: AppSpacing.s8,
                      runSpacing: AppSpacing.s8,
                      children: <Widget>[
                        for (final ContactPhone phone in phones)
                          ChoiceChip(
                            key: ValueKey<String>('address-form-phone-${phone.number}'),
                            label: Text('${phone.label} · ${phone.displayNumber}'),
                            selected: _phone == phone.displayNumber,
                            onSelected: (_) =>
                                setState(() => _phone = phone.displayNumber),
                          ),
                      ],
                    ),
                  if (_saveError != null) ...<Widget>[
                    AppSpacing.h12,
                    Text(
                      _saveError!,
                      key: const ValueKey<String>('address-form-error'),
                      style: AppTextStyles.caption11(AppColors.danger),
                    ),
                  ],
                  AppSpacing.h16,
                  PrimaryButton(
                    key: const ValueKey<String>('address-form-save'),
                    label: _isEdit ? _copy('addressFormSaveEdit') : _copy('addressFormSave'),
                    icon: Icons.check_rounded,
                    loading: _saving,
                    enabled: !_saving,
                    onPressed: _save,
                  ),
                  AppSpacing.h8,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A rounded container the address rows use, so the list and the form share one
/// look without a hard-coded colour anywhere.
BoxDecoration addressRowDecoration({Color? border}) => BoxDecoration(
      color: AppColors.surface,
      borderRadius: AppRadius.lgAll,
      border: Border.all(color: border ?? AppColors.border),
    );

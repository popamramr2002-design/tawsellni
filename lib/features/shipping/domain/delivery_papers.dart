import '../../../core/l10n/app_localizations.dart';
import '../../docs/domain/entities/captain_document.dart';

/// What a مندوب still owes before he can take a parcel, in his own words.
///
/// His rule: every error says what actually happened. «مش متاح» tells a courier
/// nothing he can act on, so the refusal names the paper — «مستنداتك ناقصة:
/// رخصة القيادة — أمامي» — and he knows what to photograph.
///
/// Only rows the admin marked required count. The list comes from
/// `role_required_documents`, so a paper the operator switched off can never
/// appear in this sentence.
String? missingDeliveryPapers(
  AppLocalizations l10n,
  RoleActivationState state,
) {
  final List<String> names = <String>[
    for (final RoleRequiredDoc doc in state.docs)
      if (doc.required &&
          (doc.status == DocumentStatus.missing ||
              doc.status == DocumentStatus.rejected))
        _name(l10n, doc.kind, doc.side),
  ];
  if (names.isEmpty) return null;
  return l10n.t('deliveryDocsMissing', <String, Object?>{
    'papers': names.join('، '),
  });
}

String _name(AppLocalizations l10n, DocumentKind kind, DocumentSide side) {
  final String name = l10n.t(kind.labelKey);
  return switch (side) {
    DocumentSide.single => name,
    DocumentSide.front => '$name — ${l10n.t('documentSideFront')}',
    DocumentSide.back => '$name — ${l10n.t('documentSideBack')}',
  };
}

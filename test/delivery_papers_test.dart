import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/core/l10n/app_ar_strings.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/shipping/domain/delivery_papers.dart';

/// A refusal a courier cannot act on is a dead end. These read the sentence the
/// ship-requests screen shows him when his papers are what is holding him back.
void main() {
  final AppLocalizations l10n =
      AppLocalizations(AppLocalizations.arabic, kArabicStrings);

  RoleActivationState state(List<RoleRequiredDoc> docs) =>
      RoleActivationState(role: 'delivery_agent', stage: RoleActivationStage.needsUpload, docs: docs);

  test('a missing required paper is named, with its side', () {
    final String? message = missingDeliveryPapers(
      l10n,
      state(<RoleRequiredDoc>[
        const RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single,
            DocumentStatus.approved),
        const RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front,
            DocumentStatus.missing),
      ]),
    );
    expect(message, isNotNull);
    expect(message, contains(l10n.t('docKind_driving_license')));
    expect(message, contains(l10n.t('documentSideFront')));
    // The approved paper is not in the sentence.
    expect(message, isNot(contains(l10n.t('docKind_selfie'))));
  });

  test('a rejected paper is named too, because he has to re-upload it', () {
    final String? message = missingDeliveryPapers(
      l10n,
      state(<RoleRequiredDoc>[
        const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.back,
            DocumentStatus.rejected),
      ]),
    );
    expect(message, contains(l10n.t('docKind_national_id')));
    expect(message, contains(l10n.t('documentSideBack')));
  });

  test('a paper the admin made optional never appears', () {
    final String? message = missingDeliveryPapers(
      l10n,
      state(<RoleRequiredDoc>[
        const RoleRequiredDoc(DocumentKind.drivingLicense, DocumentSide.front,
            DocumentStatus.missing,
            required: false),
      ]),
    );
    expect(message, isNull);
  });

  test('nothing missing says nothing, so the tap is not blocked', () {
    final String? message = missingDeliveryPapers(
      l10n,
      state(<RoleRequiredDoc>[
        const RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single,
            DocumentStatus.approved),
      ]),
    );
    expect(message, isNull);
  });

  test('every missing paper is listed, not just the first', () {
    final String? message = missingDeliveryPapers(
      l10n,
      state(<RoleRequiredDoc>[
        const RoleRequiredDoc(DocumentKind.selfie, DocumentSide.single,
            DocumentStatus.missing),
        const RoleRequiredDoc(DocumentKind.nationalId, DocumentSide.front,
            DocumentStatus.missing),
      ]),
    );
    expect(message, contains(l10n.t('docKind_selfie')));
    expect(message, contains(l10n.t('docKind_national_id')));
  });
}

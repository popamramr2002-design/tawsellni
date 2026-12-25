import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/di/app_providers.dart';
import '../../../../core/errors/app_exception.dart';
import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/settings/app_settings.dart';
import '../../../../core/utils/formatters.dart';
import '../../../auth/domain/entities/app_user.dart';
import '../../../docs/domain/entities/captain_document.dart';
import '../../../docs/domain/role_document_specs.dart';
import '../../../rides/providers/ride_providers.dart' show appSettingsProvider;
import '../../domain/entities/captain_models.dart';
import '../providers/captain_providers.dart';
import 'active_vehicle_gate.dart';

/// Why the switch refused to take him online, and where he can fix it.
class GoOnlineRefusal {
  const GoOnlineRefusal(this.reason, {this.actionLabel, this.route});

  /// The vehicle gate already said its piece in its own words.
  const GoOnlineRefusal.alreadySaid()
      : reason = '',
        actionLabel = null,
        route = null;

  /// The sentence, in his language.
  final String reason;

  /// The button that opens the screen that fixes it, when there is one.
  final String? actionLabel;
  final String? route;

  bool get hasWords => reason.isNotEmpty;
}

/// The document's name as the upload screen words it, with its side when it has
/// two. Every name comes from the ARB, like the rest of the app's copy.
String _documentLabel(BuildContext context, DocumentKind kind, DocumentSide side) {
  final String key = switch (kind) {
    DocumentKind.selfie => 'documentSelfie',
    DocumentKind.nationalId => 'documentNationalId',
    DocumentKind.passport => 'documentPassport',
    DocumentKind.policeRecord => 'documentPoliceRecord',
    DocumentKind.drivingLicense => 'documentDrivingLicense',
    DocumentKind.vehicleLicense => 'documentVehicleLicense',
    DocumentKind.vehiclePhoto => 'documentVehiclePhoto',
    DocumentKind.healthCertificate => 'documentHealthCertificate',
    DocumentKind.commercialLicense => 'documentCommercialLicense',
    DocumentKind.licenseGrade => 'documentLicenseGrade',
    DocumentKind.taxCard => 'documentTaxCard',
    DocumentKind.foodSafetyDeclaration => 'documentFoodSafetyDeclaration',
  };
  final String name = context.l10n.t(key);
  return switch (side) {
    DocumentSide.single => name,
    DocumentSide.front => '$name — ${context.l10n.t('documentSideFront')}',
    DocumentSide.back => '$name — ${context.l10n.t('documentSideBack')}',
  };
}

/// The four things a captain needs before the switch lets him work, in the
/// order he meets them: his papers, a verified vehicle, a position his offers
/// can be measured from, and a wallet above the floor the panel sets.
///
/// Returns null when he may go online. Every number here comes from the admin
/// panel or from the server; none of them is a constant in the app.
Future<GoOnlineRefusal?> captainGoOnlineRefusal(
  BuildContext context,
  WidgetRef ref,
) async {
  final CaptainProfile profile;
  try {
    profile = await ref.read(captainProfileProvider.future);
  } catch (error) {
    return GoOnlineRefusal(AppErrors.message(error));
  }

  // 1. His papers. `docsVerified` is the server's own answer to "are all the
  //    required papers approved", the selfie and a heavy class's extra papers
  //    among them. When it is false the app names what it can see is missing,
  //    so the sentence is actionable instead of "your documents are incomplete".
  if (!profile.docsVerified) {
    final DocumentSummary docs = await ref.read(documentsSummaryProvider.future);
    if (!context.mounted) return const GoOnlineRefusal.alreadySaid();
    final List<String> missing = <String>[];
    for (final (DocumentKind, DocumentSide, bool) entry in requiredRoleDocs(UserRole.captain)) {
      final DocumentKind kind = entry.$1;
      final DocumentSide requiredSide = entry.$2;
      if (docs.statusOf(kind, requiredSide) == DocumentStatus.approved) continue;
      missing.add(_documentLabel(context, kind, requiredSide));
    }
    if (missing.isEmpty) {
      return GoOnlineRefusal(
        context.l10n.t('captainGoOnlineDocsUnderReview'),
        actionLabel: context.l10n.t('captainGoOnlineDocsActionShort'),
        route: AppRoutes.onboarding,
      );
    }
    return GoOnlineRefusal(
      '${context.l10n.t('captainGoOnlineDocsMissingPrefix')}'
      '${missing.join('، ')}'
      '${context.l10n.t('captainGoOnlineDocsMissingSuffix')}',
      actionLabel: context.l10n.t('captainGoOnlineDocsAction'),
      route: AppRoutes.onboarding,
    );
  }

  // 2. A verified vehicle, chosen and active. Its own messages, its own sheet.
  if (!context.mounted) return const GoOnlineRefusal.alreadySaid();
  if (!await ensureActiveVehicle(context, ref)) {
    return const GoOnlineRefusal.alreadySaid();
  }

  // 3. A position. Distribution only reaches a captain whose location is fresh,
  //    so going online without one is going online invisible.
  bool locationReady;
  try {
    locationReady = await ref.read(captainLocationReadyProvider.future);
  } catch (_) {
    locationReady = false;
  }
  if (!locationReady) {
    if (!context.mounted) return const GoOnlineRefusal.alreadySaid();
    return GoOnlineRefusal(context.l10n.t('captainGoOnlineLocation'));
  }

  // 4. The wallet floor, as the panel sets it.
  final AppSettings settings =
      ref.read(appSettingsProvider).valueOrNull ?? AppSettings.defaults;
  final double floor = settings.captainMinWalletBalance;
  final double balance;
  try {
    balance = await ref.read(captainRepositoryProvider).walletBalance();
  } catch (error) {
    return GoOnlineRefusal(AppErrors.message(error));
  }
  if (balance <= floor) {
    if (!context.mounted) return const GoOnlineRefusal.alreadySaid();
    return GoOnlineRefusal(
      context.l10n.t('captainGoOnlineWalletLow', <String, Object?>{
        'balance': Money.format(balance),
        'floor': Money.format(floor),
      }),
      actionLabel: context.l10n.t('captainGoOnlineTopUp'),
      route: AppRoutes.captainWallet,
    );
  }

  return null;
}

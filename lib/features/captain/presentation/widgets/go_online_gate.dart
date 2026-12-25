import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/di/app_providers.dart';
import '../../../../core/errors/app_exception.dart';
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
/// two. Kept here as plain strings: the gate must not depend on a label getter
/// that lives in a widget-only import.
String _documentLabel(DocumentKind kind, DocumentSide side) {
  final String name = switch (kind) {
    DocumentKind.selfie => 'صورة شخصية',
    DocumentKind.nationalId => 'بطاقة الرقم القومي',
    DocumentKind.passport => 'جواز السفر',
    DocumentKind.policeRecord => 'شهادة حسن السير والسلوك',
    DocumentKind.drivingLicense => 'رخصة القيادة',
    DocumentKind.vehicleLicense => 'رخصة المركبة',
    DocumentKind.vehiclePhoto => 'صورة المركبة ولوحة الأرقام',
    DocumentKind.healthCertificate => 'الشهادة الصحية',
    DocumentKind.commercialLicense => 'السجل التجاري',
    DocumentKind.licenseGrade => 'درجة الرخصة',
  };
  return switch (side) {
    DocumentSide.single => name,
    DocumentSide.front => '$name — أمامي',
    DocumentSide.back => '$name — خلفي',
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
  //    so the sentence is actionable instead of «وثائقك ناقصة».
  if (!profile.docsVerified) {
    final DocumentSummary docs = await ref.read(documentsSummaryProvider.future);
    final List<String> missing = <String>[];
    for (final (DocumentKind, DocumentSide) entry in requiredRoleDocs(UserRole.captain)) {
      final DocumentKind kind = entry.$1;
      final DocumentSide requiredSide = entry.$2;
      if (docs.statusOf(kind, requiredSide) == DocumentStatus.approved) continue;
      missing.add(_documentLabel(kind, requiredSide));
    }
    if (missing.isEmpty) {
      return const GoOnlineRefusal(
        'وثائقك لسه في مراجعة الإدارة. أول ما تتعتمد تقدر تنزل تشتغل.',
        actionLabel: 'الوثائق',
        route: AppRoutes.onboarding,
      );
    }
    return GoOnlineRefusal(
      'قبل ما تنزل، لسه محتاج: ${missing.join('، ')}. ارفعها واستنى اعتماد الإدارة.',
      actionLabel: 'استكمال الوثائق',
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
    return const GoOnlineRefusal(
      'فعّل الموقع واسمح لعمهم يستخدمه، وتأكد إنه شغال. من غير موقعك مفيش طلبات هتوصلك.',
    );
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
    return GoOnlineRefusal(
      'رصيد محفظتك ${Money.format(balance)} والحد الأدنى ${Money.format(floor)}. '
      'اشحن المحفظة الأول عشان تنزل تشتغل.',
      actionLabel: 'روح اشحن',
      route: AppRoutes.captainWallet,
    );
  }

  return null;
}

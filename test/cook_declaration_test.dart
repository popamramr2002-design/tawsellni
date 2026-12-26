import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/di/app_providers.dart';
import 'package:tawsellni/core/l10n/app_localizations.dart';
import 'package:tawsellni/features/auth/domain/entities/app_user.dart';
import 'package:tawsellni/features/docs/data/documents_repository.dart';
import 'package:tawsellni/features/docs/domain/entities/captain_document.dart';
import 'package:tawsellni/features/docs/domain/role_document_specs.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/presentation/cook_apply_screen.dart';
import 'package:tawsellni/features/kitchens/providers/kitchen_providers.dart';

/// The declaration is asked for by the matrix, and the words are the server's.
///
/// Two things have to be true before a checkbox may appear over a legal text:
/// the matrix asks a cook for one, and the server holds the words of the version
/// this build shows. This test holds the form to both — and to showing nothing
/// at all when the matrix does not ask, because a form that invents a rule is
/// worse than one that has none.
class _AsksForDeclaration extends DocumentsRepository {
  _AsksForDeclaration() : super(client: null, demo: true, userId: 'u-cook');

  @override
  Future<Map<UserRole, List<RoleDocumentSpec>>> requiredPapers() async =>
      <UserRole, List<RoleDocumentSpec>>{
        UserRole.cook: const <RoleDocumentSpec>[
          RoleDocumentSpec(DocumentKind.foodSafetyDeclaration, DocumentSide.single),
        ],
      };
}

/// Demo mode has no server, so it holds no declaration words on purpose. This
/// fake stands in for the server: the words are the approved ones, and the form
/// must show exactly these and nothing else.
class _DemoWithDeclaration extends DemoKitchenRepository {
  @override
  Future<String?> declarationText(String version) async =>
      version == kCookDeclarationVersion ? _words : null;
}

const String _words =
    '\u0623\u0646\u0627 \u0645\u0633\u0626\u0648\u0644 \u0639\u0646 \u0646\u0638\u0627\u0641\u0629 \u0627\u0644\u0645\u0637\u0628\u062e\u060c '
    '\u0648\u0644\u0648 \u0623\u064a \u062d\u062f \u0627\u0634\u062a\u0643\u0649 \u0625\u0646\u0647 \u062a\u0639\u0628\u060c '
    '\u0647\u0628\u0644\u0651\u063a \u0627\u0644\u0625\u062f\u0627\u0631\u0629 \u0641\u0648\u0631\u064b\u0627 '
    '\u0648\u0647\u0648\u0642\u0641 \u0627\u0644\u0634\u063a\u0644 \u0644\u062d\u062f \u0645\u0627 \u0627\u0644\u0645\u0648\u0636\u0648\u0639 \u064a\u0628\u0627\u0646.';

Widget _screen({DocumentsRepository? documents}) => ProviderScope(
      overrides: <Override>[
        kitchenRepositoryProvider.overrideWithValue(_DemoWithDeclaration()),
        if (documents != null)
          documentsRepositoryProvider.overrideWithValue(documents),
      ],
      child: const MaterialApp(
        locale: Locale('ar', 'EG'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: CookApplyScreen(),
      ),
    );

void main() {
  testWidgets('the matrix asks, so the form shows the server words and waits',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_screen(documents: _AsksForDeclaration()));
    // Two pumps: the first drains the two awaits inside `_loadDeclaration` and
    // schedules the rebuild, the second builds the section it turned on.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    final Finder text = find.byKey(const ValueKey<String>('cook-declaration-text'));
    expect(text, findsOneWidget,
        reason: 'the matrix asks for a declaration and the form does not show it');
    // The words are the server's, not a sentence written in the screen: this is
    // the half of the approved text that names who she reports to.
    expect(find.textContaining('هبلّغ الإدارة فورًا'), findsOneWidget);

    final Finder missing =
        find.byKey(const ValueKey<String>('cook-declaration-missing'));
    expect(missing, findsOneWidget,
        reason: 'the form lets her send without accepting the declaration');

    await tester.tap(find.byKey(const ValueKey<String>('cook-declaration-accept')));
    await tester.pump();

    expect(missing, findsNothing);
  });

  testWidgets('the matrix asks for nothing, so no declaration is invented',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_screen());
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey<String>('cook-declaration-text')), findsNothing);
    expect(find.byKey(const ValueKey<String>('cook-declaration-accept')), findsNothing);
  });
}

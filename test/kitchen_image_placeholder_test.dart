import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/kitchens/presentation/widgets/kitchen_widgets.dart';

/// A photo request that never answers: the state a cook sees on a slow
/// connection, and the one that used to leave the box transparent.
class _SilentClient extends Fake implements HttpClient {
  @override
  bool autoUncompress = false;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => Completer<HttpClientRequest>().future;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      Completer<HttpClientRequest>().future;
}

class _NeverAnswers extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _SilentClient();
}

void main() {
  testWidgets('a photo that has not arrived still paints its box', (WidgetTester tester) async {
    HttpOverrides.global = _NeverAnswers();
    addTearDown(() => HttpOverrides.global = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppColors.applyTheme(AppColors.tokens);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              KitchenPhotoTile(
                tileKey: ValueKey<String>('tile'),
                url: 'https://example.invalid/dish.jpg',
                height: 132,
                width: double.infinity,
                label: 'غيّر الصورة',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Before the first frame of the photo there must still be a painted box.
    // With `loadingBuilder` the gap between "no chunk yet" and "first frame"
    // painted nothing at all, so on web the page behind the app showed through
    // the dish box — the boot splash, its late message and all.
    final Finder waiting = find.byKey(const ValueKey<String>('kitchen-image-waiting'));
    expect(waiting, findsOneWidget);
    expect(tester.getSize(waiting), const Size(390, 132));
    // No glyph over a photo that is on its way: the fill alone says "here".
    expect(find.byIcon(Icons.restaurant_rounded), findsNothing);
  });
}

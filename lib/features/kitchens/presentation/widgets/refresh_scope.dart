import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The provider container that outlives the screen.
///
/// Take it **before** an `await`, and refresh through it once the write lands.
/// `ref.invalidate` after an `await` is only safe while the widget is still
/// mounted: the router can refuse a location and tear the screen down while the
/// request is still open, and a disposed `ref` throws. That throw landed in the
/// screen's own `catch (_)`, which stays quiet when `mounted` is false, so the
/// refresh silently did not happen and nothing was reported. The screen then
/// came back showing the value its still-cached provider held, with the write
/// already in the database.
///
/// That is not hypothetical: it is how `kitchens.is_open` read `true` while the
/// cook's bar said closed. The container lives as long as the app, so it is the
/// one that does the refreshing.
ProviderContainer refreshScope(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false);

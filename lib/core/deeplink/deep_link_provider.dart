import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'deep_link_handler.dart';

/// The OS link stream, filtered to the two schemes the app owns. A Provider so
/// `main.dart` can listen once and send the target to the router.
final StreamProvider<DeepLinkTarget> deepLinkStreamProvider =
    StreamProvider<DeepLinkTarget>((ref) => DeepLinkHandler.targets());

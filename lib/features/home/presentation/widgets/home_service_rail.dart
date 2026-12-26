import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../rider_orders/data/platform_services.dart';
import '../../../rider_orders/data/service_art_settings.dart';
import '../../../rider_orders/domain/entities/service_art_catalog.dart';

/// The on-demand services, side by side, in the admin's `sort_order`.
///
/// It is deliberately one self-contained widget: the home screen hands it the
/// catalogue and one callback, and nothing else. Reordering, restyling or
/// swapping this pattern (a grid, a map-first sheet, a "where to?" bar) is a
/// change to this file alone: routing, the visibility rules in
/// [PlatformServicesCatalog] and the feature flags stay where they are.
///
/// It sells the service, never the vehicle class: the label is the service name
/// and the description is not shown here, because «موتوسيكل يوصلك …» belongs on
/// the screen that sells the class.
class HomeServiceRail extends StatelessWidget {
  const HomeServiceRail({
    super.key,
    required this.services,
    required this.onOpen,
    required this.emptyMessage,
  });

  /// The on-demand slice of `PlatformServicesCatalog.active`.
  final List<PlatformService> services;

  /// One tap = one route. The screen owns the mapping.
  final ValueChanged<PlatformService> onOpen;

  /// Shown when the admin has every on-demand service switched off.
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) {
      return _EmptyServices(message: emptyMessage);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      // Equal heights without a hard-coded pixel height, so a larger font scale
      // cannot overflow the rail.
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (int i = 0; i < services.length; i++) ...<Widget>[
              HomeServiceTile(
                // The ride service keeps its historical `home-card-delivery` key.
                id: services[i].code == 'ride' ? 'delivery' : services[i].code,
                artKey: services[i].code,
                icon: services[i].iconData,
                emoji: services[i].emoji,
                title: services[i].name,
                colorTheme: services[i].colorTheme,
                imageUrl: services[i].imageUrl,
                onTap: () => onOpen(services[i]),
              ),
              if (i != services.length - 1) AppSpacing.w12,
            ],
          ],
        ),
      ),
    );
  }
}

/// One on-demand service: a tinted glyph and its name.
class HomeServiceTile extends StatelessWidget {
  const HomeServiceTile({
    super.key,
    required this.id,
    required this.icon,
    required this.title,
    required this.colorTheme,
    this.emoji,
    this.imageUrl,
    required this.onTap,
    this.width = 96,
    this.glyphSize = 44,
    this.artKey,
  });

  /// `home-card-<id>` — the key the widget tests and the preview tooling use.
  final String id;
  final IconData icon;

  /// The admin's emoji for this service, when the panel picked one.
  final String? emoji;
  final String title;
  final String colorTheme;
  final String? imageUrl;
  final VoidCallback onTap;

  /// The row the panel's artwork dialog writes (`app_settings.service_art`),
  /// keyed by the service code. When the admin has put a picture or an icon
  /// there it wins over the catalogue's own, so the sentence the dialog shows
  /// him — «الصورة بتظهر في تطبيق الراكب على البطاقة دي بالظبط» — is true.
  final String? artKey;

  /// Fixed width for the horizontal rail; null lets the tile fill the cell it
  /// is given, which is what the home grid needs.
  final double? width;

  /// The glyph's box. The rail's 44 is a strip of small tiles; the grid gives
  /// the picture room to be the thing the eye lands on, which is what the
  /// approved design shows.
  final double glyphSize;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // The panel's row first, the catalogue second, the built-in drawing last.
    final ServiceArtOverride? art =
        artKey == null ? null : ServiceArtSettings.forKey(artKey!);
    final String? artImage = art == null || art.imageUrl.isEmpty
        ? null
        : ServiceArtSettings.versionedUrl(art.imageUrl);
    final IconData? artIcon = art == null || art.iconName.isEmpty
        ? null
        : ServiceArtCatalog.iconData[art.iconName];
    final String? photo = artImage ?? imageUrl;
    return SizedBox(
      width: width,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double w = constraints.maxWidth.isFinite && constraints.maxWidth > 0
              ? constraints.maxWidth
              : (width ?? 96);
          return AppCard(
            key: ValueKey<String>('home-card-$id'),
            // No padding: the picture is the card's top half and runs to its
            // edges, so it reads as part of the card instead of a thumbnail
            // dropped inside it.
            padding: EdgeInsets.zero,
            onTap: onTap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppRadius.lg),
                  ),
                  child: SizedBox(
                    width: w,
                    height: w,
                    child: photo != null && photo.trim().isNotEmpty
                        ? ServicePhoto(url: photo, size: w)
                        : ServiceGlyph(
                            icon: artIcon ?? icon,
                            emoji: emoji,
                            colorTheme: colorTheme,
                            size: w,
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s6,
                    vertical: AppSpacing.s6,
                  ),
                  child: Text(
                    title,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A service's photograph: fills the box it is given, cropped to it, never
/// letterboxed. The file itself is a plain square with no frame, so there is no
/// white gutter to show at any size.
class ServicePhoto extends StatelessWidget {
  const ServicePhoto({super.key, required this.url, required this.size});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      alignment: Alignment.center,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, __) => Container(color: AppColors.primarySoft),
      errorWidget: (_, __, ___) => Container(
        color: AppColors.primarySoft,
        alignment: Alignment.center,
        child: Icon(Icons.image_not_supported_outlined,
            size: size * 0.32, color: AppColors.primaryDark),
      ),
    );
  }
}

/// The service's own colour as a 44px tile, with the admin's image when there
/// is one. Shared with the planned cards so both read as the same catalogue.
class ServiceGlyph extends StatelessWidget {
  const ServiceGlyph({
    super.key,
    required this.icon,
    required this.colorTheme,
    this.emoji,
    this.imageUrl,
    this.size = 44,
  });

  final IconData icon;

  /// The admin's emoji for the service; drawn instead of [icon] when present.
  final String? emoji;
  final String colorTheme;
  final String? imageUrl;
  final double size;

  /// `#RRGGBB` from the admin; anything else falls back to the brand colour.
  /// The retired orange the catalogue used to default to. Rows written before
  /// the themes still carry it, and it is not a deliberate choice: it follows the
  /// brand colour instead of pinning every service tile to the old palette.
  /// The 24-bit value the catalogue stores (`#RRGGBB`). It must be compared
  /// against the parsed colour, not an 0xFF-prefixed int, or the match never
  /// fires and every legacy row keeps painting its tile the retired orange.
  static const int _legacyOrange = 0xFF6B35;

  static Color colorOf(String colorTheme) {
    final String cleaned = colorTheme.trim().replaceFirst('#', '');
    if (cleaned.length != 6) return AppColors.primary;
    final int? value = int.tryParse(cleaned, radix: 16);
    if (value == null || value == _legacyOrange) return AppColors.primary;
    // Built from the row's own 24-bit value. `Color.fromARGB` rather than an
    // 0xFF-prefixed literal, so the colour is the panel's number and not a
    // second constant standing in front of it.
    return Color.fromARGB(
      255,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color tint = colorOf(colorTheme);
    final bool hasImage = imageUrl != null && imageUrl!.trim().isNotEmpty;
    if (hasImage) {
      return ClipRRect(
        borderRadius: AppRadius.mdAll,
        child: CachedNetworkImage(
          imageUrl: imageUrl!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          // The tinted icon is what the box holds until the picture arrives, and
          // what it falls back to when the picture never does. Without the
          // placeholder the tile is an empty white square while it loads — which
          // on a slow connection is most of the time a customer looks at it —
          // and on a dead URL it is the empty square for good.
          placeholder: (_, __) =>
              _Tinted(icon: icon, emoji: emoji, tint: tint, size: size),
          errorWidget: (_, __, ___) =>
              _Tinted(icon: icon, emoji: emoji, tint: tint, size: size),
        ),
      );
    }
    return _Tinted(icon: icon, emoji: emoji, tint: tint, size: size);
  }
}

class _Tinted extends StatelessWidget {
  const _Tinted({
    required this.icon,
    required this.tint,
    required this.size,
    this.emoji,
  });

  final IconData icon;
  final String? emoji;
  final Color tint;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: AppRadius.mdAll,
      ),
      child: emoji == null
          ? Icon(icon, size: size * 0.5, color: tint)
          : Center(
              child: Text(
                emoji!,
                style: TextStyle(fontSize: size * 0.42),
                textAlign: TextAlign.center,
              ),
            ),
    );
  }
}

class _EmptyServices extends StatelessWidget {
  const _EmptyServices({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      key: const ValueKey<String>('home-no-services'),
      color: AppColors.primarySoft,
      borderColor: AppColors.primarySoft,
      child: Text(message, style: theme.textTheme.bodySmall),
    );
  }
}

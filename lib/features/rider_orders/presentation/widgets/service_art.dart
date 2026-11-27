import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import '../../data/service_art_settings.dart';
import '../../domain/entities/service_art_catalog.dart';
import '../../domain/entities/service_category.dart';

/// The expressive artwork used on the rider home: four primary tabs and the
/// vehicles revealed under each tab.
///
/// Everything is drawn with vector shapes inside Flutter, so the screen works
/// with no image files and no licensed stock photos. The admin dashboard can
/// replace any tab or vehicle with an uploaded image or one of
/// [ServiceArtCatalog.iconData]'s icons (see `shared/service_art_catalog.json`).
enum ServiceArtKind {
  city,
  intercity,
  freight,
  market,
  motorbike,
  car,
  premiumCar,
  van,
  pickup,
  parcel,
  rickshaw,
  lightTruck,
  truck,
}

/// Rounded gradient tile carrying an illustration for one service or vehicle.
class ServiceArt extends StatelessWidget {
  const ServiceArt({
    super.key,
    required this.kind,
    required this.size,
    this.selected = false,
    this.radius = 20,
    this.settingsKey,
  });

  final ServiceArtKind kind;
  final double size;
  final bool selected;
  final double radius;

  /// Which admin row applies: a tab code (`inside_city`) or an item key
  /// (`intercity:ملاكي`, `scooter`). Null means «always draw the vector art».
  final String? settingsKey;

  static final Map<String, ServiceArtKind> _kindsByName = <String, ServiceArtKind>{
              for (final ServiceArtKind kind in ServiceArtKind.values) kind.name: kind,
  };

  static ServiceArtKind? _kindNamed(String name) => _kindsByName[name];

  /// Artwork for one of the four primary tabs, from the shared catalog.
  static ServiceArtKind kindForCategory(String code) =>
      _kindNamed(ServiceArtCatalog.current.artForCategory(code)) ?? ServiceArtKind.city;

  /// Artwork for a vehicle label such as «تروسيكل» or «نص نقل».
  static ServiceArtKind kindForLabel(String label) =>
      _labelKind(label) ?? ServiceArtKind.car;

  /// Artwork for a whole service code, e.g. `freight` or `inside_city`.
  static ServiceArtKind kindForService(String code) =>
      _kindNamed(ServiceArtCatalog.current.artForService(code)) ?? ServiceArtKind.car;

  /// Artwork for a vehicle/service card. A variant label wins over the parent
  /// service code, so «ربع نقل» under بيك اب draws a small truck, not a pickup.
  static ServiceArtKind kindForItem(ServiceMenuItem item) =>
      _labelKind(item.variant ?? item.label) ??
      _kindNamed(ServiceArtCatalog.current.artForService(item.service.code)) ??
      ServiceArtKind.car;

  static ServiceArtKind? _labelKind(String label) =>
      _kindNamed(ServiceArtCatalog.current.artForLabel(label));

  @override
  Widget build(BuildContext context) {
    final ServiceArtOverride? override =
        settingsKey == null ? null : ServiceArtSettings.forKey(settingsKey!);
    final Widget fallback = _ArtTile(
      kind: kind,
      icon: ServiceArtCatalog.iconData[override?.iconName ?? ''],
    );

    final String imageUrl = override?.imageUrl ?? '';
    // The admin can replace the file behind the same URL, so the URL is tagged
    // with the current artwork revision; a refresh then loads the new bytes.
    final String versionedUrl = ServiceArtSettings.versionedUrl(imageUrl);
    final Widget art = imageUrl.isEmpty
        ? fallback
        : Image.network(
            versionedUrl,
            key: ValueKey<String>(versionedUrl),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback,
            loadingBuilder: (BuildContext context, Widget child, ImageChunkEvent? progress) =>
                progress == null ? child : fallback,
          );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: _gradientFor(kind).last.withValues(alpha: selected ? 0.42 : 0.24),
            blurRadius: selected ? 18 : 12,
            offset: Offset(0, selected ? 8 : 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            art,
            if (selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

List<Color> _gradientFor(ServiceArtKind kind) => switch (kind) {
      ServiceArtKind.city => const <Color>[Color(0xFF3CBDF2), Color(0xFF0C77AD)],
      ServiceArtKind.intercity => const <Color>[Color(0xFF6A8BFF), Color(0xFF2E47AE)],
      ServiceArtKind.freight => const <Color>[Color(0xFF5A90B6), Color(0xFF1C4A69)],
      ServiceArtKind.market => const <Color>[Color(0xFF46D8A8), Color(0xFF0F7E63)],
      ServiceArtKind.motorbike => const <Color>[Color(0xFF3ACBD0), Color(0xFF0B7A90)],
      ServiceArtKind.car => const <Color>[Color(0xFF57AEF7), Color(0xFF125A9E)],
      ServiceArtKind.premiumCar => const <Color>[Color(0xFF9C8BFA), Color(0xFF4630B4)],
      ServiceArtKind.van => const <Color>[Color(0xFF6C98F7), Color(0xFF2A4DA3)],
      ServiceArtKind.pickup => const <Color>[Color(0xFF74A6C2), Color(0xFF2B5A76)],
      ServiceArtKind.parcel => const <Color>[Color(0xFFF7B141), Color(0xFFB0680A)],
      ServiceArtKind.rickshaw => const <Color>[Color(0xFF51CC73), Color(0xFF116B39)],
      ServiceArtKind.lightTruck => const <Color>[Color(0xFF6B8CA3), Color(0xFF27434F)],
      ServiceArtKind.truck => const <Color>[Color(0xFF7A8B99), Color(0xFF1E3038)],
    };

/// Gradient tile with a soft highlight, carrying either the admin's icon or the
/// built-in vector illustration.
class _ArtTile extends StatelessWidget {
  const _ArtTile({required this.kind, this.icon});

  final ServiceArtKind kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final IconData? icon = this.icon;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: _gradientFor(kind),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned(
            top: -18,
            right: -14,
            child: Container(
              width: 74,
              height: 74,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.13),
              ),
            ),
          ),
          Positioned(
            bottom: -22,
            left: -18,
            child: Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.07),
              ),
            ),
          ),
          if (icon == null)
            Padding(
              padding: const EdgeInsets.all(9),
              child: CustomPaint(painter: _ArtPainter(kind), size: Size.infinite),
            )
          else
            LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) => Center(
                child: Icon(
                  icon,
                  color: Colors.white,
                  size: constraints.biggest.shortestSide * 0.48,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Flat side-view illustrations on a normalised 100 × 100 canvas.
class _ArtPainter extends CustomPainter {
  const _ArtPainter(this.kind);

  final ServiceArtKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final double side = size.shortestSide;
    if (side <= 0) return;
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.scale(side / 100);

    switch (kind) {
      case ServiceArtKind.city:
        _city(canvas);
      case ServiceArtKind.intercity:
        _intercity(canvas);
      case ServiceArtKind.freight:
      case ServiceArtKind.lightTruck:
        _boxTruck(canvas);
      case ServiceArtKind.truck:
        _heavyTruck(canvas);
      case ServiceArtKind.market:
        _market(canvas);
      case ServiceArtKind.motorbike:
        _motorbike(canvas);
      case ServiceArtKind.car:
        _carBody(canvas);
      case ServiceArtKind.premiumCar:
        _premiumCar(canvas);
      case ServiceArtKind.van:
        _van(canvas);
      case ServiceArtKind.pickup:
        _pickup(canvas);
      case ServiceArtKind.parcel:
        _parcel(canvas);
      case ServiceArtKind.rickshaw:
        _rickshaw(canvas);
    }

    canvas.restore();
  }

  Paint get _white => Paint()..color = Colors.white;

  Paint get _soft => Paint()..color = Colors.white.withValues(alpha: 0.32);

  Paint get _detail => Paint()..color = const Color(0xFF0C2536).withValues(alpha: 0.32);

  Paint _stroke(double width) => Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _rr(Canvas canvas, Rect rect, double radius, Paint paint) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );
  }

  void _wheel(Canvas canvas, Offset center, double radius) {
    canvas.drawCircle(center, radius, _white);
    canvas.drawCircle(center, radius * 0.42, _detail);
  }

  void _city(Canvas canvas) {
    _rr(canvas, const Rect.fromLTWH(10, 44, 24, 42), 5, _white);
    _rr(canvas, const Rect.fromLTWH(38, 26, 26, 60), 5, _white);
    _rr(canvas, const Rect.fromLTWH(68, 52, 22, 34), 5, _white);

    for (final double y in <double>[36, 46, 56]) {
      _rr(canvas, Rect.fromLTWH(44, y, 5, 5), 1.5, _detail);
      _rr(canvas, Rect.fromLTWH(54, y, 5, 5), 1.5, _detail);
    }
    for (final double y in <double>[54, 64, 74]) {
      _rr(canvas, Rect.fromLTWH(16, y, 5, 5), 1.5, _detail);
      _rr(canvas, Rect.fromLTWH(25, y, 5, 5), 1.5, _detail);
    }
    for (final double y in <double>[60, 70, 80]) {
      _rr(canvas, Rect.fromLTWH(74, y, 4.5, 4.5), 1.5, _detail);
      _rr(canvas, Rect.fromLTWH(82, y, 4.5, 4.5), 1.5, _detail);
    }

    _rr(canvas, const Rect.fromLTWH(6, 86, 88, 5), 2.5, _soft);
  }

  void _intercity(Canvas canvas) {
    // A road linking two stops: the city you leave and the one you head to.
    final Path road = Path()
      ..moveTo(18, 86)
      ..cubicTo(44, 78, 30, 54, 52, 44)
      ..cubicTo(68, 36, 72, 28, 82, 16);
    canvas.drawPath(road, _stroke(17));

    final Paint dash = Paint()
      ..color = const Color(0xFF0C2536).withValues(alpha: 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    for (final PathMetric metric in road.computeMetrics()) {
      double distance = 8;
      while (distance + 7 < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + 7), dash);
        distance += 17;
      }
    }

    void stop(Offset center) {
      canvas.drawCircle(center, 7, _white);
      canvas.drawCircle(center, 2.7, _detail);
    }

    stop(const Offset(18, 86));
    stop(const Offset(82, 16));
  }

  void _boxTruck(Canvas canvas) {
    _rr(canvas, const Rect.fromLTWH(40, 24, 50, 42), 6, _white);
    _rr(canvas, const Rect.fromLTWH(12, 40, 30, 26), 6, _white);
    _rr(canvas, const Rect.fromLTWH(17, 45, 18, 10), 3, _detail);

    final Paint line = Paint()
      ..color = const Color(0xFF0C2536).withValues(alpha: 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    canvas.drawLine(const Offset(46, 38), const Offset(84, 38), line);
    canvas.drawLine(const Offset(46, 52), const Offset(84, 52), line);

    _wheel(canvas, const Offset(26, 71), 9);
    _wheel(canvas, const Offset(56, 71), 9);
    _wheel(canvas, const Offset(80, 71), 9);
  }

  void _market(Canvas canvas) {
    final Paint handle = _stroke(4.5);
    canvas.drawPath(
      Path()
        ..moveTo(34, 50)
        ..quadraticBezierTo(50, 22, 66, 50),
      handle,
    );

    canvas.drawCircle(const Offset(39, 47), 8, Paint()..color = const Color(0xFFFFCB57));
    canvas.drawCircle(const Offset(52, 43), 9, Paint()..color = const Color(0xFFD8F7C9));
    canvas.drawCircle(const Offset(64, 48), 7, Paint()..color = const Color(0xFFFF9E6B));

    final Path basket = Path()
      ..moveTo(24, 50)
      ..lineTo(76, 50)
      ..lineTo(68, 82)
      ..lineTo(32, 82)
      ..close();
    canvas.drawPath(basket, _white);

    final Paint weave = Paint()
      ..color = const Color(0xFF0C2536).withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    for (final double x in <double>[38, 50, 62]) {
      canvas.drawLine(Offset(x, 56), Offset(x + (x < 50 ? -3 : 3), 78), weave);
    }
  }

  void _motorbike(Canvas canvas) {
    final Paint tyre = _stroke(5);
    canvas.drawCircle(const Offset(26, 68), 11, tyre);
    canvas.drawCircle(const Offset(74, 68), 11, tyre);

    canvas.drawPath(
      Path()
        ..moveTo(26, 68)
        ..cubicTo(36, 56, 44, 53, 56, 55)
        ..quadraticBezierTo(66, 57, 74, 68),
      _stroke(8),
    );

    _rr(canvas, const Rect.fromLTWH(32, 45, 24, 8), 4, _white);
    canvas.drawLine(const Offset(70, 60), const Offset(66, 40), _stroke(4.5));
    canvas.drawLine(const Offset(58, 36), const Offset(74, 36), _stroke(4.5));
    canvas.drawCircle(const Offset(66, 40), 3, _detail);
  }

  void _carBody(Canvas canvas) {
    _rr(canvas, const Rect.fromLTWH(8, 48, 84, 24), 11, _white);

    final Path cabin = Path()
      ..moveTo(26, 52)
      ..lineTo(36, 33)
      ..quadraticBezierTo(38, 29, 44, 29)
      ..lineTo(62, 29)
      ..quadraticBezierTo(68, 29, 72, 35)
      ..lineTo(80, 52)
      ..close();
    canvas.drawPath(cabin, _white);

    _rr(canvas, const Rect.fromLTWH(42, 35, 22, 11), 4, _detail);
    _wheel(canvas, const Offset(28, 73), 10);
    _wheel(canvas, const Offset(74, 73), 10);
  }

  void _premiumCar(Canvas canvas) {
    _carBody(canvas);

    final Paint sparkle = Paint()..color = Colors.white.withValues(alpha: 0.92);
    final Path star = Path()
      ..moveTo(50, 8)
      ..lineTo(53, 16)
      ..lineTo(61, 19)
      ..lineTo(53, 22)
      ..lineTo(50, 30)
      ..lineTo(47, 22)
      ..lineTo(39, 19)
      ..lineTo(47, 16)
      ..close();
    canvas.drawPath(star, sparkle);
    canvas.drawCircle(const Offset(30, 20), 2.6, Paint()..color = Colors.white.withValues(alpha: 0.7));
    canvas.drawCircle(const Offset(70, 16), 2, Paint()..color = Colors.white.withValues(alpha: 0.6));
  }

  void _van(Canvas canvas) {
    _rr(canvas, const Rect.fromLTWH(10, 31, 80, 39), 13, _white);
    _rr(canvas, const Rect.fromLTWH(16, 37, 24, 13), 5, _detail);
    _rr(canvas, const Rect.fromLTWH(46, 37, 30, 13), 5, _detail);
    canvas.drawLine(const Offset(44, 55), const Offset(44, 65), _detail..style = PaintingStyle.stroke..strokeWidth = 2);
    _wheel(canvas, const Offset(30, 73), 10);
    _wheel(canvas, const Offset(72, 73), 10);
  }

  void _pickup(Canvas canvas) {
    final Path cab = Path()
      ..moveTo(10, 68)
      ..lineTo(10, 46)
      ..quadraticBezierTo(10, 37, 19, 37)
      ..lineTo(40, 37)
      ..lineTo(47, 54)
      ..lineTo(47, 68)
      ..close();
    canvas.drawPath(cab, _white);
    _rr(canvas, const Rect.fromLTWH(16, 43, 20, 11), 4, _detail);

    _rr(canvas, const Rect.fromLTWH(50, 44, 42, 24), 7, _white);
    _rr(canvas, const Rect.fromLTWH(55, 50, 32, 12), 4, _detail);

    _wheel(canvas, const Offset(29, 73), 10);
    _wheel(canvas, const Offset(74, 73), 10);
  }

  void _parcel(Canvas canvas) {
    _rr(canvas, const Rect.fromLTWH(20, 26, 60, 50), 9, _white);
    // Tape across the lid and down the middle of the box.
    _rr(canvas, const Rect.fromLTWH(46, 26, 8, 50), 2, _detail);
    final Paint lid = Paint()
      ..color = const Color(0xFF0C2536).withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawLine(const Offset(24, 38), const Offset(76, 38), lid);
    // Shipping label with its barcode.
    _rr(canvas, const Rect.fromLTWH(26, 46, 18, 14), 3, _detail);
    final Paint barcode = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 1.4;
    for (final double x in <double>[29, 32, 35, 39, 41]) {
      canvas.drawLine(Offset(x, 50), Offset(x, 56), barcode);
    }
  }

  void _heavyTruck(Canvas canvas) {
    // Long trailer with a double cab: the «نقل» vehicle in الشحن والنقل.
    _rr(canvas, const Rect.fromLTWH(46, 20, 46, 46), 5, _white);
    _rr(canvas, const Rect.fromLTWH(8, 34, 36, 32), 7, _white);
    _rr(canvas, const Rect.fromLTWH(13, 39, 16, 11), 3, _detail);

    final Paint line = Paint()
      ..color = const Color(0xFF0C2536).withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    for (final double y in <double>[28.0, 38.0, 48.0, 58.0]) {
      canvas.drawLine(Offset(50, y), Offset(88, y), line);
    }

    canvas.drawLine(
      const Offset(44, 66),
      const Offset(46, 76),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.6)
        ..strokeWidth = 3,
    );
    _wheel(canvas, const Offset(20, 73), 8.5);
    _wheel(canvas, const Offset(52, 73), 8.5);
    _wheel(canvas, const Offset(72, 73), 8.5);
    _wheel(canvas, const Offset(86, 73), 8.5);
  }

  void _rickshaw(Canvas canvas) {
    final Paint canopy = _stroke(6);
    canvas.drawPath(
      Path()
        ..moveTo(20, 58)
        ..quadraticBezierTo(50, 12, 80, 58),
      canopy,
    );

    final Path body = Path()
      ..moveTo(22, 52)
      ..lineTo(78, 52)
      ..lineTo(84, 66)
      ..lineTo(16, 66)
      ..close();
    canvas.drawPath(body, _white);

    _rr(canvas, const Rect.fromLTWH(34, 55, 18, 7), 3, _detail);
    _wheel(canvas, const Offset(32, 74), 8.5);
    _wheel(canvas, const Offset(76, 74), 8.5);
    canvas.drawCircle(const Offset(54, 74), 6.5, _white);
  }

  @override
  bool shouldRepaint(_ArtPainter oldDelegate) => oldDelegate.kind != kind;
}

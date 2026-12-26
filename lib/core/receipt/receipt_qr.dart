import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../theme/app_colors.dart';
import '../theme/brand_marks.dart';

/// The reference, as a code a scanner can read off the paper.
///
/// The ink is pure black on the paper's own white, and it is written here rather
/// than in the screen because it is not a brand colour: a QR that inherits the
/// theme's ink loses contrast the moment a theme shifts, and a code nobody can
/// scan is not a receipt. This is the one place in the app where a colour is
/// allowed to be absolute, and it is a file about machine reading, not a screen.
class ReceiptQr extends StatelessWidget {
  const ReceiptQr({super.key, required this.data, this.size = 64});

  final String data;
  final double size;

  static const Color _ink = BrandMarks.qrInk;

  @override
  Widget build(BuildContext context) {
    return QrImageView(
      data: data,
      size: size,
      padding: EdgeInsets.zero,
      backgroundColor: AppColors.surface,
      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: _ink),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: _ink,
      ),
    );
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/theme/app_colors.dart';
import 'package:tawsellni/features/home/presentation/widgets/home_service_rail.dart';

void main() {
  test('the retired catalogue orange follows the brand colour', () {
    expect(ServiceGlyph.colorOf('#FF6B35'), AppColors.primary);
    expect(ServiceGlyph.colorOf('FF6B35'), AppColors.primary);
    expect(ServiceGlyph.colorOf('#12A5DC'), const Color(0xFF12A5DC));
    expect(ServiceGlyph.colorOf(''), AppColors.primary);
  });
}

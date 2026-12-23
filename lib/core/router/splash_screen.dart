import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_text_styles.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Brand splash shown while the stored session is restored.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppColors.headerGradient),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Container(
                height: 92,
                width: 92,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: AppShadow.floating,
                ),
                child: Icon(Icons.local_taxi_rounded, size: 48, color: AppColors.primary),
              ),
              AppSpacing.h24,
              const Text(
                'عمهم',
                style: TextStyle(
                  fontFamily: AppTextStyles.fontFamily,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              AppSpacing.h8,
              const Text(
                'مشوارك أسهل… في أي وقت',
                style: TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 14, color: Colors.white70),
              ),
              AppSpacing.h24,
              const SizedBox(
                height: 26,
                width: 26,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

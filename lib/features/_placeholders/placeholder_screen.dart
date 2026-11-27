import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/state_views.dart';

/// Route target for every screen introduced in Phase A — Step 2.
///
/// The real screens arrive in Steps 5+; until then each new route opens this
/// single placeholder so navigation can be wired and tested end to end without
/// duplicating empty screens.
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    super.key,
    required this.title,
    this.message,
    this.referenceId,
    this.icon = Icons.construction_rounded,
  });

  final String title;
  final String? message;

  /// Route parameter/extra (trip, product, student…), shown for debugging so
  /// the right id visibly reaches the screen.
  final String? referenceId;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final String? id = (referenceId ?? '').isEmpty ? null : referenceId;
    return Scaffold(
      key: ValueKey<String>('placeholder-$title'),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                EmptyState(
                  title: title,
                  message: message ?? 'الشاشة قيد الإنشاء — ستُبنى في المراحل القادمة.',
                  icon: icon,
                ),
                if (id != null) ...<Widget>[
                  AppSpacing.h16,
                  Text(
                    'المعرّف: $id',
                    key: const ValueKey<String>('placeholder-reference-id'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                ],
                AppSpacing.h24,
                TextButton.icon(
                  key: const ValueKey<String>('placeholder-back'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('رجوع'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';

/// Mandatory rating after delivery. The fare is already final; stars never change it.
class RatingScreen extends ConsumerStatefulWidget {
  const RatingScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends ConsumerState<RatingScreen> {
  int _stars = 0;
  final TextEditingController _comment = TextEditingController();
  bool _saving = false;

  static const List<String> _labels = <String>[
    'تجربة سيئة',
    'مقبولة',
    'جيدة',
    'جيدة جدًا',
    'ممتازة',
  ];

  /// The screen rates whoever the caller is: the customer rates the captain,
  /// the captain rates the customer. The same function writes both halves
  /// (`rate_trip` decides by `auth.uid()`), so the only difference here is the
  /// words and where the person goes back to.
  bool get _captain => ref.read(currentUserProvider)?.role == UserRole.captain;

  Future<void> _submit() async {
    final AppLocalizations l10n = context.l10n;
    if (_stars == 0) {
      showAppSnack(context, l10n.t('rateChooseStars'), error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(ordersRepositoryProvider).rateTrip(
            tripId: widget.tripId,
            stars: _stars,
            comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
          );
      if (!mounted) return;
      showAppSnack(context, l10n.t('rateThanks'));
      context.go(_captain ? AppRoutes.captainWallet : AppRoutes.deliveries);
    } catch (error) {
      if (!mounted) return;
      final String raw = '${AppErrors.message(error)} $error';
      showAppSnack(
        context,
        raw.contains('RATING_ALREADY_SENT')
            ? l10n.t('rateAlreadySent')
            : AppErrors.message(error),
        error: true,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppLocalizations l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t(_captain ? 'rateCustomerTitle' : 'rateTripTitle')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.s24),
        children: <Widget>[
          Center(
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: AppRadius.lgAll),
              child: Icon(Icons.emoji_emotions_rounded, size: 44, color: AppColors.primary),
            ),
          ),
          AppSpacing.h24,
          Text(
            l10n.t(_captain ? 'rateCustomerQuestion' : 'rateCaptainQuestion'),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          AppSpacing.h8,
          Text(
            l10n.t(_captain ? 'rateCustomerBody' : 'rateCaptainBody'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
          AppSpacing.h24,
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List<Widget>.generate(5, (int index) {
              final bool filled = index < _stars;
              return IconButton(
                onPressed: () => setState(() => _stars = index + 1),
                iconSize: 40,
                icon: Icon(
                  filled ? Icons.star_rounded : Icons.star_border_rounded,
                  color: filled ? AppColors.warning : theme.colorScheme.outline,
                ),
                tooltip: '${index + 1} نجمة',
              );
            }),
          ),
          if (_stars > 0)
            Center(
              child: Text(_labels[_stars - 1], style: theme.textTheme.titleSmall),
            ),
          AppSpacing.h24,
          TextField(
            controller: _comment,
            maxLines: 4,
            maxLength: 300,
            decoration: const InputDecoration(
              hintText: 'اكتب ملاحظاتك (اختياري)',
              alignLabelWithHint: true,
            ),
          ),
          AppSpacing.h16,
          AppButton(
            label: l10n.t('rateSubmit'),
            icon: Icons.send_rounded,
            loading: _saving,
            onPressed: _stars == 0 ? null : _submit,
          ),
          AppSpacing.h8,
          Center(
            child: Text(
              'يمكنك أيضًا الإبلاغ عن مشكلة من شاشة الدعم.',
              style: theme.textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}

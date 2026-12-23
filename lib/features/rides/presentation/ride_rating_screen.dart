import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/ride_models.dart';
import '../providers/ride_providers.dart';
import '../../../core/format/numbers.dart';

/// `/ride/rating/:id` — stars, tags, tip and the receipt of a finished ride.
class RideRatingScreen extends ConsumerStatefulWidget {
  const RideRatingScreen({super.key, required this.rideId, this.captainName});

  static const String screenKey = 'ride-rating-screen';

  final String rideId;
  final String? captainName;

  @override
  ConsumerState<RideRatingScreen> createState() => _RideRatingScreenState();
}

class _RideRatingScreenState extends ConsumerState<RideRatingScreen> {
  int _stars = 0;
  final Set<String> _tags = <String>{};
  double _tip = 0;
  final TextEditingController _comment = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Ride?> async = ref.watch(rideLiveProvider(widget.rideId));

    return Scaffold(
      key: const ValueKey<String>(RideRatingScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تقييم المشوار'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 4, height: 80),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل الرحلة.',
            onRetry: () => ref.invalidate(rideLiveProvider(widget.rideId)),
          ),
          data: (Ride? ride) {
            final RideCaptain? captain = ride?.captain;
            final String captainName = (captain?.name ?? '').trim();
            final String passedName = (widget.captainName ?? '').trim();
            final String name = captainName.isNotEmpty
                ? captainName
                : (passedName.isNotEmpty ? passedName : 'الكابتن');
            // A missing or empty photo must not throw: fall back to the icon.
            final String photo = captain?.photoUrl?.trim() ?? '';
            final double fare = ride?.price ?? 0;
            final double serviceFee = ride?.serviceFee ?? 0;
            final double total = fare + _tip + serviceFee;

            return ListView(
              padding: AppSpacing.page,
              children: <Widget>[
                AppSpacing.h8,
                Text(
                  'كيف كانت رحلتك؟',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.h2(AppColors.textPrimary),
                ),
                AppSpacing.h4,
                Text(
                  'تقييمك يساعدنا نحافظ على جودة الكباتن.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h16,
                AppCard(
                  semanticLabel: 'الكابتن $name',
                  child: Row(
                    children: <Widget>[
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: AppColors.primarySoft,
                        backgroundImage: photo.isEmpty ? null : NetworkImage(photo),
                        child: photo.isEmpty
                            ? Icon(Icons.person_rounded, color: AppColors.primaryDeep, size: 24)
                            : null,
                      ),
                      AppSpacing.w12,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(name, style: AppTextStyles.h4(AppColors.textPrimary)),
                            if (captain != null && captain.vehicleLine.isNotEmpty)
                              Text(
                                captain.vehicleLine,
                                style: AppTextStyles.caption11(AppColors.textSecondary),
                              ),
                            Text(
                              '${fare.fmt(0)} ج',
                              style: AppTextStyles.caption11(AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                AppSpacing.h24,
                Center(
                  child: RatingStars(
                    key: const ValueKey<String>('rating-stars'),
                    rating: _stars.toDouble(),
                    size: 40,
                    showLabel: true,
                    onChanged: (int value) => setState(() => _stars = value),
                  ),
                ),
                AppSpacing.h24,
                Text('ما أعجبك؟', style: AppTextStyles.h4(AppColors.textPrimary)),
                AppSpacing.h8,
                Wrap(
                  spacing: AppSpacing.s8,
                  runSpacing: AppSpacing.s8,
                  children: <Widget>[
                    for (final String tag in RideRatingDraft.allTags)
                      FilterChip(
                        key: ValueKey<String>('rating-tag-$tag'),
                        label: Text(tag, style: AppTextStyles.caption11(AppColors.textPrimary)),
                        selected: _tags.contains(tag),
                        onSelected: (bool selected) => setState(() {
                          if (selected) {
                            _tags.add(tag);
                          } else {
                            _tags.remove(tag);
                          }
                        }),
                      ),
                  ],
                ),
                AppSpacing.h20,
                Text('إكرامية للكابتن', style: AppTextStyles.h4(AppColors.textPrimary)),
                AppSpacing.h8,
                Wrap(
                  spacing: AppSpacing.s8,
                  children: <Widget>[
                    for (final double tip in RideRatingDraft.tipOptions)
                      ChoiceChip(
                        key: ValueKey<String>('rating-tip-${tip.toInt()}'),
                        label: Text(
                          tip == 0 ? 'بدون' : '${tip.toInt()} ج',
                          style: AppTextStyles.caption11(AppColors.textPrimary),
                        ),
                        selected: _tip == tip,
                        onSelected: (_) => setState(() => _tip = tip),
                      ),
                  ],
                ),
                AppSpacing.h20,
                AppTextField(
                  fieldKey: const ValueKey<String>('rating-comment'),
                  label: 'تعليق (اختياري)',
                  hint: 'اكتب ملاحظتك للكابتن',
                  controller: _comment,
                  maxLines: 3,
                  minLines: 2,
                ),
                AppSpacing.h20,
                AppCard(
                  semanticLabel: 'إيصال الرحلة',
                  child: Column(
                    key: const ValueKey<String>('rating-receipt'),
                    children: <Widget>[
                      _line('أجرة الرحلة', fare),
                      _line('الإكرامية', _tip),
                      _line('رسوم الخدمة', serviceFee),
                      const Divider(height: AppSpacing.s20),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text('الإجمالي', style: AppTextStyles.h3(AppColors.textPrimary)),
                          ),
                          Text(
                            '${total.fmt(0)} ج',
                            key: const ValueKey<String>('rating-total'),
                            style: AppTextStyles.h2(AppColors.primaryDeep),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                AppSpacing.h24,
                PrimaryButton(
                  key: const ValueKey<String>('rating-submit'),
                  label: 'إرسال التقييم',
                  icon: Icons.check_rounded,
                  enabled: _stars > 0,
                  loading: _sending,
                  onPressed: _stars == 0 ? null : _submit,
                ),
                if (_stars == 0) ...<Widget>[
                  AppSpacing.h8,
                  Text(
                    'اختر عدد النجوم أولًا',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.micro9(AppColors.textTertiary),
                  ),
                ],
                AppSpacing.h24,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _line(String label, double amount) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(label, style: AppTextStyles.body13(AppColors.textSecondary)),
            ),
            Text('${amount.fmt(0)} ج', style: AppTextStyles.body13(AppColors.textPrimary)),
          ],
        ),
      );

  Future<void> _submit() async {
    setState(() => _sending = true);
    try {
      await ref.read(rideRepositoryProvider).submitRating(
            widget.rideId,
            RideRatingDraft(
              stars: _stars,
              tags: _tags.toList(growable: false),
              tip: _tip,
              comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
            ),
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey<String>('rating-sent'),
          content: Text('شكرًا لتقييمك!'),
        ),
      );
      context.go(AppRoutes.home);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر إرسال التقييم — جرّب مرة أخرى')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

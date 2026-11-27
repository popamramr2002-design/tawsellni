import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../utils/arabic_digits.dart';
import 'app_card.dart';

/// Captain details shown once a trip is accepted: photo, rating, vehicle, plate
/// and the verification badge.
class CaptainDriverCard extends StatelessWidget {
  const CaptainDriverCard({
    super.key,
    required this.name,
    required this.rating,
    required this.vehicle,
    required this.plate,
    this.photoUrl,
    this.verified = false,
    this.onCall,
    this.onChat,
  });

  final String name;
  final double rating;
  final String vehicle;
  final String plate;
  final String? photoUrl;
  final bool verified;
  final VoidCallback? onCall;
  final VoidCallback? onChat;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const ValueKey<String>('captain-driver-card'),
      padding: const EdgeInsets.all(AppSpacing.s16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          CircleAvatar(
            radius: 28,
            backgroundColor: AppColors.primarySoft,
            backgroundImage: photoUrl == null || photoUrl!.isEmpty ? null : NetworkImage(photoUrl!),
            child: photoUrl == null || photoUrl!.isEmpty
                ? Text(
                    name.trim().isEmpty ? '؟' : name.trim().substring(0, 1),
                    style: AppTextStyles.h2(AppColors.primary),
                  )
                : null,
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.h3(AppColors.textPrimary),
                      ),
                    ),
                    if (verified) ...<Widget>[
                      AppSpacing.w4,
                      const Icon(Icons.verified_rounded, size: 17, color: AppColors.success),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Icon(Icons.star_rounded, size: 15, color: AppColors.warning),
                    const SizedBox(width: 3),
                    Text(
                      ArabicDigits.format(rating),
                      style: AppTextStyles.caption11(AppColors.textSecondary)
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                    AppSpacing.w8,
                    Flexible(
                      child: Text(
                        '$vehicle · $plate',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onCall != null)
            _RoundAction(
              icon: Icons.call_rounded,
              label: 'اتصال بالكابتن',
              color: AppColors.success,
              onTap: onCall!,
              buttonKey: const ValueKey<String>('captain-call'),
            ),
          if (onChat != null) ...<Widget>[
            AppSpacing.w8,
            _RoundAction(
              icon: Icons.chat_bubble_rounded,
              label: 'محادثة الكابتن',
              color: AppColors.primary,
              onTap: onChat!,
              buttonKey: const ValueKey<String>('captain-chat'),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    required this.buttonKey,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final Key buttonKey;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        key: buttonKey,
        borderRadius: AppRadius.pillAll,
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: Icon(icon, size: 19, color: color),
        ),
      ),
    );
  }
}

/// Per-child card for the parent dashboard: on-bus / waiting / absent.
class ChildStatusCard extends StatelessWidget {
  const ChildStatusCard({
    super.key,
    required this.childName,
    required this.statusLabel,
    required this.statusColor,
    this.schoolName,
    this.timeLabel,
    this.grade,
    this.onTap,
    this.trailing,
  });

  final String childName;
  final String statusLabel;
  final Color statusColor;
  final String? schoolName;
  final String? timeLabel;
  final String? grade;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('child-status-$childName'),
      onTap: onTap,
      semanticLabel: '$childName — $statusLabel',
      padding: const EdgeInsets.all(AppSpacing.s16),
      margin: const EdgeInsets.only(bottom: AppSpacing.s12),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 24,
            backgroundColor: statusColor.withValues(alpha: 0.12),
            child: Text(
              childName.trim().isEmpty ? '؟' : childName.trim().substring(0, 1),
              style: AppTextStyles.h3(statusColor),
            ),
          ),
          AppSpacing.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(childName, style: AppTextStyles.h4(AppColors.textPrimary)),
                if (schoolName != null || grade != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    <String?>[grade, schoolName].whereType<String>().join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption11(AppColors.textSecondary),
                  ),
                ],
                AppSpacing.h8,
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: AppRadius.pillAll,
                      ),
                      child: Text(
                        statusLabel,
                        style: AppTextStyles.micro9(statusColor).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (timeLabel != null) ...<Widget>[
                      AppSpacing.w8,
                      Text(timeLabel!, style: AppTextStyles.micro9(AppColors.textSecondary)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Student row used by the captain's school trip list and the admin roster.
class StudentRow extends StatelessWidget {
  const StudentRow({
    super.key,
    required this.name,
    this.grade,
    this.pickupLabel,
    this.pickedUp = false,
    this.absent = false,
    this.onTogglePicked,
    this.onToggleAbsent,
  });

  final String name;
  final String? grade;
  final String? pickupLabel;
  final bool pickedUp;
  final bool absent;
  final VoidCallback? onTogglePicked;
  final VoidCallback? onToggleAbsent;

  @override
  Widget build(BuildContext context) {
    final Color stateColor = absent
        ? AppColors.danger
        : pickedUp
            ? AppColors.success
            : AppColors.warning;

    return Semantics(
      label: '$name — ${absent ? 'غائب' : pickedUp ? 'تم الصعود' : 'بانتظار الصعود'}',
      child: Container(
        key: ValueKey<String>('student-row-$name'),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
        margin: const EdgeInsets.only(bottom: AppSpacing.s8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppRadius.lgAll,
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 18,
              backgroundColor: stateColor.withValues(alpha: 0.14),
              child: Icon(
                absent ? Icons.person_off_rounded : Icons.face_rounded,
                size: 19,
                color: stateColor,
              ),
            ),
            AppSpacing.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(name, style: AppTextStyles.h4(AppColors.textPrimary)),
                  if (grade != null || pickupLabel != null)
                    Text(
                      <String?>[grade, pickupLabel].whereType<String>().join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.micro9(AppColors.textSecondary),
                    ),
                ],
              ),
            ),
            if (onToggleAbsent != null)
              Semantics(
                button: true,
                label: absent ? 'إلغاء تسجيل الغياب' : 'تسجيل غياب',
                child: IconButton(
                  key: ValueKey<String>('student-absent-$name'),
                  onPressed: onToggleAbsent,
                  icon: Icon(
                    absent ? Icons.person_add_alt_1_rounded : Icons.person_off_outlined,
                    size: 20,
                    color: absent ? AppColors.success : AppColors.textSecondary,
                  ),
                  tooltip: 'غياب',
                ),
              ),
            if (onTogglePicked != null)
              Semantics(
                button: true,
                label: pickedUp ? 'إلغاء الصعود' : 'تأكيد الصعود',
                child: IconButton(
                  key: ValueKey<String>('student-pick-$name'),
                  onPressed: onTogglePicked,
                  icon: Icon(
                    pickedUp ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    size: 24,
                    color: stateColor,
                  ),
                  tooltip: 'صعود',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

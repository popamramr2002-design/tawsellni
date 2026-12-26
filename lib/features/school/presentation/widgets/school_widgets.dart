import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/format/numbers.dart';
import '../../domain/entities/student_models.dart';
import '../../../../core/format/numbers.dart';

/// Colour of one phase; the same mapping is used by every Step 9 screen.
Color schoolPhaseColor(StudentPhase phase) => switch (phase) {
      StudentPhase.waiting => AppColors.warning,
      StudentPhase.onBus => AppColors.info,
      StudentPhase.atSchool => AppColors.primary,
      StudentPhase.home => AppColors.success,
      StudentPhase.absent => AppColors.danger,
    };

/// `٢٢/١١` — day and month in Arabic-Indic digits.
String schoolDay(DateTime value) => '${Numbers.number(value.day)}/${Numbers.number(value.month)}';

/// `٢٢/١١/٢٠٢٦`.
String schoolDate(DateTime value) =>
    '${Numbers.number(value.day)}/${Numbers.number(value.month)}/${Numbers.number(value.year)}';

/// What the guardian still owes: pending or overdue bills only, so a cancelled
/// or refunded invoice never lands in the total.
double invoicesDue(List<SchoolInvoice> invoices) => invoices
    .where((SchoolInvoice invoice) => !invoice.isPaid && invoice.status.isOpen)
    .fold<double>(0, (double sum, SchoolInvoice invoice) => sum + invoice.total);

class PhaseChip extends StatelessWidget {
  const PhaseChip({super.key, required this.phase});

  final StudentPhase phase;

  @override
  Widget build(BuildContext context) {
    final Color color = schoolPhaseColor(phase);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(phase.icon, size: 14, color: color),
          AppSpacing.w4,
          Text(phase.label, style: AppTextStyles.caption11(color)),
        ],
      ),
    );
  }
}

/// Photo when the row has one, the child's initial otherwise.
class StudentAvatar extends StatelessWidget {
  const StudentAvatar({super.key, required this.student, this.radius = 22});

  final Student student;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final String? url = student.photoUrl;
    if (url != null && url.isNotEmpty) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.primarySoft,
        child: ClipOval(
          child: Image.network(
            url,
            width: radius * 2,
            height: radius * 2,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _initial(radius),
          ),
        ),
      );
    }
    return _initial(radius);
  }

  Widget _initial(double radius) => CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.primarySoft,
        child: Text(
          student.initial,
          style: AppTextStyles.h4(AppColors.primaryDark),
        ),
      );
}

/// Avatar, name and one secondary line: the header every Step 9 screen shows
/// for a child, with an optional trailing widget (a phase chip, a status).
class StudentIdentity extends StatelessWidget {
  const StudentIdentity({
    super.key,
    required this.student,
    required this.subtitle,
    this.radius = 22,
    this.trailing,
    this.titleStyle,
  });

  final Student student;
  final String subtitle;
  final double radius;
  final Widget? trailing;
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        StudentAvatar(student: student, radius: radius),
        AppSpacing.w12,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                student.name,
                style: titleStyle ?? AppTextStyles.h4(AppColors.textPrimary),
              ),
              Text(
                subtitle,
                style: AppTextStyles.caption11(AppColors.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Colour of an invoice status, shared by the bills list and the dashboard.
Color invoiceColor(InvoiceStatus status) => switch (status) {
      InvoiceStatus.paid => AppColors.success,
      InvoiceStatus.pending => AppColors.warning,
      InvoiceStatus.overdue => AppColors.danger,
      InvoiceStatus.cancelled => AppColors.textTertiary,
      InvoiceStatus.refunded => AppColors.info,
    };

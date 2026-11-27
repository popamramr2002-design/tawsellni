import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/arabic_digits.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/state_views.dart';
import '../../wallet/presentation/widgets/payment_method_selector.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';
import 'widgets/school_widgets.dart';

/// `/school/invoices` — the guardian's school bills with the amount still due
/// on top and the payment sheet.
///
/// Gated by `school_parent_enabled`.
class InvoicesScreen extends ConsumerStatefulWidget {
  const InvoicesScreen({super.key});

  static const String screenKey = 'school-invoices-screen';

  @override
  ConsumerState<InvoicesScreen> createState() => _InvoicesScreenState();
}

enum _InvoiceFilter { all, unpaid, paid }

class _InvoicesScreenState extends ConsumerState<InvoicesScreen> {
  static const List<String> _fallbackMethods = <String>['wallet', 'cash', 'visa'];

  _InvoiceFilter _filter = _InvoiceFilter.all;

  Future<void> _pay(SchoolInvoice invoice) async {
    final String? method = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => _PaymentSheet(
        invoice: invoice,
        fallbackMethods: _fallbackMethods,
      ),
    );
    if (method == null || !mounted) return;
    final bool paid =
        await ref.read(invoicePaymentProvider.notifier).pay(invoice, method);
    if (!mounted) return;
    if (paid) {
      AppToast.success(context, 'تم دفع ${Money.label(invoice.total)}.');
    } else {
      AppToast.error(
        context,
        ref.read(invoicePaymentProvider).error ?? 'تعذّر إتمام الدفع.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<SchoolInvoice>> async = ref.watch(schoolInvoicesProvider);
    final String? payingId = ref.watch(invoicePaymentProvider).payingId;

    return Scaffold(
      key: const ValueKey<String>(InvoicesScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('فواتير المدرسة'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('invoices-refresh'),
            tooltip: 'تحديث',
            onPressed: () => ref.invalidate(schoolInvoicesProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 3, height: 120),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل الفواتير.',
            onRetry: () => ref.invalidate(schoolInvoicesProvider),
          ),
          data: (List<SchoolInvoice> invoices) {
            if (invoices.isEmpty) {
              return EmptyState(
                title: 'لا فواتير بعد',
                message: 'ستظهر هنا فواتير الاشتراك الشهري بعد اعتماد الخط.',
                icon: Icons.receipt_long_outlined,
                actionLabel: 'الرجوع للمدرسة',
                onAction: () => context.go(AppRoutes.school),
              );
            }
            final DateTime now = DateTime.now();
            final double due = invoicesDue(invoices);
            final List<SchoolInvoice> visible = _applyFilter(invoices);

            return Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.s16,
                    AppSpacing.s12,
                    AppSpacing.s16,
                    AppSpacing.s8,
                  ),
                  child: AppCard(
                    color: due > 0
                        ? AppColors.warning.withValues(alpha: 0.1)
                        : AppColors.success.withValues(alpha: 0.1),
                    borderColor: due > 0
                        ? AppColors.warning.withValues(alpha: 0.35)
                        : AppColors.success.withValues(alpha: 0.35),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          due > 0 ? Icons.account_balance_wallet_rounded : Icons.verified_rounded,
                          color: due > 0 ? AppColors.warning : AppColors.success,
                        ),
                        AppSpacing.w12,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                due > 0 ? 'إجمالي مستحق' : 'لا يوجد مستحق',
                                style: AppTextStyles.caption11(AppColors.textSecondary),
                              ),
                              Text(
                                Money.label(due),
                                key: const ValueKey<String>('invoices-total-due'),
                                style: AppTextStyles.h2(AppColors.textPrimary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
                  child: Wrap(
                    spacing: AppSpacing.s8,
                    children: <Widget>[
                      for (final _InvoiceFilter filter in _InvoiceFilter.values)
                        ChoiceChip(
                          key: ValueKey<String>('invoice-filter-${filter.name}'),
                          label: Text(_filterLabel(filter)),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: AppSpacing.page,
                    children: <Widget>[
                      if (visible.isEmpty)
                        const EmptyState(
                          title: 'لا فواتير في هذا التصنيف',
                          message: 'غيّر التصفية لعرض بقية الفواتير.',
                          icon: Icons.filter_alt_off_rounded,
                        ),
                      for (final SchoolInvoice invoice in visible) ...<Widget>[
                        _InvoiceCard(
                          invoice: invoice,
                          now: now,
                          paying: payingId == invoice.id,
                          onPay: () => _pay(invoice),
                        ),
                        AppSpacing.h8,
                      ],
                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _filterLabel(_InvoiceFilter filter) => switch (filter) {
        _InvoiceFilter.all => 'الكل',
        _InvoiceFilter.unpaid => 'غير مدفوعة',
        _InvoiceFilter.paid => 'مدفوعة',
      };

  List<SchoolInvoice> _applyFilter(List<SchoolInvoice> invoices) => switch (_filter) {
        _InvoiceFilter.all => invoices,
        _InvoiceFilter.unpaid =>
          invoices.where((SchoolInvoice invoice) => !invoice.isPaid).toList(growable: false),
        _InvoiceFilter.paid =>
          invoices.where((SchoolInvoice invoice) => invoice.isPaid).toList(growable: false),
      };
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({
    required this.invoice,
    required this.now,
    required this.paying,
    required this.onPay,
  });

  final SchoolInvoice invoice;
  final DateTime now;
  final bool paying;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final InvoiceStatus status = invoice.statusOn(now);
    final Color color = invoiceColor(status);
    return AppCard(
      key: ValueKey<String>('invoice-card-${invoice.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      invoice.studentName,
                      style: AppTextStyles.h4(AppColors.textPrimary),
                    ),
                    Text(
                      '${invoice.period.label} • ${invoice.schoolName}',
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              StatusBadge(label: status.label, color: color),
            ],
          ),
          const Divider(height: AppSpacing.s24),
          Row(
            children: <Widget>[
              Icon(Icons.event_rounded, size: 15, color: AppColors.textSecondary),
              AppSpacing.w8,
              Expanded(
                child: Text(
                  'الاستحقاق ${schoolDate(invoice.dueDate)}',
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              AppSpacing.w8,
              Text(
                Money.label(invoice.total),
                style: AppTextStyles.h4(AppColors.textPrimary),
              ),
            ],
          ),
          if (status == InvoiceStatus.overdue) ...<Widget>[
            AppSpacing.h4,
            Text(
              'متأخرة ${ArabicDigits.format(invoice.daysLate(now))} يومًا',
              style: AppTextStyles.caption11(AppColors.danger),
            ),
          ],
          if (invoice.discount > 0) ...<Widget>[
            AppSpacing.h4,
            Text(
              'يشمل خصم ${Money.label(invoice.discount)}',
              style: AppTextStyles.caption11(AppColors.success),
            ),
          ],
          if (!invoice.isPaid) ...<Widget>[
            AppSpacing.h8,
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: ValueKey<String>('invoice-pay-${invoice.id}'),
                onPressed: paying ? null : onPay,
                icon: paying
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.payments_rounded, size: 18),
                label: const Text('ادفع الآن'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The payment sheet: the admin's selector when the flag is on, the three
/// methods Step 9 can settle with otherwise.
class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.invoice, required this.fallbackMethods});

  final SchoolInvoice invoice;
  final List<String> fallbackMethods;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  String _method = 'wallet';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: AppSpacing.sheet,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('دفع ${Money.label(widget.invoice.total)}',
                style: AppTextStyles.h3(AppColors.textPrimary)),
            AppSpacing.h4,
            Text(
              '${widget.invoice.studentName} • ${widget.invoice.period.label}',
              style: AppTextStyles.caption11(AppColors.textSecondary),
            ),
            AppSpacing.h12,
            if (FeatureFlags.paymentSelectorEnabled)
              PaymentMethodSelector(
                selected: _method,
                onSelected: (String code) => setState(() => _method = code),
              )
            else
              Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s8,
                children: <Widget>[
                  for (final String code in widget.fallbackMethods)
                    if (PaymentMethodCatalog.forCode(code) case final PaymentMethodOption option)
                      ChoiceChip(
                        key: ValueKey<String>('invoice-method-$code'),
                        avatar: Icon(option.icon, size: 16),
                        label: Text(option.label),
                        selected: _method == code,
                        onSelected: (_) => setState(() => _method = code),
                      ),
                ],
              ),
            AppSpacing.h16,
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey<String>('invoice-confirm-pay'),
                onPressed: () => Navigator.of(context).pop(_method),
                child: const Text('تأكيد الدفع'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

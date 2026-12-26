import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/brand_marks.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/manual_payment.dart';

/// Manual deposit: pick Vodafone/Etisalat Cash, transfer to the platform number,
/// attach the transfer screenshot and wait for admin approval.
class TopUpScreen extends ConsumerStatefulWidget {
  const TopUpScreen({super.key, this.captain = false});

  final bool captain;

  @override
  ConsumerState<TopUpScreen> createState() => _TopUpScreenState();
}

class _TopUpScreenState extends ConsumerState<TopUpScreen> {
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _sender = TextEditingController();
  CashProvider? _provider;
  XFile? _proof;
  Uint8List? _bytes;
  bool _submitting = false;

  @override
  void dispose() {
    _amount.dispose();
    _sender.dispose();
    super.dispose();
  }

  Future<void> _pickProof() async {
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        imageQuality: 80,
      );
      if (file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _proof = file;
        _bytes = bytes;
      });
    } catch (_) {
      if (mounted) showAppSnack(context, 'تعذّر فتح الصور. جرّب مرة أخرى.', error: true);
    }
  }

  Future<void> _submit(PaymentSettings settings, CashProvider provider) async {
    final double? amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      showAppSnack(context, context.l10n.t('walletEnterAmount'), error: true);
      return;
    }
    if (_bytes == null) {
      showAppSnack(context, 'أرفق صورة إثبات التحويل أولًا', error: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      await ref.read(walletRepositoryFamilyProvider(widget.captain)).submitTopUp(
            provider: provider,
            amount: amount,
            senderNumber: _sender.text.trim(),
            proofBytes: _bytes!,
            extension: (_proof?.name.split('.').last ?? 'jpg').toLowerCase(),
          );
      if (!mounted) return;
      ref.invalidate(topUpsForProvider(widget.captain));
      ref.invalidate(withdrawalsForProvider(widget.captain));
      showAppSnack(context, 'تم إرسال الطلب. سيُضاف الرصيد بعد اعتماد الإدارة.');
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<PaymentSettings> settingsAsync =
        ref.watch(paymentSettingsForProvider(widget.captain));

    return Scaffold(
      appBar: AppBar(title: const Text('إيداع في المحفظة')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(paymentSettingsForProvider(widget.captain)),
        ),
        data: (PaymentSettings settings) {
          final List<CashProvider> providers = settings.activeProviders;
          if (providers.isEmpty) {
            // Two different reasons land here now: no provider is enabled, or
            // none of the enabled ones has a destination. The sentence has to
            // be true for both — «الإدارة ما فعّلتش أي محفظة» was a lie the
            // moment InstaPay was on with no address.
            return StateViews.empty(
              title: 'الإيداع غير متاح',
              message: 'مفيش وسيلة تحويل متاحة دلوقتي. جرّب لاحقًا أو كلّم الإدارة.',
              icon: Icons.account_balance_wallet_outlined,
            );
          }
          final CashProvider provider = _provider ?? providers.first;
          return ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
            children: <Widget>[
              AppCard(
                color: AppColors.primarySoft,
                borderColor: AppColors.primary.withValues(alpha: 0.25),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.info_outline_rounded, color: AppColors.primaryDark),
                        AppSpacing.w8,
                        Text('خطوات الإيداع', style: theme.textTheme.titleSmall),
                      ],
                    ),
                    AppSpacing.h8,
                    Text(
                      '1. اختر المحفظة وحوّل المبلغ إلى رقم المنصة الظاهر.\n'
                      '2. صوّر إيصال التحويل أو خذ Screenshot.\n'
                      '3. أرفق الصورة وأرسل الطلب — تراجعه الإدارة ويُضاف الرصيد بعد الاعتماد.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              AppSpacing.h16,
              const SectionHeader(title: 'طريقة التحويل', subtitle: 'اختر محفظة الكاش'),
              Row(
                children: providers
                    .map(
                      (CashProvider item) => Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: item == providers.last ? 0 : AppSpacing.sm,
                          ),
                          child: _ProviderCard(
                            provider: item,
                            selected: item == provider,
                            onTap: () => setState(() => _provider = item),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              AppSpacing.h16,
              _TransferNumberCard(
                provider: provider,
                number: settings.numberFor(provider),
              ),
              AppSpacing.h16,
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(
                  labelText: 'مبلغ التحويل',
                  prefixIcon: const Icon(Icons.payments_outlined),
                  suffixText: 'ج.م',
                  helperText: 'الحد الأدنى ${Money.format(settings.minTopUp)}',
                ),
              ),
              AppSpacing.h8,
              Wrap(
                spacing: 8,
                children: <int>[100, 250, 500, 1000]
                    .map(
                      (int value) => ActionChip(
                        label: Text('$value'),
                        onPressed: () => setState(() => _amount.text = '$value'),
                      ),
                    )
                    .toList(),
              ),
              AppSpacing.h12,
              TextField(
                controller: _sender,
                keyboardType: provider.isInstaPay
                    ? TextInputType.emailAddress
                    : TextInputType.phone,
                inputFormatters: provider.isInstaPay
                    ? <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9@._-]')),
                        LengthLimitingTextInputFormatter(60),
                      ]
                    : <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(11),
                      ],
                decoration: InputDecoration(
                  labelText: provider.isInstaPay
                      ? 'حساب إنستا باي الذي حوّلت منه'
                      : 'رقم المحفظة الذي حوّلت منه',
                  prefixIcon: const Icon(Icons.phone_iphone_rounded),
                  hintText: provider.hint,
                  helperText: provider.isInstaPay
                      ? 'عنوان إنستا باي أو رقم الموبايل — لمطابقة التحويل'
                      : 'لازم يبدأ بـ ${provider.prefix} — لمطابقة التحويل',
                ),
              ),
              AppSpacing.h16,
              const SectionHeader(title: 'إثبات التحويل', subtitle: 'صورة واضحة تُظهر المبلغ والتاريخ'),
              AppCard(
                onTap: _submitting ? null : _pickProof,
                child: _bytes == null
                    ? Column(
                        children: <Widget>[
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: AppRadius.mdAll,
                            ),
                            child: Icon(Icons.add_photo_alternate_rounded,
                                color: AppColors.primaryDark, size: 30),
                          ),
                          AppSpacing.h8,
                          Text('إرفاق Screenshot أو صورة الإيصال', style: theme.textTheme.titleSmall),
                          Text('JPG أو PNG — تُضغط تلقائيًا قبل الرفع', style: theme.textTheme.labelSmall),
                        ],
                      )
                    : Stack(
                        children: <Widget>[
                          ClipRRect(
                            borderRadius: AppRadius.mdAll,
                            child: Image.memory(
                              _bytes!,
                              height: 190,
                              width: double.infinity,
                              fit: BoxFit.cover,
                            ),
                          ),
                          // The picture is the button, and it says so inside
                          // itself: a «تغيير» button beside it was a second
                          // target for what the box already does, and a filename
                          // underneath said what the file is called instead of
                          // what tapping it does.
                          PositionedDirectional(
                            start: AppSpacing.s8,
                            bottom: AppSpacing.s8,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                borderRadius: AppRadius.pillAll,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.s10, vertical: AppSpacing.s4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const Icon(Icons.touch_app_rounded,
                                        size: 14, color: Colors.white),
                                    AppSpacing.w4,
                                    Text(
                                      'اضغط لتغيير الصورة',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              AppSpacing.h24,
              AppButton(
                label: 'إرسال طلب الإيداع',
                icon: Icons.send_rounded,
                loading: _submitting,
                onPressed: () => _submit(settings, provider),
              ),
              AppSpacing.h8,
              Text(
                'لا يُضاف الرصيد تلقائيًا. الإدارة تراجع صورة التحويل ورقم المحفظة قبل الاعتماد، وقد يُرفض الطلب إذا لم يطابق التحويل.',
                style: theme.textTheme.labelSmall,
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({required this.provider, required this.selected, required this.onTap});

  final CashProvider provider;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (provider) {
      CashProvider.vodafoneCash => BrandMarks.vodafone,
      CashProvider.etisalatCash => BrandMarks.etisalat,
      CashProvider.instaPay => BrandMarks.instaPay,
    };
    final String badge = switch (provider) {
      CashProvider.vodafoneCash => 'V',
      CashProvider.etisalatCash => 'E',
      CashProvider.instaPay => 'i',
    };
    return InkWell(
      borderRadius: AppRadius.mdAll,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.s12),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.08) : Theme.of(context).colorScheme.surface,
          borderRadius: AppRadius.mdAll,
          border: Border.all(color: selected ? color : Theme.of(context).dividerColor, width: selected ? 1.6 : 1),
        ),
        child: Column(
          children: <Widget>[
            CircleAvatar(
              radius: 18,
              backgroundColor: color,
              child: Text(
                badge,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ),
            AppSpacing.h8,
            Text(
              provider.label,
              style: Theme.of(context).textTheme.titleSmall,
              textAlign: TextAlign.center,
              maxLines: 2,
            ),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: selected ? color : Theme.of(context).colorScheme.outline,
            ),
          ],
        ),
      ),
    );
  }
}

class _TransferNumberCard extends StatelessWidget {
  const _TransferNumberCard({required this.provider, required this.number});

  final CashProvider provider;
  final String number;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            provider.isInstaPay ? 'حوّل إلى حساب إنستا باي' : 'حوّل إلى رقم ${provider.label}',
            style: theme.textTheme.labelSmall,
          ),
          if (number.trim().isEmpty) ...<Widget>[
            AppSpacing.h8,
            Text(
              'الرقم مش متسجّل عند الإدارة بعد — تواصل مع الدعم قبل التحويل.',
              style: theme.textTheme.labelSmall?.copyWith(color: AppColors.danger),
            ),
          ],
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Expanded(
                child: SelectableText(
                  number,
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'نسخ الرقم',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: number));
                  if (context.mounted) showAppSnack(context, 'تم نسخ الرقم');
                },
                icon: const Icon(Icons.copy_rounded),
              ),
            ],
          ),
          Text(
            'بعد التحويل اضغط على أيقونة النسخ لتأكيد الرقم قبل الإرسال.',
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

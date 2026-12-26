import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/project_config_store.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/edge_function_probe.dart';
import '../providers/setup_providers.dart';
import '../../../core/utils/formatters.dart';

/// `/diagnostics` — calls `request-otp` and `verify-otp` over raw HTTP and
/// prints the status line and the untouched response body.
///
/// It exists because the app otherwise only says «تعذّر إرسال الكود»: the SDK
/// throws on every non-2xx and drops the body, so a 401 (gateway), a 404 (never
/// deployed) and a 502 (no messaging provider) are indistinguishable from the UI.
class DiagnosticsScreen extends ConsumerStatefulWidget {
  const DiagnosticsScreen({super.key});

  static const String screenKey = 'diagnostics-screen';

  @override
  ConsumerState<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends ConsumerState<DiagnosticsScreen> {
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _code = TextEditingController();

  String _channel = 'whatsapp';
  bool _busy = false;
  final List<EdgeFunctionCall> _calls = <EdgeFunctionCall>[];

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _digits => Digits.only(_phone.text);

  Future<void> _run({required bool requestOtp, required bool verifyOtp}) async {
    FocusScope.of(context).unfocus();
    final EdgeFunctionProbe probe = ref.read(edgeFunctionProbeProvider);
    setState(() {
      _busy = true;
      _calls.clear();
    });

    try {
      if (requestOtp) {
        final EdgeFunctionCall call = await probe.call('request-otp', <String, dynamic>{
          'phone': _digits,
          'channel': _channel,
        });
        if (!mounted) return;
        setState(() => _calls.add(call));
        final String? debug = call.debugCode;
        if (debug != null) _code.text = debug;
      }
      if (verifyOtp) {
        final EdgeFunctionCall call = await probe.call('verify-otp', <String, dynamic>{
          'phone': _digits,
          'code': _code.text.trim(),
          'channel': _channel,
        });
        if (!mounted) return;
        setState(() => _calls.add(call));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ProjectConfig? project = AppConfig.hasSupabase
        ? ProjectConfig(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey)
        : null;

    return Scaffold(
      key: const ValueKey<String>(DiagnosticsScreen.screenKey),
      appBar: AppBar(title: const Text('تشخيص دوال OTP')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppCard(
                semanticLabel: project == null ? 'لا يوجد مشروع مربوط' : 'المشروع ${project.host}',
                color: project == null ? null : AppColors.success.withValues(alpha: 0.08),
                borderColor: project == null ? AppColors.danger.withValues(alpha: 0.4) : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      project == null ? 'لا يوجد مشروع مربوط' : 'المشروع: ${project.host}',
                      style: theme.textTheme.titleSmall,
                    ),
                    AppSpacing.h4,
                    Text(
                      project == null
                          ? 'اربط المشروع من شاشة /connect أولًا، ثم عد إلى هنا.'
                          : 'النداء يذهب إلى ${project.url}/functions/v1/<name>',
                      style: theme.textTheme.bodySmall,
                      textDirection: TextDirection.ltr,
                    ),
                  ],
                ),
              ),
              AppSpacing.h20,
              Text('ما الذي يُرسل', style: theme.textTheme.titleMedium),
              AppSpacing.h12,
              AppTextField(
                fieldKey: const ValueKey<String>('diagnostics-phone-field'),
                controller: _phone,
                label: 'رقم الموبايل',
                hint: '01012345678',
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                prefixIcon: Icons.phone_rounded,
              ),
              AppSpacing.h12,
              AppTextField(
                fieldKey: const ValueKey<String>('diagnostics-code-field'),
                controller: _code,
                label: 'الكود (لـverify-otp)',
                hint: '1234',
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                prefixIcon: Icons.pin_rounded,
              ),
              AppSpacing.h12,
              Wrap(
                spacing: AppSpacing.s8,
                children: <Widget>[
                  for (final String channel in <String>['whatsapp', 'sms'])
                    ChoiceChip(
                      key: ValueKey<String>('diagnostics-channel-$channel'),
                      label: Text(channel),
                      selected: _channel == channel,
                      onSelected: (_) => setState(() => _channel = channel),
                    ),
                ],
              ),
              AppSpacing.h20,
              AppButton(
                key: const ValueKey<String>('diagnostics-run-both'),
                label: 'نادِ الدالتين بالترتيب',
                icon: Icons.play_arrow_rounded,
                loading: _busy,
                onPressed: _busy ? null : () => _run(requestOtp: true, verifyOtp: true),
              ),
              AppSpacing.h8,
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      key: const ValueKey<String>('diagnostics-run-request'),
                      label: 'request-otp فقط',
                      tone: AppButtonTone.neutral,
                      onPressed: _busy ? null : () => _run(requestOtp: true, verifyOtp: false),
                    ),
                  ),
                  AppSpacing.w8,
                  Expanded(
                    child: AppButton(
                      key: const ValueKey<String>('diagnostics-run-verify'),
                      label: 'verify-otp فقط',
                      tone: AppButtonTone.neutral,
                      onPressed: _busy ? null : () => _run(requestOtp: false, verifyOtp: true),
                    ),
                  ),
                ],
              ),
              AppSpacing.h20,
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('كيف تقرأ النتيجة', style: theme.textTheme.titleSmall),
                    AppSpacing.h8,
                    for (final (String code, String meaning) in const <(String, String)>[
                      ('200', 'الدالة عملت — الجسم يحمل ok أو خطأ تطبيقي مثل invalid_phone'),
                      ('401 / 403', 'بوابة Supabase رفضت الطلب: «Verify JWT» ما زال مفعّلًا'),
                      ('404', 'الدالة غير منشورة بهذا الاسم على المشروع'),
                      ('429', 'طلبات كثيرة — كود الطلب محظور 45 ثانية'),
                      ('502', 'الدالة عملت لكن لا مزوّد رسائل: فعّل OTP_DEBUG'),
                      ('تعذّر الوصول', 'لم يصل الطلب أصلًا: الشبكة أو CORS أو رابط خاطئ'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.s4),
                        child: Text('$code — $meaning', style: theme.textTheme.bodySmall),
                      ),
                  ],
                ),
              ),
              if (_calls.isNotEmpty) ...<Widget>[
                AppSpacing.h24,
                Text('النتائج', style: theme.textTheme.titleMedium),
                AppSpacing.h8,
                for (final EdgeFunctionCall call in _calls) ...<Widget>[
                  _CallCard(call: call),
                  AppSpacing.h12,
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CallCard extends StatelessWidget {
  const _CallCard({required this.call});

  final EdgeFunctionCall call;

  Color get _statusColor {
    if (call.statusCode == null) return AppColors.danger;
    if (call.ok) return AppColors.success;
    if (call.errorCode != null) return AppColors.info;
    return AppColors.danger;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String raw = call.body.isEmpty ? '—' : call.body;

    return AppCard(
      key: ValueKey<String>('diagnostics-result-${call.name}'),
      borderColor: _statusColor.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(call.name, style: theme.textTheme.titleSmall, textDirection: TextDirection.ltr),
              ),
              StatusBadge(label: call.statusLabel, color: _statusColor, filled: call.ok),
            ],
          ),
          AppSpacing.h4,
          Text('${call.durationMs}ms', style: theme.textTheme.bodySmall),
          if (call.errorCode != null)
            Text(
              'error: ${call.errorCode}',
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.info),
              textDirection: TextDirection.ltr,
            ),
          if (call.transportError != null)
            Text(
              call.transportError!,
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
            ),
          AppSpacing.h8,
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 220),
            padding: const EdgeInsets.all(AppSpacing.s12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: AppRadius.smAll,
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                raw,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
          AppSpacing.h8,
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: ValueKey<String>('diagnostics-copy-${call.name}'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: raw));
                if (context.mounted) showAppSnack(context, 'تم نسخ رد ${call.name}');
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('نسخ الرد'),
            ),
          ),
        ],
      ),
    );
  }
}

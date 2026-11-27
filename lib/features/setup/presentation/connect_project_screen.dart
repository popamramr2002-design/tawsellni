import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/config/project_config_store.dart';
import '../../../core/di/app_generation.dart';
import '../../../core/network/supabase_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/backend_connector.dart';
import '../data/project_probe.dart';
import '../domain/project_credentials.dart';
import '../providers/setup_providers.dart';

/// `/connect` — ربط التطبيق بمشروع Supabase من داخل التطبيق.
///
/// Reads the same two public values `--dart-define` would supply (Project URL +
/// anon/publishable key), tests them with one read-only REST call, then stores
/// them on the device and restarts the SDK. It deliberately has no knowledge of
/// migrations: pushing those is a CLI job (`supabase db push`), and the test
/// reports `schemaMissing` when the database is still empty.
class ConnectProjectScreen extends ConsumerStatefulWidget {
  const ConnectProjectScreen({super.key});

  static const String screenKey = 'connect-project-screen';

  @override
  ConsumerState<ConnectProjectScreen> createState() => _ConnectProjectScreenState();
}

class _ConnectProjectScreenState extends ConsumerState<ConnectProjectScreen> {
  late final TextEditingController _url =
      TextEditingController(text: AppConfig.supabaseUrl);
  late final TextEditingController _key =
      TextEditingController(text: AppConfig.supabaseAnonKey);

  bool _obscureKey = true;
  bool _testing = false;
  bool _saving = false;
  String? _error;
  ProbeResult? _probe;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  ProjectConfig? get _current {
    if (!AppConfig.hasSupabase) return null;
    return ProjectConfig(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey);
  }

  ProjectCredentials? _validated() {
    final String? urlError = ProjectCredentials.validateUrl(_url.text);
    final String? keyError = ProjectCredentials.validateAnonKey(_key.text);
    if (urlError != null || keyError != null) {
      setState(() => _error = urlError ?? keyError);
      return null;
    }
    setState(() => _error = null);
    return ProjectCredentials(
      url: ProjectCredentials.normalizeUrl(_url.text),
      anonKey: _key.text.trim(),
    );
  }

  Future<void> _test() async {
    final ProjectCredentials? credentials = _validated();
    if (credentials == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _probe = null;
    });
    final ProbeResult result = await ref.read(projectProbeProvider).check(credentials);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _probe = result;
    });
  }

  Future<void> _save() async {
    final ProjectCredentials? credentials = _validated();
    if (credentials == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _probe = null;
    });

    try {
      final ConnectOutcome outcome =
          await ref.read(backendConnectorProvider).connect(credentials);
      if (!mounted) return;
      if (!outcome.connected) {
        setState(() {
          _saving = false;
          _probe = outcome.probe;
          _error = outcome.probe.message;
        });
        return;
      }

      ref.read(appGenerationProvider.notifier).state++;
      ref.invalidate(supabaseClientProvider);
      ref.invalidate(demoModeProvider);
      setState(() {
        _saving = false;
        _probe = outcome.probe;
        _error = null;
      });
      showAppSnack(context, 'تم ربط المشروع ${credentials.projectRef}');
      // The login screen pushed this route; popping returns there with the new
      // client already active. If this route is the root, nothing to pop.
      await Navigator.of(context).maybePop();
    } on BackendConnectException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'تعذّر ربط المشروع: $error';
      });
    }
  }

  Future<void> _disconnect() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('فصل المشروع'),
        content: const Text('سيعود التطبيق إلى وضع الديمو حتى تربط مشروعًا مرة أخرى.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            key: const ValueKey<String>('connect-disconnect-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('فصل'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref.read(backendConnectorProvider).disconnect();
    if (!mounted) return;
    ref.read(appGenerationProvider.notifier).state++;
    ref.invalidate(supabaseClientProvider);
    ref.invalidate(demoModeProvider);
    setState(() {
      _probe = null;
      _error = null;
      _url.text = '';
      _key.text = '';
    });
    showAppSnack(context, 'تم فصل المشروع — التطبيق الآن في وضع الديمو');
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ProjectConfig? current = _current;

    return Scaffold(
      key: const ValueKey<String>(ConnectProjectScreen.screenKey),
      appBar: AppBar(title: const Text('ربط مشروع Supabase')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppCard(
                key: const ValueKey<String>('connect-status-card'),
                semanticLabel: current == null
                    ? 'التطبيق في وضع الديمو'
                    : 'متصل بمشروع ${current.host}',
                color: current == null ? null : AppColors.success.withValues(alpha: 0.08),
                borderColor: current == null ? null : AppColors.success.withValues(alpha: 0.4),
                child: Row(
                  children: <Widget>[
                    Icon(
                      current == null ? Icons.science_rounded : Icons.cloud_done_rounded,
                      color: current == null ? AppColors.textSecondary : AppColors.success,
                    ),
                    AppSpacing.w12,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            current == null ? 'وضع الديمو' : 'متصل بالمشروع',
                            style: theme.textTheme.titleSmall,
                          ),
                          AppSpacing.h4,
                          Text(
                            current == null
                                ? 'لا يوجد مشروع مربوط — البيانات محلية على الجهاز.'
                                : '${current.host} · ${current.projectRef}',
                            style: theme.textTheme.bodySmall,
                            textDirection: TextDirection.ltr,
                          ),
                        ],
                      ),
                    ),
                    if (current != null)
                      const StatusBadge(label: 'نشط', color: AppColors.success, filled: true),
                  ],
                ),
              ),
              AppSpacing.h20,
              Text('بيانات المشروع', style: theme.textTheme.titleMedium),
              AppSpacing.h4,
              Text(
                'من لوحة Supabase: Settings → API. القيمتان عامتان (URL + anon key)؛ '
                'لا تُلصق مفتاح service_role في التطبيق أبدًا.',
                style: theme.textTheme.bodySmall,
              ),
              AppSpacing.h16,
              AppTextField(
                fieldKey: const ValueKey<String>('connect-url-field'),
                controller: _url,
                label: 'Project URL',
                hint: 'https://xxxxxxxxxxxx.supabase.co',
                keyboardType: TextInputType.url,
                textDirection: TextDirection.ltr,
                prefixIcon: Icons.link_rounded,
              ),
              AppSpacing.h12,
              AppTextField(
                fieldKey: const ValueKey<String>('connect-key-field'),
                controller: _key,
                label: 'المفتاح العام (anon / publishable)',
                hint: 'eyJhbGciOi… أو sb_publishable_…',
                textDirection: TextDirection.ltr,
                obscureText: _obscureKey,
                maxLines: 1,
                prefixIcon: Icons.key_rounded,
                suffix: IconButton(
                  key: const ValueKey<String>('connect-toggle-key'),
                  tooltip: _obscureKey ? 'إظهار المفتاح' : 'إخفاء المفتاح',
                  icon: Icon(_obscureKey ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                  onPressed: () => setState(() => _obscureKey = !_obscureKey),
                ),
              ),
              if (_error != null) ...<Widget>[
                AppSpacing.h12,
                Semantics(
                  liveRegion: true,
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.error_outline_rounded, size: 18, color: AppColors.danger),
                      AppSpacing.w8,
                      Expanded(
                        child: Text(
                          _error!,
                          key: const ValueKey<String>('connect-error'),
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.danger),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_probe != null) ...<Widget>[
                AppSpacing.h12,
                _ProbeBanner(result: _probe!),
              ],
              AppSpacing.h20,
              AppButton(
                key: const ValueKey<String>('connect-test-button'),
                label: 'اختبار الاتصال',
                icon: Icons.wifi_tethering_rounded,
                tone: AppButtonTone.neutral,
                loading: _testing,
                onPressed: _saving ? null : _test,
              ),
              AppSpacing.h12,
              AppButton(
                key: const ValueKey<String>('connect-save-button'),
                label: current == null ? 'حفظ وربط المشروع' : 'تحديث الربط',
                icon: Icons.link_rounded,
                loading: _saving,
                onPressed: _testing ? null : _save,
              ),
              if (current != null) ...<Widget>[
                AppSpacing.h8,
                Center(
                  child: TextButton(
                    key: const ValueKey<String>('connect-disconnect-button'),
                    onPressed: _saving ? null : _disconnect,
                    child: const Text('فصل المشروع والعودة للديمو'),
                  ),
                ),
              ],
              AppSpacing.h24,
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.terminal_rounded, size: 18, color: AppColors.primary),
                        AppSpacing.w8,
                        Text('ما لا تفعله هذه الشاشة', style: theme.textTheme.titleSmall),
                      ],
                    ),
                    AppSpacing.h8,
                    Text(
                      'الترحيلات والدوال تُنشر من سطر الأوامر: supabase db push ثم '
                      'supabase functions deploy. الشاشة تربط التطبيق فقط، '
                      'ثم يخبرك اختبار الاتصال إن كانت الجداول ناقصة.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              AppSpacing.h12,
              AppButton(
                key: const ValueKey<String>('connect-diagnostics-button'),
                label: 'تشخيص دوال OTP (الحالة + الرد الخام)',
                icon: Icons.medical_information_outlined,
                tone: AppButtonTone.neutral,
                onPressed: () => context.push(AppRoutes.diagnostics),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProbeBanner extends StatelessWidget {
  const _ProbeBanner({required this.result});

  final ProbeResult result;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon) = switch (result.status) {
      ProbeStatus.ok => (AppColors.success, Icons.check_circle_rounded),
      ProbeStatus.schemaMissing => (AppColors.info, Icons.storage_rounded),
      ProbeStatus.unauthorized => (AppColors.danger, Icons.lock_rounded),
      ProbeStatus.unreachable => (AppColors.danger, Icons.cloud_off_rounded),
      ProbeStatus.serverError => (AppColors.danger, Icons.report_gmailerrorred_rounded),
    };

    return Container(
      key: const ValueKey<String>('connect-probe-status'),
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          AppSpacing.w8,
          Expanded(
            child: Text(
              result.message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

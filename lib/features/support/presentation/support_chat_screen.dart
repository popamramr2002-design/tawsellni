import 'dart:async';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/l10n/locale_controller.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/support_models.dart';

/// `/support/chat` — the person's one conversation with the admin.
///
/// One thread per account, for every role. It does not need an order to exist:
/// anybody can open it from the support screen and write. A message may carry
/// the order it is about, and that reference is shown inside the thread.
///
/// Reads are a plain select on a timer, so this works on a weak connection
/// without depending on the realtime publication. A send that fails keeps the
/// text in the box and says so; it never clears the box on a failure.
class SupportChatScreen extends ConsumerStatefulWidget {
  const SupportChatScreen({super.key, this.orderKind, this.orderId});

  static const String screenKey = 'support-chat-screen';

  /// When opened from an order, the order the next message is about.
  final String? orderKind;
  final String? orderId;

  @override
  ConsumerState<SupportChatScreen> createState() => _SupportChatScreenState();
}

class _SupportChatScreenState extends ConsumerState<SupportChatScreen> {
  List<String> _quickRepliesOf(AppLocalizations l10n) => <String>[
    l10n.t('supportQuickAccount'),
    l10n.t('supportQuickLate'),
    l10n.t('supportQuickPayment'),
    l10n.t('supportQuickHelp'),
  ];

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();

  List<SupportMessage> _messages = const <SupportMessage>[];
  String? _threadId;
  bool _loading = true;
  bool _sending = false;
  String? _loadError;
  String? _sendError;
  Timer? _timer;
  int _lastCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
    // Poll rather than subscribe: no realtime publication to depend on.
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final SupportThread? thread = await ref.read(supportRepositoryProvider).supportThread();
      if (thread == null) {
        if (!mounted) return;
        setState(() {
          _threadId = null;
          _messages = const <SupportMessage>[];
          _loading = false;
          _loadError = null;
        });
        return;
      }
      final List<SupportMessage> messages =
          await ref.read(supportRepositoryProvider).supportMessages(thread.id);
      await ref.read(supportRepositoryProvider).markSupportRead(thread.id);
      if (!mounted) return;
      setState(() {
        _threadId = thread.id;
        _messages = messages;
        _loading = false;
        _loadError = null;
      });
      if (messages.length != _lastCount) {
        _lastCount = messages.length;
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = AppErrors.message(error);
      });
    }
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _send() async {
    final String text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      await ref.read(supportRepositoryProvider).sendSupportMessage(
            text,
            orderKind: widget.orderKind,
            orderId: widget.orderId,
          );
      if (!mounted) return;
      _controller.clear();
      await _load(silent: true);
    } catch (error) {
      // The text stays in the box. Losing what somebody typed on a bad
      // connection is the one failure that is not allowed here.
      if (!mounted) return;
      setState(() => _sendError = context.l10n.t('supportSendFailedKeepText', <String, Object?>{'error': AppErrors.message(error)}));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>(SupportChatScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.l10n.t('supportAppBarTitle')),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            if (widget.orderId != null)
              Container(
                width: double.infinity,
                color: AppColors.primarySoft,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s16,
                  vertical: AppSpacing.s8,
                ),
                child: Text(
                  context.l10n.t('supportOrderBanner', <String, Object?>{
                    'id': widget.orderId!.length > 8 ? widget.orderId!.substring(0, 8) : widget.orderId,
                  }),
                  style: AppTextStyles.caption11(AppColors.primaryDark),
                ),
              ),
            Expanded(child: _buildBody()),
            if (_sendError != null)
              Container(
                width: double.infinity,
                color: AppColors.dangerBg,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s16,
                  vertical: AppSpacing.s8,
                ),
                child: Text(
                  _sendError!,
                  style: AppTextStyles.caption11(AppColors.danger),
                ),
              ),
            _QuickReplies(
              onPick: (String text) {
                _controller.text = text;
                _controller.selection = TextSelection.collapsed(offset: text.length);
              },
            ),
            _Composer(controller: _controller, sending: _sending, onSend: _send),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const LoadingSkeleton(itemCount: 5, height: 46);
    }
    if (_loadError != null) {
      return ErrorState(message: _loadError!, onRetry: _load);
    }
    if (_messages.isEmpty) {
      return EmptyState(
        title: context.l10n.t('supportEmptyTitle'),
        message: context.l10n.t('supportEmptyBody'),
        icon: Icons.support_agent_rounded,
      );
    }
    return ListView.builder(
      key: const ValueKey<String>('support-chat-list'),
      controller: _scroll,
      padding: AppSpacing.page,
      itemCount: _messages.length,
      itemBuilder: (BuildContext context, int index) {
        final SupportMessage message = _messages[index];
        return _Bubble(key: ValueKey<String>('support-bubble-${message.id}'), message: message);
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.message});

  final SupportMessage message;

  @override
  Widget build(BuildContext context) {
    final bool mine = !message.fromAdmin;
    final String? order = message.orderLabel;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.s8),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        decoration: BoxDecoration(
          color: mine ? AppColors.primary : AppColors.surface,
          borderRadius: AppRadius.lgAll,
          border: Border.all(color: mine ? AppColors.primary : AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              mine ? context.l10n.t('supportMe') : context.l10n.t('supportAppBarTitle'),
              style: AppTextStyles.micro9(
                mine ? Colors.white.withValues(alpha: 0.8) : AppColors.textTertiary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              message.body,
              style: AppTextStyles.body13(mine ? Colors.white : AppColors.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(
              order == null ? _time(message.createdAt) : '${_time(message.createdAt)} · $order',
              style: AppTextStyles.micro9(
                mine ? Colors.white.withValues(alpha: 0.75) : AppColors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

class _QuickReplies extends StatelessWidget {
  const _QuickReplies({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final List<String> replies = <String>[
      context.l10n.t('supportQuickAccount'),
      context.l10n.t('supportQuickLate'),
      context.l10n.t('supportQuickPayment'),
      context.l10n.t('supportQuickHelp'),
    ];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
        children: <Widget>[
          for (int i = 0; i < replies.length; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
              child: ActionChip(
                key: ValueKey<String>('support-quick-$i'),
                label: Text(
                  replies[i],
                  style: AppTextStyles.caption11(AppColors.primary),
                ),
                onPressed: () => onPick(replies[i]),
              ),
            ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.sending, required this.onSend});

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.s12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              key: const ValueKey<String>('support-input'),
              controller: controller,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: InputDecoration(
                hintText: context.l10n.t('supportHint'),
                filled: true,
                fillColor: AppColors.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s12,
                  vertical: AppSpacing.s12,
                ),
                border: const OutlineInputBorder(
                  borderRadius: AppRadius.pillAll,
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          AppSpacing.w8,
          Semantics(
            button: true,
            label: context.l10n.t('supportSend'),
            child: IconButton.filled(
              key: const ValueKey<String>('support-send'),
              onPressed: sending ? null : onSend,
              icon: sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
            ),
          ),
        ],
      ),
    );
  }
}

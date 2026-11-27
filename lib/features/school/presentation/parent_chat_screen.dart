import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/student_models.dart';
import 'providers/school_providers.dart';

/// `/parent/chat/:routeId` — the guardian's thread with the line's matron.
///
/// Gated by `school_parent_enabled`. Sending reloads the thread from the
/// repository instead of appending locally, so a failed write never shows a
/// message the other side did not get.
class ParentChatScreen extends ConsumerStatefulWidget {
  const ParentChatScreen({super.key, required this.lineId});

  static const String screenKey = 'parent-chat-screen';

  final String lineId;

  @override
  ConsumerState<ParentChatScreen> createState() => _ParentChatScreenState();
}

class _ParentChatScreenState extends ConsumerState<ParentChatScreen> {
  static const List<String> _quickReplies = <String>[
    'الحافلة وصلت؟',
    'ابني نازل حالًا',
    'شكرًا، وصل البيت',
    'اتصل بي من فضلك',
  ];

  final TextEditingController _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final String text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref
          .read(schoolRepositoryForProvider(false))
          .sendMessage(widget.lineId, text);
      if (!mounted) return;
      _controller.clear();
      ref.invalidate(parentMessagesProvider(widget.lineId));
    } catch (_) {
      if (mounted) AppToast.error(context, 'تعذّر إرسال الرسالة.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<ParentMessage>> async =
        ref.watch(parentMessagesProvider(widget.lineId));

    return Scaffold(
      key: const ValueKey<String>(ParentChatScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('محادثة الخط'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: async.when(
                loading: () => const LoadingSkeleton(itemCount: 4, height: 52),
                error: (Object error, _) => ErrorState(
                  message: 'تعذّر تحميل الرسائل.',
                  onRetry: () => ref.invalidate(parentMessagesProvider(widget.lineId)),
                ),
                data: (List<ParentMessage> messages) {
                  if (messages.isEmpty) {
                    return const EmptyState(
                      title: 'لا رسائل بعد',
                      message: 'ابدأ المحادثة مع مشرفة الخط لتنسيق موعد الحافلة.',
                      icon: Icons.chat_bubble_outline_rounded,
                    );
                  }
                  return ListView.builder(
                    key: const ValueKey<String>('parent-chat-list'),
                    padding: AppSpacing.page,
                    itemCount: messages.length,
                    itemBuilder: (BuildContext context, int index) {
                      final ParentMessage message = messages[index];
                      return _Bubble(
                        key: ValueKey<String>('parent-message-${message.id}'),
                        message: message,
                      );
                    },
                  );
                },
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
                children: <Widget>[
                  for (int i = 0; i < _quickReplies.length; i++)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
                      child: ActionChip(
                        key: ValueKey<String>('parent-quick-$i'),
                        label: Text(
                          _quickReplies[i],
                          style: AppTextStyles.caption11(AppColors.primary),
                        ),
                        onPressed: () {
                          setState(() {
                            _controller.text = _quickReplies[i];
                            _controller.selection = TextSelection.collapsed(
                              offset: _quickReplies[i].length,
                            );
                          });
                        },
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(AppSpacing.s12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('parent-chat-input'),
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'اكتب رسالة…',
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
                  IconButton.filled(
                    key: const ValueKey<String>('parent-chat-send'),
                    onPressed: _sending || _controller.text.trim().isEmpty
                        ? null
                        : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 19),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.message});

  final ParentMessage message;

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.s8),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s12,
          vertical: AppSpacing.s8,
        ),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.76),
        decoration: BoxDecoration(
          color: mine ? AppColors.primary : AppColors.surface,
          borderRadius: AppRadius.lgAll,
          border: Border.all(color: mine ? AppColors.primary : AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (!mine) ...<Widget>[
              Text(
                message.senderName,
                style: AppTextStyles.micro9(AppColors.textTertiary),
              ),
              const SizedBox(height: 2),
            ],
            Text(
              message.body,
              style: AppTextStyles.body13(mine ? Colors.white : AppColors.textPrimary),
            ),
            if (message.createdAt != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                _time(message.createdAt!),
                style: AppTextStyles.micro9(
                  mine ? Colors.white.withValues(alpha: 0.75) : AppColors.textTertiary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
}

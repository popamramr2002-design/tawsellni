import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/entities/ride_models.dart';
import '../providers/ride_providers.dart';

/// `/ride/chat/:id` — the rider ↔ captain thread of one ride.
///
/// Messages come from `public.messages` (`order_id` = ride id) through the
/// repository stream, which is the realtime subscription; the fallback polling
/// path is the same provider family used by the tracking screen.
class RideChatScreen extends ConsumerStatefulWidget {
  const RideChatScreen({super.key, required this.rideId});

  static const String screenKey = 'ride-chat-screen';

  final String rideId;

  @override
  ConsumerState<RideChatScreen> createState() => _RideChatScreenState();
}

class _RideChatScreenState extends ConsumerState<RideChatScreen> {
  static const List<String> _quickReplies = <String>[
    'أنا في الانتظار',
    'أنا عند البوابة',
    'استعجل لو سمحت',
    'شكرًا',
  ];

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _lastCount = 0;
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<RideMessage>> async = ref.watch(rideMessagesProvider(widget.rideId));

    return Scaffold(
      key: const ValueKey<String>(RideChatScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('محادثة المشوار'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: async.when(
                loading: () => const LoadingSkeleton(itemCount: 5, height: 46),
                error: (Object error, _) => ErrorState(
                  message: 'تعذّر تحميل الرسائل.',
                  onRetry: () => ref.invalidate(rideMessagesProvider(widget.rideId)),
                ),
                data: (List<RideMessage> messages) {
                  if (messages.length != _lastCount) {
                    _lastCount = messages.length;
                    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
                  }
                  if (messages.isEmpty) {
                    return const EmptyState(
                      title: 'لا رسائل بعد',
                      message: 'ابدأ المحادثة مع الكابتن لتنسيق نقطة الالتقاء.',
                      icon: Icons.chat_bubble_outline_rounded,
                    );
                  }
                  return ListView.builder(
                    key: const ValueKey<String>('chat-list'),
                    controller: _scroll,
                    padding: AppSpacing.page,
                    itemCount: messages.length,
                    itemBuilder: (BuildContext context, int index) {
                      final RideMessage message = messages[index];
                      return _Bubble(
                        key: ValueKey<String>('chat-bubble-${message.id}'),
                        message: message,
                      );
                    },
                  );
                },
              ),
            ),
            _QuickReplies(
              onPick: (String text) {
                _controller.text = text;
                _controller.selection = TextSelection.collapsed(offset: text.length);
              },
            ),
            _Composer(
              controller: _controller,
              sending: _sending,
              onSend: _send,
            ),
          ],
        ),
      ),
    );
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
    setState(() => _sending = true);
    try {
      await ref.read(rideRepositoryProvider).sendMessage(widget.rideId, text);
      _controller.clear();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر إرسال الرسالة')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.message});

  final RideMessage message;

  @override
  Widget build(BuildContext context) {
    final bool mine = message.mine;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.s8),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12, vertical: AppSpacing.s8),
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
            Text(
              message.body,
              style: AppTextStyles.body13(mine ? Colors.white : AppColors.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(
              _time(message.createdAt),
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
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
        children: <Widget>[
          for (int i = 0; i < _RideChatScreenState._quickReplies.length; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.s8),
              child: ActionChip(
                key: ValueKey<String>('chat-quick-$i'),
                label: Text(
                  _RideChatScreenState._quickReplies[i],
                  style: AppTextStyles.caption11(AppColors.primary),
                ),
                onPressed: () => onPick(_RideChatScreenState._quickReplies[i]),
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
              key: const ValueKey<String>('chat-input'),
              controller: controller,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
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
          Semantics(
            button: true,
            label: 'إرسال',
            child: IconButton.filled(
              key: const ValueKey<String>('chat-send'),
              onPressed: sending ? null : onSend,
              icon: sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 19),
            ),
          ),
        ],
      ),
    );
  }
}

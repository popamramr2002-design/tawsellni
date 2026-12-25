import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/buttons.dart';
import '../../order_chat/domain/order_chat_models.dart';
import '../../order_chat/presentation/order_chat_screen.dart';
import '../../order_chat/providers/order_chat_providers.dart';
import '../data/call_engine.dart';
import '../domain/order_call_models.dart';
import '../providers/order_call_providers.dart';

/// One call, in the app, with neither side's number anywhere in it.
///
/// The record is the server's: the screen asks for a call, the server decides
/// whether these two people may have one, and every state it shows comes back
/// from `call_records`. The audio is a peer connection with free STUN, and when
/// it cannot connect the screen says so in Arabic and offers the conversation
/// instead of ringing into silence.
class OrderCallScreen extends ConsumerStatefulWidget {
  const OrderCallScreen({
    super.key,
    required this.kind,
    required this.orderId,
    required this.peerId,
    required this.peerName,
    this.callId,
    this.reference,
  });

  static const String screenKey = 'order-call-screen';

  final OrderChatKind kind;
  final String orderId;
  final String peerId;
  final String peerName;

  /// Set when the call already exists (the person is answering one). Null when
  /// this screen is the one starting it.
  final String? callId;
  final String? reference;

  bool get isIncoming => callId != null;

  @override
  ConsumerState<OrderCallScreen> createState() => _OrderCallScreenState();
}

class _OrderCallScreenState extends ConsumerState<OrderCallScreen> {
  late final CallEngine _engine;
  StreamSubscription<CallPhase>? _phaseSub;
  Timer? _ticker;

  String? _callId;
  CallPhase _phase = CallPhase.idle;
  String? _failure;
  Duration _elapsed = Duration.zero;
  DateTime? _connectedAt;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _engine = ref.read(callEngineFactoryProvider)();
    _phaseSub = _engine.phases.listen((CallPhase phase) {
      if (!mounted) return;
      setState(() {
        _phase = phase;
        final String? key = _engine.failureKey;
        _failure = key == null ? null : context.l10n.t(key);
      });
      if (phase == CallPhase.connected) _startTicker();
    });
    _callId = widget.callId;
    if (widget.isIncoming) {
      unawaited(_engine.startCallee(widget.callId!, _myId ?? ''));
    } else {
      unawaited(_start());
    }
  }

  String? get _myId => ref.read(orderChatMyIdProvider);

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    final OrderCall? call = await ref.read(orderCallRepositoryProvider).start(
          kind: widget.kind,
          orderId: widget.orderId,
          calleeId: widget.peerId,
        );
    if (!mounted) return;
    if (call == null) {
      setState(() {
        _phase = CallPhase.failed;
        _failure = context.l10n.t('callCannotStart');
      });
      return;
    }
    setState(() {
      _callId = call.id;
      _phase = CallPhase.ringing;
    });
    await _engine.startCaller(call.id, _myId ?? '');
  }

  Future<void> _answer() async {
    final String? callId = _callId;
    if (callId == null) return;
    final bool ok = await ref.read(orderCallRepositoryProvider).answer(callId);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _phase = CallPhase.failed;
        _failure = context.l10n.t('callCannotStart');
      });
      return;
    }
    await _engine.beginMedia();
  }

  Future<void> _hangUp({String status = 'ended'}) async {
    final String? callId = _callId;
    if (callId != null) {
      await ref.read(orderCallRepositoryProvider).end(callId, status: status);
    }
    await _engine.hangUp();
  }

  void _startTicker() {
    _connectedAt ??= DateTime.now();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _connectedAt == null) return;
      setState(() => _elapsed = DateTime.now().difference(_connectedAt!));
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _phaseSub?.cancel();
    unawaited(_engine.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The server's answer, not the screen's hope: the moment the row says
    // answered, both phones start building the media path.
    final OrderCall? live = ref.watch(orderCallLiveProvider(
      OrderChatOrder(kind: widget.kind, orderId: widget.orderId),
    ));
    if (live != null &&
        live.id == _callId &&
        live.status == OrderCallStatus.answered &&
        (_phase == CallPhase.ringing || _phase == CallPhase.idle)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _engine.beginMedia());
    }

    return Scaffold(
      key: const ValueKey<String>(OrderCallScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(context.l10n.t('callTitle')),
      ),
      body: SafeArea(
        child: Padding(
          padding: AppSpacing.page,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              CircleAvatar(
                radius: 44,
                backgroundColor: AppColors.primarySoft,
                child: Text(
                  widget.peerName.trim().isEmpty ? '؟' : widget.peerName.trim().characters.first,
                  style: AppTextStyles.h1(AppColors.primaryDark),
                ),
              ),
              AppSpacing.h16,
              Text(widget.peerName, style: AppTextStyles.h2(AppColors.textPrimary)),
              if ((widget.reference ?? '').trim().isNotEmpty) ...<Widget>[
                AppSpacing.h4,
                Text(
                  widget.reference!.trim(),
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
              ],
              AppSpacing.h12,
              Text(
                _statusLine(context),
                key: const ValueKey<String>('order-call-status'),
                textAlign: TextAlign.center,
                style: AppTextStyles.body13(
                  _phase == CallPhase.failed ? AppColors.danger : AppColors.textSecondary,
                ),
              ),
              AppSpacing.h24,
              if (_phase == CallPhase.failed) ...<Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('order-call-to-chat'),
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => OrderChatScreen(
                          kind: widget.kind,
                          orderId: widget.orderId,
                          reference: widget.reference,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.forum_rounded, size: 18),
                  label: Text(context.l10n.t('orderChatOpen')),
                ),
                AppSpacing.h12,
              ],
              _actions(context),
            ],
          ),
        ),
      ),
    );
  }

  String _statusLine(BuildContext context) {
    switch (_phase) {
      case CallPhase.ringing:
        return widget.isIncoming
            ? context.l10n.t('callIncoming')
            : context.l10n.t('callRinging');
      case CallPhase.connecting:
        return context.l10n.t('callConnecting');
      case CallPhase.connected:
        return '${context.l10n.t('callConnected')} · ${_clock(_elapsed)}';
      case CallPhase.failed:
        return _failure ?? context.l10n.t('callFailedTitle');
      case CallPhase.ended:
        return context.l10n.t('callEnded');
      case CallPhase.idle:
        return context.l10n.t('callConnecting');
    }
  }

  String _clock(Duration value) {
    final String minutes = value.inMinutes.toString().padLeft(2, '0');
    final String seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget _actions(BuildContext context) {
    if (_phase == CallPhase.failed || _phase == CallPhase.ended) {
      return PrimaryButton(
        key: const ValueKey<String>('order-call-close'),
        label: context.l10n.t('close'),
        icon: Icons.close_rounded,
        onPressed: () => Navigator.of(context).maybePop(),
      );
    }
    if (widget.isIncoming && _phase != CallPhase.connected) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _round(
            key: 'order-call-decline',
            icon: Icons.call_end_rounded,
            colour: AppColors.danger,
            label: context.l10n.t('callDecline'),
            onPressed: () => _hangUp(status: 'declined'),
          ),
          AppSpacing.w24,
          _round(
            key: 'order-call-answer',
            icon: Icons.call_rounded,
            colour: AppColors.success,
            label: context.l10n.t('callAnswer'),
            onPressed: _answer,
          ),
        ],
      );
    }
    return _round(
      key: 'order-call-hangup',
      icon: Icons.call_end_rounded,
      colour: AppColors.danger,
      label: context.l10n.t('callHangUp'),
      onPressed: () => _hangUp(),
    );
  }

  Widget _round({
    required String key,
    required IconData icon,
    required Color colour,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Column(
      children: <Widget>[
        IconButton.filled(
          key: ValueKey<String>(key),
          onPressed: onPressed,
          style: IconButton.styleFrom(backgroundColor: colour),
          iconSize: 28,
          padding: const EdgeInsets.all(AppSpacing.s16),
          icon: Icon(icon, color: Colors.white),
        ),
        AppSpacing.h8,
        Text(label, style: AppTextStyles.caption11(AppColors.textSecondary)),
      ],
    );
  }
}

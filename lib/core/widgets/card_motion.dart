import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The motion every card on the home screen shares.
///
/// Four moves, one place, so a card added later behaves like the ones already
/// there instead of inventing its own timing:
///
/// * **slide** — the card rises into place instead of appearing,
/// * **stagger** — each card starts a little after the one before it, so the
///   grid arrives as a row of cards and not as one flash,
/// * **tilt** — a card leans under the finger and settles back on release, so
///   the tap is felt before the next screen opens,
/// * **shake** — a card that refuses a tap says so by moving, which is the only
///   feedback a rider gets when the thing they pressed will not open.
///
/// Motion is decoration only: every animation is driven by a controller that
/// runs once, respects `MediaQuery.disableAnimations` (the platform's "reduce
/// motion" switch) and never gates a tap. A card is pressable at frame zero.
class CardMotion extends StatefulWidget {
  const CardMotion({
    super.key,
    required this.child,
    this.index = 0,
    this.tilt = true,
    this.slide = true,
    this.stagger = true,
  });

  final Widget child;

  /// Position in its list. Only the delay uses it, and it is capped, so a long
  /// catalogue does not leave the last card waiting a second and a half.
  final int index;

  /// Lean under the finger.
  final bool tilt;

  /// Rise into place on first build.
  final bool slide;

  /// Start after the cards before this one.
  final bool stagger;

  /// The longest a card waits for its turn, whatever its position.
  ///
  /// The whole entrance, last card included, finishes inside 270 ms: the home
  /// goldens settle with a 300 ms pump, and an entrance longer than that would
  /// leave the last cards half-faded in every baseline.
  static const Duration _maxStagger = Duration(milliseconds: 90);
  static const Duration _step = Duration(milliseconds: 18);
  static const Duration _entrance = Duration(milliseconds: 180);
  static const Duration _shake = Duration(milliseconds: 380);

  @override
  State<CardMotion> createState() => CardMotionState();
}

class CardMotionState extends State<CardMotion> with TickerProviderStateMixin {
  late final AnimationController _entrance;
  late final AnimationController _shakeController;
  late final Animation<double> _fade;
  late final Animation<Offset> _rise;

  /// Pressed state lives in a notifier, not in `setState`: a pointer down that
  /// rebuilds the card's own subtree can cost the card the tap it was pressed
  /// for, which is exactly what broke the travel card's tap in the widget tests.
  final ValueNotifier<bool> _pressed = ValueNotifier<bool>(false);
  bool _entranceDone = false;

  @override
  void initState() {
    super.initState();
    // The stagger is part of the entrance, not a timer in front of it: the
    // controller runs the whole window and each card simply starts its curve
    // later. A `Future.delayed` here would leave a pending timer behind in
    // widget tests and leave the card invisible until the test clock moved.
    final int steps = widget.stagger ? math.min(widget.index, 4) : 0;
    final Duration delay = Duration(
      milliseconds: math.min(
        steps * CardMotion._step.inMilliseconds,
        CardMotion._maxStagger.inMilliseconds,
      ),
    );
    final Duration window = delay + CardMotion._entrance;
    final double start =
        (delay.inMilliseconds / window.inMilliseconds).clamp(0.0, 0.95);
    _entrance = AnimationController(vsync: this, duration: window);
    _shakeController =
        AnimationController(vsync: this, duration: CardMotion._shake);
    _fade = CurvedAnimation(
      parent: _entrance,
      curve: Interval(start, 1.0, curve: Curves.easeOutCubic),
    );
    _rise = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(_fade);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entranceDone) return;
    _entranceDone = true;
    // Reduce motion: the card is simply there. Nothing waits on this either
    // way — the tap target is the full card from the first frame.
    if (!widget.slide || MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _entrance.value = 1;
      return;
    }
    _entrance.forward();
  }

  /// Refuse a tap: the card moves twice, quickly, and stops.
  void shake() {
    if (!mounted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return;
    _shakeController.forward(from: 0);
  }

  @override
  void dispose() {
    _pressed.dispose();
    _entrance.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget card = ValueListenableBuilder<bool>(
      valueListenable: _pressed,
      child: widget.child,
      builder: (BuildContext context, bool pressed, Widget? child) => AnimatedScale(
        scale: pressed && widget.tilt ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedRotation(
          turns: pressed && widget.tilt ? 0.004 : 0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
    );

    // Raw pointer events, not a gesture recogniser: the card keeps its own tap
    // handling and this never competes with it in the gesture arena.
    final Widget interactive = Listener(
      onPointerDown: widget.tilt ? (_) => _pressed.value = true : null,
      onPointerUp: widget.tilt ? (_) => _pressed.value = false : null,
      onPointerCancel:
          widget.tilt ? (_) => _pressed.value = false : null,
      child: card,
    );

    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _rise,
        child: AnimatedBuilder(
          animation: _shakeController,
          builder: (BuildContext context, Widget? child) {
            final double t = _shakeController.value;
            // Two full swings that decay to nothing.
            final double dx = t == 0
                ? 0
                : math.sin(t * math.pi * 4) * 6 * (1 - t);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: interactive,
        ),
      ),
    );
  }
}

/// Finds the [CardMotion] above a card so a tap that will not open anything can
/// say so without the screen holding a controller per card.
class CardMotionScope extends StatelessWidget {
  const CardMotionScope({super.key, required this.child});

  final Widget child;

  static CardMotionState? of(BuildContext context) =>
      context.findAncestorStateOfType<CardMotionState>();

  /// Shakes the card this widget sits in, if there is one.
  static void refuse(BuildContext context) => of(context)?.shake();

  @override
  Widget build(BuildContext context) => child;
}

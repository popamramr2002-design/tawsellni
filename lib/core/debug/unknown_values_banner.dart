import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../utils/json_utils.dart';

/// A strip that appears in a debug build when the app parsed a value it did not
/// know (see [recordUnknownValue]).
///
/// It exists for one failure in particular: `enumByName(..., UserRole.rider)`
/// turns an unknown role — a cook, say — into a rider with no error at all. The
/// screen that follows then reads as "the app is weird" instead of as a bug.
/// Here it reads as a bug.
///
/// In release this is [child] and nothing else: the list is never filled, the
/// timer never starts, and the layout is exactly what it was.
class UnknownValuesBanner extends StatefulWidget {
  const UnknownValuesBanner({super.key, required this.child});

  final Widget child;

  static const String textKey = 'unknown-values-banner';

  @override
  State<UnknownValuesBanner> createState() => _UnknownValuesBannerState();
}

class _UnknownValuesBannerState extends State<UnknownValuesBanner> {
  int _shown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!kDebugMode) return;
    _shown = debugUnknownValues.length;
    // Polled rather than pushed: a notifier fired from inside a build would ask
    // this widget to rebuild while it is building. A second's delay costs a
    // developer nothing, and the `debugPrint` already fired at parse time.
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer _) {
      if (!mounted) return;
      if (debugUnknownValues.length != _shown) {
        setState(() => _shown = debugUnknownValues.length);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode || _shown == 0) return widget.child;
    final String first = debugUnknownValues.isEmpty ? '' : debugUnknownValues.first;
    return Column(
      children: <Widget>[
        Material(
          color: AppColors.danger,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  Icon(Icons.bug_report_rounded, size: 16, color: AppColors.onDanger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$_shown unparsed value${_shown == 1 ? '' : 's'} — $first',
                      key: const ValueKey<String>(UnknownValuesBanner.textKey),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.onDanger, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}

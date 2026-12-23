import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';

/// A box-per-digit code field with a single hidden text input (keeps paste and
/// SMS autofill working).
///
/// The number of boxes is [AppConfig.otpLength] — six. Six boxes at the old
/// four-box width do not fit a 360 dp phone, so the width is measured rather than
/// fixed: each box takes an equal share of what is available, up to 58 dp.
class OtpInput extends StatefulWidget {
  const OtpInput({
    super.key,
    this.length = AppConfig.otpLength,
    this.onCompleted,
    this.hasError = false,
  });

  final int length;
  final ValueChanged<String>? onCompleted;
  final bool hasError;

  @override
  State<OtpInput> createState() => OtpInputState();
}

class OtpInputState extends State<OtpInput> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String get code => _controller.text;

  void clear() {
    _controller.clear();
    setState(() {});
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final String value = _controller.text;
    final ThemeData theme = Theme.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: GestureDetector(
        onTap: _focusNode.requestFocus,
        behavior: HitTestBehavior.opaque,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            // Six boxes and five gaps inside the width the screen actually has.
            const double gap = 6;
            final double available = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : widget.length * (58 + gap * 2);
            final double boxWidth =
                ((available - gap * 2 * widget.length) / widget.length).clamp(36.0, 58.0).toDouble();
            return Stack(
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List<Widget>.generate(widget.length, (int index) {
                final bool filled = index < value.length;
                final bool active = index == value.length ||
                    (value.length == widget.length && index == widget.length - 1);
                return Container(
                  width: boxWidth,
                  height: 62,
                  margin: const EdgeInsets.symmetric(horizontal: gap),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: AppRadius.smAll,
                    border: Border.all(
                      color: widget.hasError
                          ? AppColors.danger
                          : active
                              ? AppColors.primary
                              : theme.dividerColor,
                      width: active || widget.hasError ? 1.8 : 1,
                    ),
                  ),
                  child: Text(
                    filled ? value[index] : '',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: widget.hasError ? AppColors.danger : AppColors.primary,
                    ),
                  ),
                );
              }),
            ),
            Positioned.fill(
              child: Opacity(
                opacity: 0.01,
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(widget.length),
                  ],
                  showCursor: false,
                  enableInteractiveSelection: false,
                  decoration: const InputDecoration(
                    counterText: '',
                    border: InputBorder.none,
                    filled: false,
                  ),
                  onChanged: (String text) {
                    setState(() {});
                    if (text.length == widget.length) widget.onCompleted?.call(text);
                  },
                ),
              ),
            ),
          ],
            );
          },
        ),
      ),
    );
  }
}

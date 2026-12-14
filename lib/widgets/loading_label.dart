import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// "Loading..." whose dots tick on one at a time. The text keeps its width
/// while the dots change, so nothing around it shifts.
class LoadingLabel extends StatefulWidget {
  const LoadingLabel({
    super.key,
    this.text = 'Loading',
    this.style,
    this.textScaler,
  });

  final String text;
  final TextStyle? style;
  final TextScaler? textScaler;

  @override
  State<LoadingLabel> createState() => _LoadingLabelState();
}

class _LoadingLabelState extends State<LoadingLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _tick = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _tick.stop();
    } else if (!_tick.isAnimating) {
      _tick.repeat();
    }
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style =
        widget.style ?? Brand.text(18, weight: 800, color: Brand.navy);
    final color = style.color ?? Brand.navy;
    return Semantics(
      label: '${widget.text}…',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _tick,
        builder: (context, _) {
          final dots = _tick.isAnimating ? (_tick.value * 4).floor() % 4 : 3;
          return Text.rich(
            TextSpan(
              text: widget.text,
              children: [
                for (var i = 0; i < 3; i++)
                  TextSpan(
                    text: '.',
                    style: TextStyle(
                      color: i < dots ? color : color.withValues(alpha: 0),
                    ),
                  ),
              ],
            ),
            style: style,
            textScaler: widget.textScaler,
          );
        },
      ),
    );
  }
}

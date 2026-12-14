import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// The time for the screens below it, ticking every [tick] so what they
/// show from the time ("Open · closes 9:00 PM", "Done today") moves on by
/// itself. Tests give it a fixed [now] and no tick.
class ClockScope extends StatefulWidget {
  const ClockScope({
    super.key,
    this.now = DateTime.now,
    this.tick = const Duration(seconds: 30),
    required this.child,
  });

  final DateTime Function() now;

  /// How often the screens below rebuild with the new time; null: never.
  final Duration? tick;

  final Widget child;

  /// The time now, and rebuilds [context] on every tick; the real time
  /// without a scope above.
  static DateTime nowOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ClockModel>()?.now() ??
      DateTime.now();

  @override
  State<ClockScope> createState() => _ClockScopeState();
}

class _ClockScopeState extends State<ClockScope> {
  Timer? _timer;
  var _ticks = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(ClockScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tick != oldWidget.tick) _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = null;
    final tick = widget.tick;
    if (tick == null) return;
    _timer = Timer.periodic(tick, (_) => setState(() => _ticks++));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ClockModel(now: widget.now, ticks: _ticks, child: widget.child);
}

class _ClockModel extends InheritedWidget {
  const _ClockModel({
    required this.now,
    required this.ticks,
    required super.child,
  });

  final DateTime Function() now;
  final int ticks;

  @override
  bool updateShouldNotify(_ClockModel oldWidget) =>
      ticks != oldWidget.ticks || now != oldWidget.now;
}

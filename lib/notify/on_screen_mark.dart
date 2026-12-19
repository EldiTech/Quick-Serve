import 'package:material_ui/material_ui.dart';

import 'push_service.dart';

/// Marks a store's board, or an order's screen, as the one in front of the
/// person, so a notification about it isn't shown on top of it. Set while the
/// app is in the foreground and this is in the tree; cleared when it leaves
/// or the app goes to the background, and set again when the app returns.
///
/// It only ever clears what it set: another screen may have claimed the
/// marker since.
class OnScreenMark extends StatefulWidget {
  const OnScreenMark.store({
    super.key,
    required String this._storeId,
    required this.child,
  }) : _orderId = null;

  const OnScreenMark.order({
    super.key,
    required String this._orderId,
    required this.child,
  }) : _storeId = null;

  final String? _storeId;
  final String? _orderId;
  final Widget child;

  @override
  State<OnScreenMark> createState() => _OnScreenMarkState();
}

class _OnScreenMarkState extends State<OnScreenMark>
    with WidgetsBindingObserver {
  OnScreen? _onScreen;

  /// Whether the marker is set by this widget right now.
  var _set = false;

  /// False while the app is in the background.
  var _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground =
        state == null ||
        (state != AppLifecycleState.paused &&
            state != AppLifecycleState.hidden &&
            state != AppLifecycleState.detached);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onScreen = PushScope.of(context).onScreen;
    if (onScreen == _onScreen) return;
    _release();
    _onScreen = onScreen;
    _claim();
  }

  @override
  void didUpdateWidget(OnScreenMark old) {
    super.didUpdateWidget(old);
    if (old._storeId != widget._storeId || old._orderId != widget._orderId) {
      _releaseFor(old._storeId, old._orderId);
      _claim();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _foreground = false;
        _release();
      case AppLifecycleState.resumed:
        _foreground = true;
        _claim();
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _claim() {
    final onScreen = _onScreen;
    if (onScreen == null || !_foreground) return;
    if (widget._storeId != null) onScreen.storeId = widget._storeId;
    if (widget._orderId != null) onScreen.orderId = widget._orderId;
    _set = true;
  }

  void _release() => _releaseFor(widget._storeId, widget._orderId);

  void _releaseFor(String? storeId, String? orderId) {
    final onScreen = _onScreen;
    if (onScreen == null || !_set) return;
    _set = false;
    if (storeId != null && onScreen.storeId == storeId) {
      onScreen.storeId = null;
    }
    if (orderId != null && onScreen.orderId == orderId) {
      onScreen.orderId = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

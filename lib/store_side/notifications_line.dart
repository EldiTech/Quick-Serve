import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../notify/push_service.dart';
import '../theme/brand.dart';

/// What the store screen says, in its Orders tab, when order notifications
/// are switched off on this phone, with a way to switch them on.
///
/// It also asks for permission, once, in the first frame after the screen
/// opens (the question itself is only ever put once; later it just reports
/// the answer), and looks again when the app comes back, so the line goes
/// away after the owner enables notifications in Settings. Nothing waits on
/// any of it.
class NotificationsLine extends StatefulWidget {
  const NotificationsLine({super.key});

  @override
  State<NotificationsLine> createState() => _NotificationsLineState();
}

class _NotificationsLineState extends State<NotificationsLine>
    with WidgetsBindingObserver {
  PushService? _push;
  PushPermission? _permission;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_look(ask: true));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _push = PushScope.of(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look(ask: false));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Asks, or only reads, the permission; never lets a failure through.
  Future<void> _look({required bool ask}) async {
    final push = _push!;
    try {
      final permission = ask ? await push.ask() : await push.permission();
      if (mounted && push == _push) setState(() => _permission = permission);
    } catch (e) {
      debugPrint('Notification permission unavailable: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final push = _push!;
    if (!push.available || _permission != PushPermission.denied) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Brand.paperDeep,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Notifications are off, so new orders only ring while this '
                  'screen is open.',
                  style: Brand.text(14, weight: 700, color: Brand.slate),
                ),
              ),
              TextButton(
                onPressed: () => unawaited(push.openSettings()),
                style: TextButton.styleFrom(minimumSize: const Size(72, 48)),
                child: const Text('Turn on'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

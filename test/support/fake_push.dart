import 'package:quickserve/account/account.dart';
import 'package:quickserve/notify/push_service.dart';

/// A [PushService] that records what it is asked and does nothing else.
class FakePushService implements PushService {
  FakePushService({
    this.permissionNow = PushPermission.granted,
    this.answerToAsk,
  });

  /// What [permission] gives (and [ask] when [answerToAsk] is null).
  PushPermission permissionNow;

  /// What [ask] gives, once; also becomes [permissionNow]. Null means
  /// [ask] just returns [permissionNow].
  PushPermission? answerToAsk;

  /// Whether notifications can work here (false stands for no Firebase).
  var availableNow = true;

  /// Whether [unregister] throws (after counting).
  bool unregisterFails = false;

  /// Called at the start of [unregister].
  void Function()? onUnregister;

  /// How many times [ask] was called.
  var asks = 0;

  /// How many times [unregister] was called.
  var unregisters = 0;

  /// How many times [resume] was called.
  var resumes = 0;

  /// How many times [openSettings] was called.
  var settingsOpened = 0;

  /// How many times [start] was called.
  var starts = 0;

  AccountRepository? startedWith;
  void Function(PushTap tap)? _onTap;

  @override
  final OnScreen onScreen = OnScreen();

  @override
  bool get available => availableNow;

  @override
  Future<void> start({
    required AccountRepository accounts,
    required void Function(PushTap tap) onTap,
  }) async {
    starts++;
    startedWith = accounts;
    _onTap = onTap;
  }

  /// Acts as if the person tapped a notification.
  void tap(PushTap tap) => _onTap!(tap);

  @override
  Future<PushPermission> permission() async => permissionNow;

  @override
  Future<PushPermission> ask() async {
    asks++;
    final answer = answerToAsk;
    if (answer != null) {
      permissionNow = answer;
      answerToAsk = null;
    }
    return permissionNow;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<void> resume() async => resumes++;

  @override
  Future<void> unregister() async {
    unregisters++;
    onUnregister?.call();
    if (unregisterFails) throw StateError('unregister failed');
  }
}

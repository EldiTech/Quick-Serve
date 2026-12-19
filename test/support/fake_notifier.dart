import 'package:quickserve/notify/notifier.dart';

/// A [Notifier] that only remembers which orders it was told about.
class FakeNotifier implements Notifier {
  /// Every order id passed to [orderChanged], in order.
  final calls = <String>[];

  @override
  void orderChanged(String orderId) => calls.add(orderId);
}

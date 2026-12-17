import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../common/clock.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../shell/app_shell.dart';
import '../theme/brand.dart';
import '../widgets/bag_receipt_art.dart';
import '../widgets/page_parts.dart';
import '../widgets/placeholders.dart';
import 'order_row.dart';
import 'order_track_screen.dart';

/// The Orders tab: your current and past orders. A guest has none, so they
/// are asked to log in.
class OrdersTab extends StatelessWidget {
  const OrdersTab({super.key});

  @override
  Widget build(BuildContext context) {
    final user = AccountScope.userOf(context);
    if (user == null) return const _LogInPage();
    return _MyOrders(key: ValueKey(user.uid), uid: user.uid);
  }
}

/// The tab's page: the header, then [children]. A list of orders also gets
/// the faint fork behind it ([watermark]); waits and problems don't.
class _Page extends StatelessWidget {
  const _Page({required this.children, this.watermark = false});

  final List<Widget> children;
  final bool watermark;

  @override
  Widget build(BuildContext context) => PageFrame(
    watermark: watermark,
    child: ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const PageHeader(
          title: 'Orders',
          subtitle: 'Your current and past orders.',
        ),
        ...children,
      ],
    ),
  );
}

/// The tab with nothing to list: the header, then [child] in the middle of
/// the room left under it, scrolling along when there isn't enough room.
class _EmptyPage extends StatelessWidget {
  const _EmptyPage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => PageFrame(
    child: CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(
          child: PageHeader(
            title: 'Orders',
            subtitle: 'Your current and past orders.',
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              child: child,
            ),
          ),
        ),
      ],
    ),
  );
}

class _MyOrders extends StatefulWidget {
  const _MyOrders({super.key, required this.uid});

  final String uid;

  @override
  State<_MyOrders> createState() => _MyOrdersState();
}

/// The two sides of the list: orders still on their way, and the rest.
enum _Side { current, past }

class _MyOrdersState extends State<_MyOrders> {
  /// The side picked; null until the person picks one.
  _Side? _side;
  OrderRepository? _repository;
  late Stream<List<OrderRecord>> _orders;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = OrderScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _orders = repository.watchMine(widget.uid);
    }
  }

  void _retry() => setState(() => _orders = _repository!.watchMine(widget.uid));

  void _open(OrderRecord order) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => OrderTrackScreen(orderId: order.id),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<OrderRecord>>(
      stream: _orders,
      builder: (context, snap) {
        if (snap.hasError) {
          debugPrint('Orders failed to load: ${snap.error}');
          return _Page(children: [_Problem(onRetry: _retry)]);
        }
        final orders = snap.data;
        if (orders == null) {
          return const _Page(
            children: [
              _Line('Loading your orders…'),
              SizedBox(height: 12),
              OrderRowsSkeleton(),
            ],
          );
        }
        if (orders.isEmpty) return const _NoOrders();
        final now = ClockScope.nowOf(context);
        final current = [
          for (final o in orders)
            if (o.isCurrent) o,
        ]..sort(_soonestPickupFirst);
        final past = [
          for (final o in orders)
            if (!o.isCurrent) o,
        ]..sort(_newestFirst);
        // Until a side is picked: Current when something is on its way.
        final side = _side ?? (current.isNotEmpty ? _Side.current : _Side.past);
        final shown = side == _Side.current ? current : past;
        return _Page(
          watermark: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: FilterSwitch<_Side>(
                selected: side,
                choices: [
                  (_Side.current, _label('Current', current.length)),
                  (_Side.past, _label('Past', past.length)),
                ],
                onChanged: (picked) => setState(() => _side = picked),
              ),
            ),
            if (shown.isNotEmpty)
              _Rows(orders: shown, now: now, onTap: _open)
            else if (side == _Side.current)
              _MessageCard(
                icon: Icons.receipt_long_rounded,
                title: 'Nothing on the way right now.',
                body: 'Orders you place show here until you pick them up.',
                action: 'Browse stores',
                onAction: () => AppShell.showTab(AppTab.stores),
              )
            else
              const _MessageCard(
                icon: Icons.history_rounded,
                title: 'No past orders yet.',
                body: 'Picked-up and cancelled orders show here.',
              ),
          ],
        );
      },
    );
  }
}

/// "Current · 2"; just "Current" when there are none.
String _label(String name, int count) => count == 0 ? name : '$name · $count';

int _soonestPickupFirst(OrderRecord a, OrderRecord b) {
  final byPickup = a.pickupAt.compareTo(b.pickupAt);
  return byPickup != 0 ? byPickup : a.id.compareTo(b.id);
}

/// Newest first; an order the server hasn't stamped yet goes last.
int _newestFirst(OrderRecord a, OrderRecord b) {
  final x = a.createdAt;
  final y = b.createdAt;
  if (x == null || y == null) {
    if (x != null) return -1;
    if (y != null) return 1;
    return a.id.compareTo(b.id);
  }
  final byTime = y.compareTo(x);
  return byTime != 0 ? byTime : a.id.compareTo(b.id);
}

/// Orders as rows in one card.
class _Rows extends StatelessWidget {
  const _Rows({required this.orders, required this.now, required this.onTap});

  final List<OrderRecord> orders;
  final DateTime now;
  final void Function(OrderRecord order) onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: SoftCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < orders.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            OrderRow(order: orders[i], now: now, onTap: () => onTap(orders[i])),
          ],
        ],
      ),
    ),
  );
}

/// A card with an icon, a message and, when given, one button.
class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.title,
    this.body,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: _MessageBody(
          leading: IconDisc(icon, size: 46),
          title: title,
          body: body,
          action: action,
          onAction: onAction,
        ),
      ),
    );
  }
}

/// A message and, when given, its one button underneath. Beside a [leading] icon the
/// words line up on the left, as on a card; without one they are centred,
/// as under a drawing.
class _MessageBody extends StatelessWidget {
  const _MessageBody({
    this.leading,
    required this.title,
    this.body,
    this.action,
    this.onAction,
  });

  final Widget? leading;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final leading = this.leading;
    final align = leading == null ? TextAlign.center : TextAlign.start;
    final words = Column(
      crossAxisAlignment: leading == null
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          title,
          textAlign: align,
          style: Brand.text(16, weight: 800, color: Brand.navy, height: 1.25),
        ),
        if (body case final body?) ...[
          const SizedBox(height: 4),
          Text(
            body,
            textAlign: align,
            style: Brand.text(
              14,
              weight: 500,
              color: Brand.slate,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (leading == null)
          words
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leading,
              const SizedBox(width: 14),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: words,
                ),
              ),
            ],
          ),
        if (action case final action?) ...[
          const SizedBox(height: 14),
          FilledButton(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              textStyle: Brand.text(16, weight: 800),
            ),
            child: Text(action),
          ),
        ],
      ],
    );
  }
}

/// The bag-and-receipt drawing over a message and its button.
class _DrawnMessage extends StatelessWidget {
  const _DrawnMessage({required this.message});

  final _MessageBody message;

  @override
  Widget build(BuildContext context) => _EmptyPage(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [const BagReceiptArt(), const SizedBox(height: 16), message],
    ),
  );
}

/// For a guest: orders belong to an account, so log in first.
class _LogInPage extends StatelessWidget {
  const _LogInPage();

  @override
  Widget build(BuildContext context) => _DrawnMessage(
    message: _MessageBody(
      title: 'Log in to see your orders',
      body: 'Orders are saved to your account, so you can follow them here.',
      action: 'Log in',
      onAction: () => AppShell.showTab(AppTab.account),
    ),
  );
}

class _NoOrders extends StatelessWidget {
  const _NoOrders();

  @override
  Widget build(BuildContext context) => _DrawnMessage(
    message: _MessageBody(
      title: 'No orders yet. Your orders will show here.',
      action: 'Browse stores',
      onAction: () => AppShell.showTab(AppTab.stores),
    ),
  );
}

class _Problem extends StatelessWidget {
  const _Problem({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _MessageCard(
    icon: Icons.cloud_off_rounded,
    title: "Couldn't load your orders. Check your connection.",
    action: 'Try again',
    onAction: onRetry,
  );
}

/// One line of plain text, such as while the orders load.
class _Line extends StatelessWidget {
  const _Line(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
    child: Text(text, style: Brand.text(16, weight: 700, color: Brand.slate)),
  );
}

import 'package:material_ui/material_ui.dart';

import '../notify/on_screen_mark.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import 'menu_switches.dart';
import 'notifications_line.dart';
import 'orders_board.dart';
import 'store_settings.dart';

/// A store's own screen, for its owner: Orders, Menu and Settings under the
/// store's name. Back returns to the customer app.
class StoreSideScreen extends StatefulWidget {
  const StoreSideScreen({super.key, required this.storeId});

  final String storeId;

  @override
  State<StoreSideScreen> createState() => _StoreSideScreenState();
}

class _StoreSideScreenState extends State<StoreSideScreen> {
  var _tab = 0;

  /// Orders needing a look (a receipt waiting, or messages unread), for the
  /// badge on Orders.
  var _needsAction = 0;
  StoreRepository? _repository;
  late Stream<List<Store>> _stores;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _stores = repository.watchStores();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Store>>(
      stream: _stores,
      initialData: storesInHand(_repository!),
      builder: (context, snap) {
        final store = snap.data
            ?.where((s) => s.id == widget.storeId)
            .firstOrNull;
        return OnScreenMark.store(
          storeId: widget.storeId,
          child: Scaffold(
            appBar: AppBar(title: Text(store?.name ?? 'Your store')),
            // Every tab stays built, so the board keeps listening (and
            // ringing) while Menu or Settings is open.
            body: IndexedStack(
              index: _tab,
              children: [
                Column(
                  children: [
                    const NotificationsLine(),
                    Expanded(
                      child: OrdersBoard(
                        storeId: widget.storeId,
                        onNeedsAction: (n) => setState(() => _needsAction = n),
                      ),
                    ),
                  ],
                ),
                MenuSwitches(storeId: widget.storeId),
                StoreSettings(storeId: widget.storeId),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                NavigationDestination(
                  icon: _counted(const Icon(Icons.receipt_long_outlined)),
                  selectedIcon: _counted(
                    const Icon(Icons.receipt_long_rounded),
                  ),
                  label: 'Orders',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.restaurant_menu_outlined),
                  selectedIcon: Icon(Icons.restaurant_menu_rounded),
                  label: 'Menu',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded),
                  label: 'Settings',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// [icon] with the number of orders needing a look, when there are any.
  Widget _counted(Widget icon) => Badge(
    isLabelVisible: _needsAction > 0,
    label: Text('$_needsAction'),
    child: icon,
  );
}

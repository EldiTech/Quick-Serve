import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../account/profile_screen.dart';
import '../auth/login_screen.dart';
import '../home/home_screen.dart';
import '../notify/open_from_push.dart';
import '../notify/push_service.dart';
import '../orders/orders_tab.dart';
import '../stores/stores_screen.dart';
import '../theme/brand.dart';
import '../theme/transitions.dart';
import '../widgets/paper_backdrop.dart';

/// The bottom-nav tabs, in bar order.
enum AppTab { home, stores, orders, account }

/// The app's main frame: one paper background, the current tab, and the
/// bottom navigation bar. Tabs stay alive when you switch away, so scroll
/// positions and typed text are kept, and switching cross-fades with the
/// same rise as page changes ([BrandMotion]).
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialTab = AppTab.home});

  final AppTab initialTab;

  /// The shell on screen, for pages opened above it (they are not inside
  /// it, so they can't look it up from their context).
  static _AppShellState? _shown;

  /// Switches the shell on screen to [tab]; does nothing without one.
  static void showTab(AppTab tab) => _shown?._go(tab);

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late var _tab = widget.initialTab;

  void _go(AppTab tab) {
    if (mounted && tab != _tab) setState(() => _tab = tab);
  }

  @override
  void initState() {
    super.initState();
    AppShell._shown = this;
    // Once the shell is up, so a tap on a notification (including the one
    // that launched the app) finds a navigator to open the order in.
    WidgetsBinding.instance.addPostFrameCallback((_) => _startPush());
  }

  Future<void> _startPush() async {
    if (!mounted) return;
    final navigator = Navigator.maybeOf(context);
    try {
      await PushScope.of(context).start(
        accounts: AccountScope.repositoryOf(context),
        onTap: (tap) => openFromPush(tap, fallback: navigator),
      );
    } catch (e) {
      debugPrint('Notifications unavailable: $e');
    }
  }

  @override
  void dispose() {
    if (AppShell._shown == this) AppShell._shown = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Back from any other tab returns to Home before leaving the shell.
    return PopScope(
      canPop: _tab == AppTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(AppTab.home);
      },
      child: Scaffold(
        // The background runs under the rounded bar, so its corners show the
        // page behind them instead of a flat strip.
        extendBody: true,
        body: Stack(
          children: [
            // Plain paper behind every tab; each tab's header carries the
            // brand tint, so cards and buttons always sit on a calm ground.
            const Positioned.fill(child: PaperBackdrop()),
            Positioned.fill(
              // Tabs keep clear of the bar, as if the body stopped above it.
              child: Builder(
                builder: (context) => Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom,
                  ),
                  child: MediaQuery.removePadding(
                    context: context,
                    removeBottom: true,
                    child: _TabSwitcher(
                      index: _tab.index,
                      children: [
                        HomeScreen(
                          onSeeAllStores: () => _go(AppTab.stores),
                          onOpenAccount: () => _go(AppTab.account),
                        ),
                        const StoresScreen(),
                        const OrdersTab(),
                        const _AccountTab(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: Brand.paperLight,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: Brand.navyDark.withValues(alpha: 0.10),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: NavigationBar(
              selectedIndex: _tab.index,
              onDestinationSelected: (i) => _go(AppTab.values[i]),
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: 'Home',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.storefront_outlined),
                  selectedIcon: Icon(Icons.storefront_rounded),
                  label: 'Stores',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.receipt_long_outlined),
                  selectedIcon: Icon(Icons.receipt_long_rounded),
                  label: 'Orders',
                ),
                _accountDestination(AccountScope.userOf(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows the child at [index], keeping every child alive like an
/// [IndexedStack]. Changing [index] fades the old tab out, then the new one
/// fades in and rises into place, the same motion as a page change.
///
/// A tab is first built when it is first shown, so opening the shell costs
/// only the tab it opens on; from then on it stays alive.
class _TabSwitcher extends StatefulWidget {
  const _TabSwitcher({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_TabSwitcher> createState() => _TabSwitcherState();
}

class _TabSwitcherState extends State<_TabSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _switch = AnimationController(
    vsync: this,
    duration: BrandMotion.tab,
    value: 1,
  );
  late int _current = widget.index;

  /// The tab fading out, while a switch is running.
  int? _previous;

  /// Tabs shown at least once; the others aren't built yet.
  late final Set<int> _shown = {widget.index};

  @override
  void didUpdateWidget(_TabSwitcher old) {
    super.didUpdateWidget(old);
    if (widget.index == _current) return;
    _previous = _current;
    _current = widget.index;
    _shown.add(_current);
    if (MediaQuery.disableAnimationsOf(context)) {
      _switch.value = 1;
      _previous = null;
      return;
    }
    _switch.forward(from: 0).whenCompleteOrCancel(() {
      if (mounted) setState(() => _previous = null);
    });
  }

  @override
  void dispose() {
    _switch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _switch,
      builder: (context, _) {
        final t = _switch.value;
        final arrive = Curves.easeOutCubic.transform(
          BrandMotion.window(t, 0.3, 1),
        );
        final appear = BrandMotion.fadeIn(t);
        final vanish = BrandMotion.fadeOut(t);
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              // The same wrapper chain for every tab, so switching never
              // rebuilds a tab from scratch.
              Offstage(
                offstage: i != _current && i != _previous,
                child: TickerMode(
                  enabled: i == _current || i == _previous,
                  child: IgnorePointer(
                    ignoring: i != _current,
                    child: Opacity(
                      opacity: i == _current
                          ? appear
                          : (i == _previous ? vanish : 0),
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          i == _current
                              ? BrandMotion.rise * 0.67 * (1 - arrive)
                              : 0,
                        ),
                        child: _shown.contains(i)
                            ? widget.children[i]
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The last bar item: "Log In" for guests; for a signed-in person, their
/// initials and "Profile".
NavigationDestination _accountDestination(AppUser? user) {
  if (user == null) {
    return const NavigationDestination(
      icon: Icon(Icons.login_rounded),
      selectedIcon: Icon(Icons.login_rounded),
      label: 'Log In',
    );
  }
  return NavigationDestination(
    icon: _Initials(user.initials, selected: false),
    selectedIcon: _Initials(user.initials, selected: true),
    label: 'Profile',
    tooltip: 'Profile: ${user.name}',
  );
}

class _Initials extends StatelessWidget {
  const _Initials(this.initials, {required this.selected});

  final String initials;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? Brand.navy : Brand.paperLight,
        border: Border.all(color: Brand.navy, width: 2),
      ),
      child: Text(
        initials,
        style: Brand.text(
          11,
          weight: 900,
          color: selected ? Brand.paperLight : Brand.navy,
        ),
      ),
    );
  }
}

/// The account tab's content: the log-in form for guests, the profile once
/// signed in. Logging in or out fades through, rising like a tab change;
/// it switches instantly when it happens out of sight (under another page,
/// such as Create account) or when the device asks for less motion.
class _AccountTab extends StatelessWidget {
  const _AccountTab();

  @override
  Widget build(BuildContext context) {
    final user = AccountScope.userOf(context);
    final onScreen = ModalRoute.of(context)?.isCurrent ?? true;
    return AnimatedSwitcher(
      duration: onScreen
          ? brandDuration(context, BrandMotion.tab)
          : Duration.zero,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final t = animation.value;
          if (animation.status == AnimationStatus.reverse) {
            return Opacity(opacity: BrandMotion.fadeOut(1 - t), child: child);
          }
          final arrive = Curves.easeOutCubic.transform(
            BrandMotion.window(t, 0.3, 1),
          );
          return Opacity(
            opacity: BrandMotion.fadeIn(t),
            child: Transform.translate(
              offset: Offset(0, BrandMotion.rise * 0.67 * (1 - arrive)),
              child: child,
            ),
          );
        },
      ),
      child: user == null
          ? const LoginScreen(key: ValueKey('login'))
          : ProfileScreen(key: ValueKey(user.uid), user: user),
    );
  }
}

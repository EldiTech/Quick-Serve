import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../order/order_bar.dart';
import '../orders/active_order_cards.dart';
import '../store_side/owner_store_cards.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../widgets/page_parts.dart';
import '../widgets/placeholders.dart';
import '../widgets/store_card.dart';
import '../widgets/street_scene_art.dart';

/// Home tab: the logo and who you are, a greeting (by first name once signed
/// in), the stores you run, your orders on their way, the order being built, a row of popular
/// stores and, for guests, a nudge to log in, then a street of shops at the
/// bottom. Drawn on the shell's background, so it has no Scaffold.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onSeeAllStores, this.onOpenAccount});

  /// Switches to the Stores tab.
  final VoidCallback? onSeeAllStores;

  /// Switches to the account tab (Log In, or Profile once signed in).
  final VoidCallback? onOpenAccount;

  /// How many stores the "Popular stores" row shows.
  static const popular = 5;

  @override
  Widget build(BuildContext context) {
    final user = AccountScope.userOf(context);
    return PageFrame(
      child: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverList.list(
                children: [
                  PageHeader(
                    // The splash's logo glides into this one.
                    heroLogo: true,
                    title: user == null
                        ? 'Hello, guest!'
                        : 'Hello, ${user.firstName}!',
                    subtitle: 'What are you ordering today?',
                    trailing: _WhoPill(user: user, onPressed: onOpenAccount),
                  ),
                  const OwnerStoreCards(),
                  const ActiveOrderCards(),
                  const CurrentOrderCard(),
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 8),
                    child: Row(
                      children: [
                        // One line always: shrinks a little rather than
                        // wrapping when the phone's text size is turned up.
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Popular stores',
                              maxLines: 1,
                              style: Brand.text(
                                26,
                                weight: 900,
                                color: Brand.navy,
                              ),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: onSeeAllStores,
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 20,
                          ),
                          label: const Text('See all'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  StoresBuilder(
                    placeholder: const StoreRowSkeleton(),
                    builder: (context, stores) {
                      return SizedBox(
                        height: StoreCard.rowHeight(context),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          itemCount: stores.length < popular
                              ? stores.length
                              : popular,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (_, i) => SizedBox(
                            width: 164,
                            child: StoreCard(store: stores[i]),
                          ),
                        ),
                      );
                    },
                  ),
                  if (user == null)
                    _Nudge(
                      icon: Icons.lock_rounded,
                      title: 'Log in for faster checkout',
                      body: 'Order ahead and follow your orders live.',
                      action: 'Log in',
                      onAction: onOpenAccount,
                    )
                  else if (!user.emailVerified)
                    _Nudge(
                      icon: Icons.mark_email_unread_rounded,
                      title: 'Confirm your email',
                      body: 'Open the link we sent to ${user.email}.',
                      action: 'Resend',
                      onAction: () => _resendConfirmation(context, user),
                    ),
                ],
              ),
              // The street fills whatever room is left under the content,
              // and simply comes after it when the content is taller.
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 24, 20, 12),
                    child: HomeStreetScene(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Guest" (or your first name) in an outlined pill; opens the account tab.
class _WhoPill extends StatelessWidget {
  const _WhoPill({required this.user, required this.onPressed});

  final AppUser? user;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final user = this.user;
    return Tooltip(
      message: user == null ? 'Log in' : 'Your profile',
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: user == null
            ? const Icon(Icons.person_outline_rounded, size: 22)
            : CircleAvatar(
                radius: 12,
                backgroundColor: Brand.navy,
                child: Text(
                  user.initials,
                  style: Brand.text(9.5, weight: 900, color: Brand.paperLight),
                ),
              ),
        label: Text(user == null ? 'Guest' : user.firstName),
        style: OutlinedButton.styleFrom(
          backgroundColor: Brand.paperLight.withValues(alpha: 0.6),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          minimumSize: const Size(0, 48),
          textStyle: Brand.text(19, weight: 900),
        ),
      ),
    );
  }
}

Future<void> _resendConfirmation(BuildContext context, AppUser user) async {
  final messenger = ScaffoldMessenger.of(context);
  final repo = AccountScope.repositoryOf(context);
  try {
    await repo.sendEmailVerification();
    messenger.showSnackBar(
      SnackBar(content: Text('Link sent to ${user.email}.')),
    );
  } on AccountException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

/// The one next step shown under the stores: log in for guests, confirm
/// the email for new members, nothing once that's done.
class _Nudge extends StatelessWidget {
  const _Nudge({
    required this.icon,
    required this.title,
    required this.body,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
      // Message on top, full-width button underneath: the words get the
      // whole card instead of being squeezed beside the button.
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconDisc(icon, size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Brand.text(
                            16,
                            weight: 800,
                            color: Brand.navy,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          body,
                          style: Brand.text(
                            14,
                            weight: 500,
                            color: Brand.slate,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                textStyle: Brand.text(16, weight: 800),
              ),
              child: Text(action),
            ),
          ],
        ),
      ),
    );
  }
}

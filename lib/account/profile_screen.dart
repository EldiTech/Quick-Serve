import 'package:material_ui/material_ui.dart';

import '../about/about_page.dart';
import '../auth/validators.dart';
import '../store_side/link_store_sheet.dart';
import '../store_side/owner_repository.dart';
import '../store_side/store_side_screen.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../widgets/page_parts.dart';
import 'account.dart';
import 'account_sheets.dart';
import 'change_password_screen.dart';
import 'member_ticket.dart';

/// Profile tab, for a signed-in person: their member ticket, their
/// details (each editable in a sheet), security, log out and delete.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.user});

  /// Passed in rather than read from [AccountScope], so the outgoing
  /// profile keeps its content while it fades out after logging out.
  final AppUser user;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  AccountRepository get _repo => AccountScope.repositoryOf(context);

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _edit({
    required String title,
    required String label,
    required String initial,
    required IconData icon,
    required FormFieldValidator<String> validator,
    required Future<void> Function(String value) save,
    TextInputType keyboardType = TextInputType.text,
    TextCapitalization capitalization = TextCapitalization.none,
    Iterable<String>? autofillHints,
    String? hint,
  }) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EditDetailSheet(
        title: title,
        label: label,
        initial: initial,
        icon: icon,
        hint: hint,
        keyboardType: keyboardType,
        capitalization: capitalization,
        autofillHints: autofillHints,
        validator: validator,
        save: save,
      ),
    );
    if (saved == true && mounted) _say('Saved');
  }

  void _editName() => _edit(
    title: 'Your name',
    label: 'Full name',
    initial: widget.user.name,
    icon: Icons.person_outline_rounded,
    capitalization: TextCapitalization.words,
    autofillHints: const [AutofillHints.name],
    validator: validateName,
    save: (v) => _repo.updateDetails(name: v),
  );

  void _editPhone() => _edit(
    title: 'Your phone number',
    label: 'Phone number',
    initial: widget.user.phone,
    icon: Icons.phone_outlined,
    hint: '0917 123 4567',
    keyboardType: TextInputType.phone,
    autofillHints: const [AutofillHints.telephoneNumber],
    validator: validatePhone,
    save: (v) => _repo.updateDetails(phone: v),
  );

  Future<void> _sendVerification() async {
    try {
      await _repo.sendEmailVerification();
      _say('Link sent to ${widget.user.email}. Open it, then come back here.');
    } on AccountException catch (e) {
      _say(e.message);
    }
  }

  Future<void> _checkConfirmed() async {
    await _repo.refresh();
    if (!mounted) return;
    final confirmed = _repo.currentUser?.emailVerified ?? false;
    if (!confirmed) {
      _say(
        "Not confirmed yet. Open the link we emailed you, then check again.",
      );
    }
  }

  Future<void> _changePassword() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
    );
    if (changed == true && mounted) _say('Password updated');
  }

  Future<void> _logOut() async {
    final messenger = ScaffoldMessenger.of(context);
    await _repo.logOut();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text("You're logged out.")));
  }

  Future<void> _delete() async {
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await showDialog<bool>(
      context: context,
      builder: (_) => const DeleteAccountDialog(),
    );
    if (deleted == true) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Your account has been deleted.')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final error = Theme.of(context).colorScheme.error;
    return PageFrame(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  const PageHeader(
                    title: 'Profile',
                    subtitle: 'Your details and account.',
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Hero(
                      tag: MemberTicket.heroTag,
                      flightShuttleBuilder: MemberTicket.flightShuttle,
                      child: MemberTicket.of(user),
                    ),
                  ),
                  const SizedBox(height: 28),
                  const SectionHeading('Your details'),
                  _CardRows(
                    child: Column(
                      children: [
                        _DetailRow(
                          icon: Icons.person_outline_rounded,
                          label: 'Name',
                          value: user.name,
                          onTap: _editName,
                        ),
                        const _RowDivider(),
                        _DetailRow(
                          icon: Icons.phone_outlined,
                          label: 'Phone',
                          value: user.phone.isEmpty ? null : user.phone,
                          emptyText: 'Add a phone number',
                          onTap: _editPhone,
                        ),
                        const _RowDivider(),
                        _EmailRow(
                          user: user,
                          onVerify: _sendVerification,
                          onCheck: _checkConfirmed,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const SectionHeading('Security'),
                  _CardRows(
                    child: _ActionRow(
                      icon: Icons.lock_outline_rounded,
                      label: 'Change password',
                      onTap: _changePassword,
                    ),
                  ),
                  const SizedBox(height: 24),
                  const SectionHeading('Your store'),
                  _CardRows(child: _YourStores(uid: user.uid)),
                  const SizedBox(height: 24),
                  const SectionHeading('More'),
                  _CardRows(
                    child: _ActionRow(
                      icon: Icons.info_outline_rounded,
                      label: 'About QuickServe',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const AboutPage(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: OutlinedButton(
                      onPressed: _logOut,
                      // Solid white, so it reads over the waves as you scroll.
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Brand.paperLight,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.logout_rounded, size: 20),
                          SizedBox(width: 10),
                          Text('Log out'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: _delete,
                      style: TextButton.styleFrom(foregroundColor: error),
                      child: const Text('Delete account'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The stores this person runs, each opening its store screen; with none,
/// "I run a store", to link one with a code from QuickServe.
class _YourStores extends StatefulWidget {
  const _YourStores({required this.uid});

  final String uid;

  @override
  State<_YourStores> createState() => _YourStoresState();
}

class _YourStoresState extends State<_YourStores> {
  OwnerRepository? _owners;
  late Stream<List<String>> _mine;
  StoreRepository? _storeRepository;
  late Stream<List<Store>> _stores;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final owners = OwnerScope.of(context);
    if (owners != _owners) {
      _owners = owners;
      _mine = owners.watchMyStores(widget.uid);
    }
    final stores = StoreScope.of(context);
    if (stores != _storeRepository) {
      _storeRepository = stores;
      _stores = stores.watchStores();
    }
  }

  @override
  void didUpdateWidget(_YourStores old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid) _mine = _owners!.watchMyStores(widget.uid);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Store>>(
      stream: _stores,
      initialData: storesInHand(_storeRepository!),
      builder: (context, stores) => StreamBuilder<List<String>>(
        stream: _mine,
        builder: (context, owned) {
          final ids = owned.data ?? const <String>[];
          if (ids.isEmpty) {
            return _ActionRow(
              icon: Icons.storefront_outlined,
              label: 'I run a store',
              onTap: () => showLinkStoreSheet(context),
            );
          }
          return Column(
            children: [
              for (var i = 0; i < ids.length; i++) ...[
                if (i > 0) const _RowDivider(),
                _StoreRow(
                  name:
                      stores.data
                          ?.where((s) => s.id == ids[i])
                          .firstOrNull
                          ?.name ??
                      ids[i],
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => StoreSideScreen(storeId: ids[i]),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// A store this person runs: its name over "Open store screen".
class _StoreRow extends StatelessWidget {
  const _StoreRow({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              const IconDisc(Icons.storefront_outlined, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: Brand.text(16.5, weight: 700, color: Brand.ink),
                    ),
                    Text(
                      'Open store screen',
                      style: Brand.text(14, weight: 800, color: Brand.royal),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Brand.slate),
            ],
          ),
        ),
      ),
    );
  }
}

/// A [SoftCard] with no inner padding, holding tappable rows, set in from
/// the page's side margins like the cards on Home and About.
class _CardRows extends StatelessWidget {
  const _CardRows({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: SoftCard(padding: EdgeInsets.zero, child: child),
  );
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, indent: 16, endIndent: 16);
}

/// A label over its value; the whole row opens its editor.
class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.emptyText = '',
  });

  final IconData icon;
  final String label;

  /// Null shows [emptyText] as an invitation to add it.
  final String? value;
  final String emptyText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              IconDisc(icon, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: Brand.text(13.5, weight: 700, color: Brand.slate),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value ?? emptyText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Brand.text(
                        16.5,
                        weight: value == null ? 800 : 700,
                        color: value == null ? Brand.royal : Brand.ink,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Brand.slate),
            ],
          ),
        ),
      ),
    );
  }
}

/// The email, which can't be changed here, and whether it is confirmed.
class _EmailRow extends StatelessWidget {
  const _EmailRow({
    required this.user,
    required this.onVerify,
    required this.onCheck,
  });

  final AppUser user;
  final VoidCallback onVerify;

  /// Asks again whether the email has been confirmed.
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final verified = user.emailVerified;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 68),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Nudged down to line up with the first line of text.
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: IconDisc(Icons.mail_outline_rounded, size: 44),
            ),
            const SizedBox(width: 14),
            Expanded(child: _emailBody(verified)),
          ],
        ),
      ),
    );
  }

  Widget _emailBody(bool verified) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Email', style: Brand.text(13.5, weight: 700, color: Brand.slate)),
        const SizedBox(height: 2),
        // The address and a small badge for its status, on one line.
        Row(
          children: [
            Flexible(
              child: Text(
                user.email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Brand.text(16.5, weight: 700, color: Brand.ink),
              ),
            ),
            const SizedBox(width: 8),
            _EmailBadge(verified: verified),
          ],
        ),
        if (!verified) ...[
          const SizedBox(height: 2),
          Text(
            'Not confirmed yet',
            style: Brand.text(13.5, weight: 700, color: _unconfirmedInk),
          ),
          Row(
            children: [
              TextButton(
                onPressed: onVerify,
                style: _linkStyle,
                child: const Text('Verify'),
              ),
              const SizedBox(width: 18),
              TextButton(
                onPressed: onCheck,
                style: _linkStyle,
                child: const Text('Check again'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  static final _linkStyle = TextButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size(0, 36),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    alignment: Alignment.centerLeft,
  );
}

/// A badge-only mark beside the email: a blue tick when it is confirmed, a
/// warm clock when it isn't. No word, so the whole address fits on the line;
/// the meaning is in its tooltip and for screen readers.
class _EmailBadge extends StatelessWidget {
  const _EmailBadge({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) {
    final label = verified ? 'Verified' : 'Not confirmed yet';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        excludeSemantics: true,
        child: Icon(
          verified ? Icons.verified_rounded : Icons.schedule_rounded,
          size: 22,
          color: verified ? Brand.royal : _unconfirmedInk,
        ),
      ),
    );
  }
}

/// The warm accent darkened enough to read as text.
const _unconfirmedInk = Color(0xFF9A5A1C);

/// A single action, such as changing the password.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              IconDisc(icon, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: Brand.text(16.5, weight: 700, color: Brand.ink),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Brand.slate),
            ],
          ),
        ),
      ),
    );
  }
}

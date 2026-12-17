import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../auth/login_screen.dart';
import '../auth/validators.dart';
import '../orders/order_track_screen.dart';
import '../stores/product_data.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import 'cart.dart';
import 'live_store.dart';
import 'order_draft.dart';
import 'order_repository.dart';
import 'pickup.dart';

/// Said when the menu can't be loaded to check the order's prices.
const menuNotLoadedMessage =
    "The menu didn't load, so the prices can't be checked yet. Check your "
    'connection and try again.';

/// Checkout at [store]: when to pick up, who's picking up, the store's
/// terms, a summary, and Place order.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.store,
    this.now = DateTime.now,
  });

  final Store store;

  /// The clock; tests set it.
  final DateTime Function() now;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen>
    with LiveStore<CheckoutScreen> {
  @override
  Store get openedStore => widget.store;

  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();

  StoreRepository? _repository;
  late Stream<List<Product>> _menu;
  ModalRoute<Object?>? _route;
  AppUser? _user;

  /// What was filled in from the profile, so a later, fuller profile can
  /// replace it (but never what the customer typed).
  String? _autoName;
  String? _autoPhone;

  /// Null until the customer picks: then ASAP or a chosen time.
  bool? _asap;

  /// The chosen day (a [PickupDay.day]) and time; null for the first.
  DateTime? _day;
  DateTime? _slot;

  /// The pickup the screen showed last: what Place order sends.
  bool _shownAsap = false;
  DateTime? _shownSlot;

  /// Keeps the offered times fresh while the screen is open.
  Timer? _tick;

  var _terms = false;
  var _termsError = false;
  var _awaitingLogin = false;
  var _sending = false;
  var _sent = false;
  String? _error;
  String? _notice;

  /// The store as last heard: its hours and prices can change while open.
  Store get _store => liveStore;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_sending) setState(() {});
    });
    // The id this order will be sent under, kept with the order on the
    // phone, so no retry can send it twice.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cart = CartScope.read(context);
      if (cart.draft != null) {
        cart.ensureOrderId(OrderScope.of(context).newOrderId);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      _repository = repository;
      _menu = repository.watchMenu(_store.id);
    }
    followStore(repository);
    final user = AccountScope.userOf(context);
    if (user != null) {
      // Who's picking up, from the profile: also when the profile arrives
      // after signing in (it can come a moment later). Typed text stays.
      if (user.name.isNotEmpty &&
          (_name.text.trim().isEmpty || _name.text == _autoName)) {
        _name.text = _autoName = user.name;
      }
      if (user.phone.isNotEmpty &&
          (_phone.text.trim().isEmpty || _phone.text == _autoPhone)) {
        _phone.text = _autoPhone = user.phone;
      }
    }
    if (user != null && _user == null) {
      if (_awaitingLogin) {
        _awaitingLogin = false;
        final route = _route;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && route != null) {
            Navigator.of(context).popUntil((r) => r == route);
          }
        });
      }
    }
    _user = user;
  }

  @override
  void dispose() {
    _tick?.cancel();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final draft = CartScope.of(context).draft;
    if (draft == null || _sent) return const Scaffold();
    return StreamBuilder<List<Product>>(
      stream: _menu,
      builder: (context, snap) {
        final menu = snap.data;
        final lines = menu == null ? null : reprice(draft, menu, _store);
        if (lines != null && !canCheckOut(lines) && !_sending) {
          // Something changed since the order screen: go back to it.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && (_route?.isCurrent ?? false)) {
              Navigator.of(context).pop();
            }
          });
        }
        final now = widget.now();
        final days = pickupDays(_store, now);
        final asapOk = asapAvailable(_store, now);
        final canPick = days.isNotEmpty || asapOk;
        // Why the store can't take orders now, after (and only without) the
        // missing hours.
        final String? refusal = !canPick
            ? null
            : _store.paused
            ? "${_store.name} isn't taking orders right now."
            : _store.gcash == null
            ? "${_store.name} hasn't set up GCash yet, so it can't take "
                  'orders in the app.'
            : null;
        final total = lines == null ? draft.total : pricedTotal(lines);
        final ready =
            lines != null && canCheckOut(lines) && canPick && refusal == null;

        // No leaving while the order is on its way.
        return PopScope(
          canPop: !_sending,
          child: Scaffold(
            appBar: AppBar(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Checkout'),
                  Text(
                    _store.name,
                    style: Brand.text(14, weight: 700, color: Brand.slate),
                  ),
                ],
              ),
            ),
            body: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (snap.hasError)
                    _Callout(
                      menuNotLoadedMessage,
                      action: TextButton(
                        onPressed: () => setState(
                          () => _menu = _repository!.watchMenu(_store.id),
                        ),
                        child: const Text('Try again'),
                      ),
                    ),
                  const _Heading('Pickup'),
                  if (!canPick)
                    _Callout(
                      "${_store.name} hasn't set its pickup hours yet, so it "
                      "can't take orders in the app.",
                    )
                  else if (refusal != null)
                    _Callout(refusal)
                  else
                    _pickup(days, asapOk, now),
                  if (_notice case final notice?) _Callout(notice),
                  const _Heading('Your details'),
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Name'),
                    textCapitalization: TextCapitalization.words,
                    validator: validateName,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _phone,
                    decoration: const InputDecoration(labelText: 'Phone'),
                    keyboardType: TextInputType.phone,
                    validator: validateRequiredPhone,
                  ),
                  if (_store.note.isNotEmpty) ...[
                    const _Heading("Store's terms"),
                    Text(
                      _store.note,
                      style: Brand.text(15, weight: 600, color: Brand.ink),
                    ),
                    CheckboxListTile(
                      value: _terms,
                      onChanged: (v) => setState(() {
                        _terms = v ?? false;
                        if (_terms) _termsError = false;
                      }),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: const Text("I've read the store's terms"),
                      subtitle: _termsError
                          ? Text(
                              "Tick the box to agree to the store's terms.",
                              style: Brand.text(
                                13,
                                weight: 800,
                                color: const Color(0xFFA32121),
                              ),
                            )
                          : null,
                    ),
                  ],
                  const _Heading('Summary'),
                  for (final l
                      in lines ??
                          [
                            for (final l in draft.lines)
                              PricedLine(l, LineState.ok, l.unitPrice),
                          ])
                    _SummaryRow(
                      '${l.line.name} × ${l.line.qty}',
                      pesos(l.lineTotal),
                    ),
                  const Divider(height: 24),
                  _SummaryRow('Total', pesos(total), bold: true),
                  const SizedBox(height: 6),
                  Text(
                    "You'll pay with GCash after you place the order.",
                    style: Brand.text(14, weight: 600, color: Brand.slate),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Right above the button, so it's seen.
                    if (_error case final error?)
                      _Callout(
                        error,
                        // Only when Place order could send it too: not after
                        // the store paused or the order stopped fitting.
                        action: TextButton(
                          onPressed: ready && !_sending
                              ? () => _place(lines)
                              : null,
                          child: const Text('Try again'),
                        ),
                      ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: ready && !_sending
                          ? () => _place(lines)
                          : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        textStyle: Brand.text(16, weight: 900),
                      ),
                      child: _sending
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                  ),
                                ),
                                SizedBox(width: 12),
                                Text('Sending…'),
                              ],
                            )
                          : Text('Place order · ${pesos(total)}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _pickup(List<PickupDay> days, bool asapOk, DateTime now) {
    final asap = asapOk && (_asap ?? true);
    final day = days.isEmpty
        ? null
        : days.where((d) => d.day == _day).firstOrNull ?? days.first;
    final slot = day == null
        ? null
        : (day.slots.contains(_slot) ? _slot : day.slots.first);
    // What Place order will send: exactly what is on screen now.
    _shownAsap = asap;
    _shownSlot = asap ? null : slot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RadioGroup<bool>(
          groupValue: asap,
          onChanged: (v) => setState(() {
            _asap = v;
            _notice = null;
          }),
          child: Column(
            children: [
              if (asapOk)
                RadioListTile<bool>(
                  value: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('As soon as possible'),
                  subtitle: Text('about ${_store.prepMinutes} min'),
                ),
              if (days.isNotEmpty)
                const RadioListTile<bool>(
                  value: false,
                  contentPadding: EdgeInsets.zero,
                  title: Text('Choose a time'),
                ),
            ],
          ),
        ),
        if (!asap && day != null)
          Row(
            children: [
              Expanded(
                child: DropdownButton<DateTime>(
                  isExpanded: true,
                  value: day.day,
                  items: [
                    for (final d in days)
                      DropdownMenuItem(
                        value: d.day,
                        child: Text(dayLabel(d.day, now)),
                      ),
                  ],
                  onChanged: (d) => setState(() {
                    _day = d;
                    _slot = null;
                    _notice = null;
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButton<DateTime>(
                  isExpanded: true,
                  value: slot,
                  items: [
                    for (final s in day.slots)
                      DropdownMenuItem(value: s, child: Text(timeLabel(s))),
                  ],
                  onChanged: (s) => setState(() {
                    _slot = s;
                    _notice = null;
                  }),
                ),
              ),
            ],
          ),
      ],
    );
  }

  /// The pickup the screen showed, if it still holds: ASAP and its time,
  /// or the time shown. Null when it no longer holds; then the screen
  /// shows a new choice and says why, and nothing is sent.
  ({bool asap, DateTime at})? _pickupNow() {
    final now = widget.now();
    final days = pickupDays(_store, now);
    if (_shownAsap) {
      if (asapAvailable(_store, now)) {
        return (asap: true, at: asapTime(_store, now));
      }
      setState(() {
        _asap = false;
        _notice = "As soon as possible isn't available any more. Pick a time.";
      });
      return null;
    }
    final shown = _shownSlot;
    if (shown != null && days.any((d) => d.slots.contains(shown))) {
      return (asap: false, at: shown);
    }
    // The time shown is gone: show the next one that's still open.
    final next = [for (final d in days) ...d.slots]
        .where((s) => shown == null || s.isAfter(shown))
        .firstOrNull;
    setState(() {
      _asap = false;
      if (next != null) {
        _day = days.firstWhere((d) => d.slots.contains(next)).day;
        _slot = next;
        _notice = "That time has passed; we picked the next one.";
      } else {
        _notice = "That time isn't available any more. Pick another.";
      }
    });
    return null;
  }

  /// Orders need a confirmed email. Checks again first, in case the link was
  /// just opened; if it still isn't confirmed, says so (with a way to get a
  /// new link) and answers false.
  Future<bool> _emailConfirmed() async {
    final accounts = AccountScope.repositoryOf(context);
    await accounts.refresh();
    if (!mounted) return false;
    final user = accounts.currentUser;
    if (user == null || user.emailVerified) return user != null;
    final resend = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmEmailDialog(email: user.email),
    );
    if (resend != true || !mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    String said;
    try {
      await accounts.sendEmailVerification();
      said = 'Link sent to ${user.email}.';
    } on AccountException catch (e) {
      said = e.message;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
    return false;
  }

  Future<void> _place(List<PricedLine>? lines) async {
    if (_sending || lines == null) return;
    final user = AccountScope.userOf(context);
    if (user == null) {
      _awaitingLogin = true;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Log in to order')),
            body: const LoginScreen(),
          ),
        ),
      );
      // Back without logging in: nothing more to do.
      if (mounted && AccountScope.userOf(context) == null) {
        _awaitingLogin = false;
      }
      return;
    }
    if (!user.emailVerified && !await _emailConfirmed()) return;
    if (!mounted) return;
    final formOk = _form.currentState!.validate();
    if (_store.note.isNotEmpty && !_terms) {
      setState(() => _termsError = true);
      return;
    }
    if (!formOk) return;
    final pickup = _pickupNow();
    if (pickup == null) return;

    final cart = CartScope.read(context);
    final orders = OrderScope.of(context);
    final navigator = Navigator.of(context);
    final draft = cart.draft;
    if (draft == null) return;
    final id = cart.ensureOrderId(orders.newOrderId);
    final data = orderData(
      draft: draft,
      lines: lines,
      uid: user.uid,
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      asap: pickup.asap,
      pickupAt: pickup.at,
      termsAccepted: _terms,
    );
    setState(() {
      _sending = true;
      _error = null;
    });
    Map<String, dynamic>? existing;
    try {
      existing = await orders.place(id, data);
    } catch (e) {
      // Whatever went wrong, the order stays on the phone to try again.
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e is OrderException ? e.message : notSentMessage;
        });
      }
      return;
    }
    // It reached the store: it leaves the phone, even if this screen
    // was closed meanwhile.
    cart.clear();
    if (!mounted) return;
    setState(() => _sent = true);
    // The order's own screen follows it live; when an earlier try had
    // already reached the store, it says so above what was sent then.
    await navigator.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => OrderTrackScreen(
          orderId: id,
          fromCheckout: true,
          note: existing == null
              ? null
              : 'This order had already reached ${draft.storeName}, '
                    'as shown here.',
          now: widget.now,
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 6),
    child: Text(text, style: Brand.text(18, weight: 900, color: Brand.ink)),
  );
}

class _Callout extends StatelessWidget {
  const _Callout(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFFDEAEA),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: Brand.text(
                  15,
                  weight: 700,
                  color: const Color(0xFF7A1A1A),
                ),
              ),
            ),
            ?action,
          ],
        ),
      ),
    ),
  );
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(this.label, this.amount, {this.bold = false});

  final String label;
  final String amount;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = Brand.text(
      bold ? 18 : 15,
      weight: bold ? 900 : 700,
      color: bold ? Brand.ink : Brand.slate,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(amount, style: style),
        ],
      ),
    );
  }
}

/// Said when someone taps Place order before confirming their email. Pops
/// true for Resend link.
class _ConfirmEmailDialog extends StatelessWidget {
  const _ConfirmEmailDialog({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(
      Icons.mark_email_unread_rounded,
      color: Brand.royal,
      size: 36,
    ),
    title: const Text('Confirm your email to order'),
    content: Text(
      'Stores take orders only from confirmed accounts. Open the link we '
      'sent to $email, then come back and tap Place order again.',
      textAlign: TextAlign.center,
      style: Brand.text(16, weight: 600, color: Brand.slate, height: 1.4),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Resend link'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('OK'),
      ),
    ],
  );
}

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../common/clock.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import 'owner_repository.dart';

/// Opens the sheet where a store owner types the code QuickServe gave them,
/// linking their account to the store.
Future<void> showLinkStoreSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _LinkStoreSheet(),
    );

class _LinkStoreSheet extends StatefulWidget {
  const _LinkStoreSheet();

  @override
  State<_LinkStoreSheet> createState() => _LinkStoreSheetState();
}

class _LinkStoreSheetState extends State<_LinkStoreSheet> {
  final _code = TextEditingController();
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _link() async {
    final user = AccountScope.userOf(context);
    if (_busy || user == null) return;
    final owners = OwnerScope.of(context);
    final stores = StoreScope.of(context);
    final now = ClockScope.nowOf(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final storeId = await owners.claim(user.uid, _code.text, now: now);
      final name = await _nameOf(stores, storeId);
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Linked to $name')));
    } on OwnerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The store's name, or its id when the stores can't be had in time.
  static Future<String> _nameOf(StoreRepository stores, String storeId) async {
    var store = storesInHand(stores)?.where((s) => s.id == storeId).firstOrNull;
    if (store == null) {
      try {
        final loaded = await stores.watchStores().first.timeout(
          const Duration(seconds: 5),
        );
        store = loaded.where((s) => s.id == storeId).firstOrNull;
      } on Object catch (e) {
        debugPrint('Stores not loaded for the link message: $e');
      }
    }
    return store?.name ?? storeId;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Link your store',
            style: Brand.text(22, weight: 900, color: Brand.navy),
          ),
          const SizedBox(height: 6),
          Text(
            'Enter the code QuickServe gave you.',
            style: Brand.text(15, weight: 600, color: Brand.slate),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _code,
            enabled: !_busy,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => unawaited(_link()),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: 'Store code',
              hintText: 'ABCD-2345',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy ? null : _link,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              textStyle: Brand.text(16, weight: 900),
            ),
            child: Text(_busy ? 'Linking…' : 'Link store'),
          ),
        ],
      ),
    );
  }
}

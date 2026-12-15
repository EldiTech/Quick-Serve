import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../device/device_services.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../widgets/page_parts.dart';
import '../widgets/placeholders.dart';
import '../widgets/plate_loader.dart';
import 'owner_repository.dart';
import 'side_parts.dart';

/// Said under the GCash number when it isn't one.
const gcashNumberMessage = 'Enter the 11-digit GCash number, starting with 09';

/// Said under the name on GCash when it is empty or too long.
const gcashNameMessage = 'Enter the name GCash shows (up to 60 characters)';

/// The longest name on GCash, in characters.
const maxGcashNameLength = 60;

/// The store's settings: its GCash details (QR picture, number, name), and
/// Pause orders.
class StoreSettings extends StatefulWidget {
  const StoreSettings({super.key, required this.storeId});

  final String storeId;

  @override
  State<StoreSettings> createState() => _StoreSettingsState();
}

class _StoreSettingsState extends State<StoreSettings> {
  StoreRepository? _repository;
  StreamSubscription<List<Store>>? _subscription;

  /// The store as last heard; null until the stores arrive (or when it
  /// isn't among them).
  Store? _store;

  /// The stores have arrived at least once.
  var _loaded = false;

  final _number = TextEditingController();
  final _name = TextEditingController();

  /// The fields were filled in from the store's saved details, once.
  var _filled = false;

  /// A QR picture chosen and not saved yet.
  PickedImage? _picked;

  /// The QR picture saved from here, shown until the screen closes.
  Uint8List? _savedQr;

  String? _qrKey;
  Future<Uint8List?>? _qr;

  String? _numberError;
  String? _nameError;

  /// Under the QR button: the picture can't be used, or there is none.
  String? _qrError;

  /// Under Save: why the details weren't saved.
  String? _saveError;

  var _picking = false;
  var _saving = false;

  /// Pause flipped here, until the store shows it.
  bool? _pausedFlip;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = StoreScope.of(context);
    if (repository != _repository) {
      final first = _repository == null;
      _repository = repository;
      // Only before the fields are built: filling them later, during a
      // build, would rebuild them in the middle of it.
      if (first) {
        if (storesInHand(repository) case final stores?) _take(stores);
      }
      unawaited(_subscription?.cancel());
      _subscription = repository.watchStores().listen(
        (stores) => setState(() => _take(stores)),
        onError: (Object e) => debugPrint('Stores failed to load: $e'),
      );
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  void _take(List<Store> stores) {
    final store = stores.where((s) => s.id == widget.storeId).firstOrNull;
    _store = store;
    _loaded = true;
    if (_pausedFlip != null && store?.paused == _pausedFlip) {
      _pausedFlip = null;
    }
    if (!_filled && store != null) {
      _filled = true;
      _number.text = store.gcash?.number ?? '';
      _name.text = store.gcash?.name ?? '';
    }
  }

  bool get _hasQr =>
      _picked != null || _savedQr != null || _store?.gcash != null;

  Future<Uint8List?> _savedQrOf(String storeId, GcashInfo gcash) {
    final key = '$storeId/${gcash.qrImageId}';
    if (key != _qrKey) {
      _qrKey = key;
      _qr = StoreScope.of(context).image(storeId, gcash.qrImageId);
    }
    return _qr!;
  }

  Future<void> _pickQr() async {
    final device = DeviceScope.of(context);
    setState(() {
      _picking = true;
      _qrError = null;
    });
    try {
      final picked = await device.pickImage();
      if (picked != null && mounted) setState(() => _picked = picked);
    } on PictureTooBigException {
      if (mounted) setState(() => _qrError = pictureTooBigMessage);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    final store = _store;
    if (store == null || _saving) return;
    final number = _number.text.replaceAll(RegExp(r'[\s-]'), '');
    final name = _name.text.trim();
    final numberOk = RegExp(r'^09\d{9}$').hasMatch(number);
    final nameOk =
        name.isNotEmpty && name.characters.length <= maxGcashNameLength;
    final hasQr = _hasQr;
    setState(() {
      _numberError = numberOk ? null : gcashNumberMessage;
      _nameError = nameOk ? null : gcashNameMessage;
      _qrError = hasQr ? null : chooseQrMessage;
      _saveError = null;
    });
    if (!numberOk || !nameOk || !hasQr) return;

    final owners = OwnerScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final picked = _picked;
    setState(() => _saving = true);
    try {
      await owners.saveGcash(
        widget.storeId,
        qr: picked,
        number: number,
        name: name,
        storeName: store.name,
      );
      if (!mounted) return;
      setState(() {
        if (picked != null) {
          _savedQr = picked.jpeg;
          // Saved: the next save keeps it rather than sending it again.
          if (identical(_picked, picked)) _picked = null;
        }
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('GCash details saved')));
    } on OwnerException catch (e) {
      if (mounted) setState(() => _saveError = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setPaused(bool paused) async {
    final owners = OwnerScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _pausedFlip = paused);
    try {
      await owners.setPaused(widget.storeId, paused);
    } on OwnerException catch (e) {
      if (!mounted) return;
      // Back as the store has it, unless it was flipped again meanwhile.
      if (_pausedFlip == paused) setState(() => _pausedFlip = null);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) {
      return _loaded
          ? const SideNote("This store isn't in QuickServe right now.")
          : const WaitingState(text: 'Loading your store…');
    }
    final error = Theme.of(context).colorScheme.error;
    TextStyle errorStyle() => Brand.text(14, weight: 700, color: error);
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const SideHeading('GCash'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SoftCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: _qrPreview(store)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _picking || _saving ? null : _pickQr,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                  label: Text(
                    _hasQr ? 'Change QR picture' : 'Choose QR picture',
                  ),
                ),
                if (_qrError case final message?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(message, style: errorStyle()),
                  ),
                const SizedBox(height: 18),
                TextField(
                  controller: _number,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  decoration: InputDecoration(
                    labelText: 'GCash number',
                    errorText: _numberError,
                  ),
                  onChanged: (_) => setState(() => _numberError = null),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Name on GCash',
                    errorText: _nameError,
                  ),
                  onChanged: (_) => setState(() => _nameError = null),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    textStyle: Brand.text(16, weight: 900),
                  ),
                  child: Text(_saving ? 'Saving…' : 'Save GCash details'),
                ),
                if (_saveError case final message?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(message, style: errorStyle()),
                  ),
              ],
            ),
          ),
        ),
        const SideHeading('Pause orders'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SoftCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              title: Text(
                'Pause orders',
                style: Brand.text(16.5, weight: 700, color: Brand.ink),
              ),
              subtitle: const Text(
                'New orders are turned away until you switch this off.',
              ),
              value: _pausedFlip ?? store.paused,
              onChanged: _setPaused,
            ),
          ),
        ),
      ],
    );
  }

  /// The QR picture: the one just chosen, else the saved one, else a box
  /// saying there's none yet.
  Widget _qrPreview(Store store) {
    final bytes = _picked?.jpeg ?? _savedQr;
    if (bytes != null) return _QrPicture(bytes);
    final gcash = store.gcash;
    if (gcash == null) return const _QrBox(child: Text('No QR yet'));
    return FutureBuilder<Uint8List?>(
      future: _savedQrOf(store.id, gcash),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const _QrBox(
            child: Stack(
              alignment: Alignment.center,
              children: [
                QrSkeleton(size: _qrSide - 24),
                Text('Loading QR…'),
              ],
            ),
          );
        }
        final saved = snap.data;
        return saved == null
            ? const _QrBox(child: Text("Couldn't load the QR picture."))
            : _QrPicture(saved);
      },
    );
  }
}

const _qrSide = 180.0;

class _QrPicture extends StatelessWidget {
  const _QrPicture(this.bytes);

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: ColoredBox(
      color: Brand.paperLight,
      child: Image.memory(
        bytes,
        width: _qrSide,
        height: _qrSide,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        semanticLabel: 'Your GCash QR',
      ),
    ),
  );
}

/// The QR's place, with a word in it instead.
class _QrBox extends StatelessWidget {
  const _QrBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: _qrSide,
    height: _qrSide,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Brand.skyLight,
      borderRadius: BorderRadius.circular(14),
    ),
    child: DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      style: Brand.text(15, weight: 700, color: Brand.slate),
      child: child,
    ),
  );
}

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../device/device_services.dart';
import '../order/order_record.dart';
import '../order/order_repository.dart';
import '../stores/product_data.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../widgets/page_parts.dart';
import '../widgets/placeholders.dart';

/// A GCash reference number: up to 13 digits.
final _refPattern = RegExp(r'^\d{1,13}$');

/// Paying for a sent order with GCash: the amount, the store's QR and
/// number, then the customer's receipt and Send proof. While the store
/// checks a receipt, it says so instead.
class PayCard extends StatefulWidget {
  const PayCard({super.key, required this.order, required this.store});

  final OrderRecord order;

  /// The store, for its GCash details; null while the stores load.
  final Store? store;

  @override
  State<PayCard> createState() => _PayCardState();
}

class _PayCardState extends State<PayCard> {
  final _ref = TextEditingController();

  /// The receipt chosen, kept until it is sent (also when sending fails).
  PickedImage? _picked;
  String? _refError;

  /// Why the last pick or send didn't work.
  String? _error;
  var _picking = false;
  var _sending = false;

  /// The store's QR, asked for once per picture.
  String? _qrKey;
  Future<Uint8List?>? _qr;

  /// The receipt being checked, asked for again whenever the order changes
  /// (a receipt sent again after "Payment not found" replaces the first).
  String? _receiptKey;
  Future<Uint8List?>? _receipt;

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  String get _storeName => widget.order.storeName;

  Future<Uint8List?> _qrOf(String storeId, GcashInfo gcash) {
    final key = '$storeId/${gcash.qrImageId}';
    if (key != _qrKey) {
      _qrKey = key;
      _qr = StoreScope.of(context).image(storeId, gcash.qrImageId);
    }
    return _qr!;
  }

  Future<Uint8List?> _receiptOf(OrderRecord order) {
    final key = receiptKey(order);
    if (key != _receiptKey) {
      _receiptKey = key;
      _receipt = OrderScope.of(context).receipt(order.id);
    }
    return _receipt!;
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _saveQr(String storeId) async {
    final device = DeviceScope.of(context);
    final bytes = await _qr;
    final saved =
        bytes != null && await device.saveImage(bytes, 'gcash-qr-$storeId');
    if (!mounted) return;
    _say(
      saved
          ? 'Saved to Photos. In GCash, tap Pay QR, then Upload QR.'
          : "Couldn't save the QR. Use Copy number instead.",
    );
  }

  Future<void> _copyNumber(String number) async {
    await DeviceScope.of(context).copy(number);
    if (mounted) _say('Number copied');
  }

  Future<void> _pick() async {
    if (_picking || _sending) return;
    final device = DeviceScope.of(context);
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picked = await device.pickImage();
      if (picked != null && mounted) setState(() => _picked = picked);
    } on PictureTooBigException {
      if (mounted) setState(() => _error = pictureTooBigMessage);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    final picture = _picked;
    if (picture == null || _sending) return;
    final ref = _ref.text.replaceAll(RegExp(r'\s'), '');
    if (ref.isNotEmpty && !_refPattern.hasMatch(ref)) {
      setState(() => _refError = 'Digits only, up to 13');
      return;
    }
    final orders = OrderScope.of(context);
    final order = widget.order;
    setState(() {
      _sending = true;
      _refError = null;
      _error = null;
    });
    try {
      await orders.uploadReceipt(order.id, picture);
      await orders.change(
        order,
        order.sendProofChange(ref.isEmpty ? null : ref),
      );
      if (!mounted) return;
      setState(() {
        _picked = null;
        _ref.clear();
      });
    } on OrderException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final store = widget.store;
    final gcash = store?.gcash;
    final List<Widget> children;
    if (store == null) {
      children = [_plain('Loading payment details…')];
    } else if (gcash == null) {
      children = [
        _plain("$_storeName hasn't set up GCash. Call them about paying."),
      ];
    } else if (order.payment == PaymentState.checking) {
      children = [_checking(order)];
    } else {
      children = _pay(order, store.id, gcash);
    }
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _plain(String text) =>
      Text(text, style: Brand.text(15, weight: 700, color: Brand.slate));

  Widget _checking(OrderRecord order) => Row(
    children: [
      FutureBuilder<Uint8List?>(
        future: _receiptOf(order),
        builder: (context, snap) => snap.data == null
            ? const IconDisc(Icons.receipt_long_rounded, size: 52)
            : _Thumbnail(snap.data!, label: 'The receipt you sent'),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Text(
          'Payment sent. $_storeName is checking it.',
          style: Brand.text(16, weight: 800, color: Brand.navy, height: 1.3),
        ),
      ),
    ],
  );

  List<Widget> _pay(OrderRecord order, String storeId, GcashInfo gcash) {
    final note = order.paymentNote;
    final error = Theme.of(context).colorScheme.error;
    return [
      if (order.payment == PaymentState.rejected) ...[
        DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFFFDEAEA),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              note == null
                  ? "$_storeName couldn't find your payment. Send the "
                        'receipt again.'
                  : "$_storeName couldn't find your payment: $note. Send the "
                        'receipt again.',
              style: Brand.text(
                15,
                weight: 700,
                color: const Color(0xFF7A1A1A),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],
      Text(
        'Pay ${pesos(order.total)} to $_storeName with GCash',
        style: Brand.text(18, weight: 900, color: Brand.navy, height: 1.25),
      ),
      const SizedBox(height: 14),
      Center(
        child: FutureBuilder<Uint8List?>(
          future: _qrOf(storeId, gcash),
          builder: (context, snap) {
            final bytes = snap.data;
            if (bytes != null) {
              return ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  bytes,
                  width: 220,
                  height: 220,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  semanticLabel: 'GCash QR code for $_storeName',
                ),
              );
            }
            if (snap.connectionState != ConnectionState.done) {
              // A QR-shaped placeholder, today's words on a pill over it.
              return SizedBox.square(
                dimension: 220,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const QrSkeleton(size: 220),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Brand.paperLight,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        child: Text(
                          'Loading QR…',
                          textAlign: TextAlign.center,
                          style: Brand.text(
                            14,
                            weight: 700,
                            color: Brand.slate,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            return SizedBox(
              width: 220,
              height: 72,
              child: Center(
                child: Text(
                  "Couldn't load the QR. Use Copy number instead.",
                  textAlign: TextAlign.center,
                  style: Brand.text(14, weight: 700, color: Brand.slate),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 10),
      Text(
        '${gcash.name} · ${formatPhone(gcash.number)}',
        textAlign: TextAlign.center,
        style: Brand.text(16, weight: 800, color: Brand.ink),
      ),
      const SizedBox(height: 12),
      // Full width, one above the other: side by side they didn't fit, and
      // wrapping left two buttons of different widths.
      OutlinedButton.icon(
        onPressed: () => _saveQr(storeId),
        icon: const Icon(Icons.download_rounded, size: 20),
        label: const Text('Save QR to Photos'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => _copyNumber(gcash.number),
        icon: const Icon(Icons.copy_rounded, size: 20),
        label: const Text('Copy number'),
      ),
      const Divider(height: 32),
      Text(
        'After paying, send the receipt',
        style: Brand.text(16, weight: 900, color: Brand.navy),
      ),
      const SizedBox(height: 4),
      Text(
        'A screenshot of the GCash receipt, from Photos.',
        style: Brand.text(14, weight: 600, color: Brand.slate),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          if (_picked case final picked?) ...[
            _Thumbnail(picked.jpeg, label: 'Your receipt'),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _picking || _sending ? null : _pick,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
              label: Text(_picked == null ? 'Add receipt' : 'Change receipt'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _ref,
        enabled: !_sending,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Reference number (optional)',
          errorText: _refError,
        ),
        onChanged: (_) {
          if (_refError != null) setState(() => _refError = null);
        },
      ),
      const SizedBox(height: 14),
      FilledButton(
        onPressed: _picked == null || _sending ? null : _send,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          textStyle: Brand.text(16, weight: 900),
        ),
        child: Text(_sending ? 'Sending…' : 'Send proof'),
      ),
      if (_error case final message?) ...[
        const SizedBox(height: 10),
        Text(message, style: Brand.text(14.5, weight: 700, color: error)),
      ],
    ];
  }
}

/// A receipt picture, small.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.bytes, {required this.label});

  final Uint8List bytes;
  final String label;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Image.memory(
      bytes,
      width: 56,
      height: 72,
      fit: BoxFit.cover,
      cacheWidth: 168,
      gaplessPlayback: true,
      semanticLabel: label,
    ),
  );
}

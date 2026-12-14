import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The most a stored picture may weigh (the rules' limit), in bytes.
const maxImageBytes = 614400;

/// The longest side a stored picture may have, in pixels.
const maxImageSide = 1600;

/// A picture from Photos, made ready to store: a JPEG within the limits.
@immutable
class PickedImage {
  const PickedImage(this.jpeg, this.width, this.height);

  final Uint8List jpeg;
  final int width;
  final int height;
}

/// The picked picture can't be made small enough.
class PictureTooBigException implements Exception {
  const PictureTooBigException();
}

const pictureTooBigMessage =
    'That picture is too big. Try a screenshot instead.';

/// [bytes] as a JPEG that fits: its long side cut to [maxImageSide] when
/// longer, flattened onto white (so a see-through QR doesn't turn black),
/// then saved at quality 85, 70, 55 or 40, whichever first fits in
/// [maxBytes]. Null when [bytes] isn't a picture or is still too big.
PickedImage? shrinkToJpeg(Uint8List bytes, {int maxBytes = maxImageBytes}) {
  img.Image? picture;
  try {
    picture = img.decodeImage(bytes);
  } on Object {
    return null;
  }
  if (picture == null) return null;
  if (math.max(picture.width, picture.height) > maxImageSide) {
    picture = picture.width >= picture.height
        ? img.copyResize(
            picture,
            width: maxImageSide,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            picture,
            height: maxImageSide,
            interpolation: img.Interpolation.average,
          );
  }
  final flat = img.Image(width: picture.width, height: picture.height);
  img.fill(flat, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(flat, picture);
  for (final quality in const [85, 70, 55, 40]) {
    final jpeg = img.encodeJpg(flat, quality: quality);
    if (jpeg.length <= maxBytes) {
      return PickedImage(jpeg, flat.width, flat.height);
    }
  }
  return null;
}

/// Google Maps at the pin, or a search for the address without one.
Uri mapsUri({({double lat, double lng})? geo, required String address}) =>
    Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': geo != null ? '${geo.lat},${geo.lng}' : address,
    });

/// The dialer at [phone] (only its digits and +).
Uri telUri(String phone) =>
    Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), ''));

/// "0917 123 4567" for an 11-digit mobile number; anything else as it is.
String formatPhone(String number) {
  if (!RegExp(r'^09\d{9}$').hasMatch(number)) return number;
  return '${number.substring(0, 4)} ${number.substring(4, 7)} '
      '${number.substring(7)}';
}

/// What the app asks of the phone. Widget tests use a fake.
abstract interface class DeviceServices {
  /// Opens maps at the store; false when nothing could open it.
  Future<bool> openMaps({
    ({double lat, double lng})? geo,
    required String address,
  });

  /// Opens the dialer at [phone]; false when nothing could open it.
  Future<bool> call(String phone);

  /// A picture from Photos, made ready to store. Null when the person
  /// cancels; throws [PictureTooBigException].
  Future<PickedImage?> pickImage();

  /// Saves a picture to Photos; false when it couldn't.
  Future<bool> saveImage(Uint8List bytes, String name);

  /// The new-order chime and a buzz.
  Future<void> ring();

  /// Puts [text] on the clipboard.
  Future<void> copy(String text);
}

/// The real phone.
class PhoneDeviceServices implements DeviceServices {
  PhoneDeviceServices();

  /// One player for the app's life, ready for short sounds.
  Future<AudioPlayer>? _player;

  @override
  Future<bool> openMaps({
    ({double lat, double lng})? geo,
    required String address,
  }) => _launch(mapsUri(geo: geo, address: address));

  @override
  Future<bool> call(String phone) => _launch(telUri(phone));

  static Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object catch (e) {
      debugPrint('Could not open $uri: $e');
      return false;
    }
  }

  @override
  Future<PickedImage?> pickImage() async {
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(source: ImageSource.gallery);
    } on PlatformException catch (e) {
      debugPrint('Photos did not open: ${e.code} ${e.message}');
      return null;
    }
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final picture = await compute(shrinkToJpeg, bytes);
    if (picture == null) throw const PictureTooBigException();
    return picture;
  }

  @override
  Future<bool> saveImage(Uint8List bytes, String name) async {
    try {
      if (!await Gal.hasPermission()) await Gal.requestPermission();
      await Gal.putImageBytes(bytes, name: name);
      return true;
    } on GalException catch (e) {
      debugPrint('Picture not saved: ${e.type}');
      return false;
    } on PlatformException catch (e) {
      debugPrint('Picture not saved: ${e.code} ${e.message}');
      return false;
    }
  }

  Future<AudioPlayer> _makePlayer() async {
    final player = AudioPlayer();
    await player.setPlayerMode(PlayerMode.lowLatency);
    return player;
  }

  @override
  Future<void> ring() async {
    try {
      final player = await (_player ??= _makePlayer());
      await player.play(AssetSource('sounds/new_order.wav'));
    } on Object catch (e) {
      debugPrint('Chime did not play: $e');
    }
    await HapticFeedback.vibrate();
  }

  @override
  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}

/// No phone features (tests and previews without a scope).
class NoDeviceServices implements DeviceServices {
  const NoDeviceServices();

  @override
  Future<bool> openMaps({
    ({double lat, double lng})? geo,
    required String address,
  }) async => false;

  @override
  Future<bool> call(String phone) async => false;

  @override
  Future<PickedImage?> pickImage() async => null;

  @override
  Future<bool> saveImage(Uint8List bytes, String name) async => false;

  @override
  Future<void> ring() async {}

  @override
  Future<void> copy(String text) async {}
}

/// Hands [DeviceServices] down the tree; without one above it,
/// [DeviceScope.of] gives [NoDeviceServices].
class DeviceScope extends InheritedWidget {
  const DeviceScope({super.key, required this.device, required super.child});

  final DeviceServices device;

  static DeviceServices of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DeviceScope>()?.device ??
      const NoDeviceServices();

  @override
  bool updateShouldNotify(DeviceScope oldWidget) => device != oldWidget.device;
}

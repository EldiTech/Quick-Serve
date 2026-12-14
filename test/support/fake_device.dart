import 'dart:typed_data';

import 'package:quickserve/device/device_services.dart';

/// The phone, in memory: records what the app asked of it.
class FakeDeviceServices implements DeviceServices {
  /// Every maps request.
  final maps = <({({double lat, double lng})? geo, String address})>[];

  /// Every number dialled.
  final calls = <String>[];

  /// Pictures saved to Photos, by name.
  final saved = <String, Uint8List>{};

  /// Everything copied.
  final copied = <String>[];

  /// How many times the chime rang.
  var rings = 0;

  /// What the next pick returns (null: the person cancelled).
  PickedImage? nextPick;

  /// Picks throw [PictureTooBigException].
  var pickTooBig = false;

  /// What saving to Photos answers.
  var saveResult = true;

  @override
  Future<bool> openMaps({
    ({double lat, double lng})? geo,
    required String address,
  }) async {
    maps.add((geo: geo, address: address));
    return true;
  }

  @override
  Future<bool> call(String phone) async {
    calls.add(phone);
    return true;
  }

  @override
  Future<PickedImage?> pickImage() async {
    if (pickTooBig) throw const PictureTooBigException();
    return nextPick;
  }

  @override
  Future<bool> saveImage(Uint8List bytes, String name) async {
    if (saveResult) saved[name] = bytes;
    return saveResult;
  }

  @override
  Future<void> ring() async => rings++;

  @override
  Future<void> copy(String text) async => copied.add(text);
}

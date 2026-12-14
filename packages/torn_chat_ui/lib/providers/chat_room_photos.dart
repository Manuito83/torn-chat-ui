import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Small copies of the player's pictures
class ChatRoomPhotos extends ChangeNotifier {
  ChatRoomPhotos({Future<Directory> Function()? locate}) : _locate = locate ?? getApplicationSupportDirectory;

  static const int side = 256;

  final Future<Directory> Function() _locate;
  Directory? _dir;
  final Set<String> _names = {};

  Future<Directory> _open() async =>
      _dir ??= await Directory('${(await _locate()).path}/chat_room_photos').create(recursive: true);

  /// Drops the ones no room uses
  Future<void> start(Set<String> used) async {
    try {
      final dir = await _open();
      await for (final file in dir.list()) {
        final name = file.uri.pathSegments.last;
        used.contains(name) ? _names.add(name) : await file.delete();
      }
    } catch (e) {
      debugPrint('Room photos not read: $e');
    }
    notifyListeners();
  }

  File? file(String? name) => name == null || !_names.contains(name) ? null : File('${_dir!.path}/$name');

  /// Null when the picture can't be read
  Future<String?> add(Uint8List picked) async {
    try {
      final small = await squarePng(picked);
      final name = '${DateTime.now().microsecondsSinceEpoch}.png';
      await File('${(await _open()).path}/$name').writeAsBytes(small, flush: true);
      _names.add(name);
      return name;
    } catch (e) {
      debugPrint('Room photo not saved: $e');
      return null;
    }
  }
}

/// Center square, shrunk
Future<Uint8List> squarePng(Uint8List picked, {int side = ChatRoomPhotos.side}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(picked);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = math.min(1, side / math.min(width, height));
      return ui.TargetImageSize(width: (width * scale).ceil(), height: (height * scale).ceil());
    },
  );
  final image = (await codec.getNextFrame()).image;
  final short = math.min(image.width, image.height).toDouble();
  final from = ui.Rect.fromLTWH((image.width - short) / 2, (image.height - short) / 2, short, short);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    from,
    ui.Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final square = await picture.toImage(side, side);
  try {
    return (await square.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  } finally {
    image.dispose();
    square.dispose();
    picture.dispose();
    codec.dispose();
  }
}

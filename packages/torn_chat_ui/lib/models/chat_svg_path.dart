import 'dart:ui';

import 'chat_room_icon_data.dart';

/// Null for a key Torn's set lacks
({Rect box, Path path})? chatRoomIconShape(String? key) {
  final data = chatRoomIconData[key];
  if (data == null) return null;
  final parts = data.split(' ');
  final box = [for (final n in parts.take(4)) double.parse(n)];
  try {
    return (box: Rect.fromLTWH(box[0], box[1], box[2], box[3]), path: chatSvgPath(parts.skip(4).join(' ')));
  } on FormatException {
    return null;
  }
}

/// Path data of an SVG "d" attribute
Path chatSvgPath(String d) {
  final path = Path();
  final number = RegExp(r'[-+]?(?:\d+\.\d*|\.\d+|\d+)(?:[eE][-+]?\d+)?');
  var i = 0;
  void skip() {
    while (i < d.length && (d[i] == ',' || d.codeUnitAt(i) <= 32)) {
      i++;
    }
  }

  double next() {
    skip();
    final match = number.matchAsPrefix(d, i);
    if (match == null) throw FormatException('Not a number', d, i);
    i = match.end;
    return double.parse(match[0]!);
  }

  // Arc flags may come glued: "011"
  bool flag() {
    skip();
    if (i >= d.length || (d[i] != '0' && d[i] != '1')) throw FormatException('Not a flag', d, i);
    return d[i++] == '1';
  }

  var x = 0.0, y = 0.0;
  var startX = 0.0, startY = 0.0;
  var controlX = 0.0, controlY = 0.0;
  var command = '';
  var previous = '';
  while (true) {
    skip();
    if (i >= d.length) break;
    final unit = d.codeUnitAt(i) | 0x20;
    if (unit >= 0x61 && unit <= 0x7a) {
      command = d[i++];
    } else if (command == 'M') {
      command = 'L';
    } else if (command == 'm') {
      command = 'l';
    } else if (command.isEmpty || command == 'Z' || command == 'z') {
      throw FormatException('Number without a command', d, i);
    }
    final shape = command.toUpperCase();
    final relative = command != shape;
    final baseX = relative ? x : 0.0, baseY = relative ? y : 0.0;
    switch (shape) {
      case 'Z':
        path.close();
        x = startX;
        y = startY;
      case 'M':
        x = startX = baseX + next();
        y = startY = baseY + next();
        path.moveTo(x, y);
      case 'L':
        x = baseX + next();
        y = baseY + next();
        path.lineTo(x, y);
      case 'H':
        x = baseX + next();
        path.lineTo(x, y);
      case 'V':
        y = baseY + next();
        path.lineTo(x, y);
      case 'C' || 'S':
        final smooth = previous == 'C' || previous == 'S';
        final x1 = shape == 'C' ? baseX + next() : (smooth ? 2 * x - controlX : x);
        final y1 = shape == 'C' ? baseY + next() : (smooth ? 2 * y - controlY : y);
        controlX = baseX + next();
        controlY = baseY + next();
        x = baseX + next();
        y = baseY + next();
        path.cubicTo(x1, y1, controlX, controlY, x, y);
      case 'Q' || 'T':
        final smooth = previous == 'Q' || previous == 'T';
        controlX = shape == 'Q' ? baseX + next() : (smooth ? 2 * x - controlX : x);
        controlY = shape == 'Q' ? baseY + next() : (smooth ? 2 * y - controlY : y);
        x = baseX + next();
        y = baseY + next();
        path.quadraticBezierTo(controlX, controlY, x, y);
      case 'A':
        final radius = Radius.elliptical(next(), next());
        final rotation = next();
        final large = flag();
        final clockwise = flag();
        x = baseX + next();
        y = baseY + next();
        path.arcToPoint(Offset(x, y), radius: radius, rotation: rotation, largeArc: large, clockwise: clockwise);
      default:
        throw FormatException('Unknown command $command', d, i);
    }
    previous = shape;
  }
  return path;
}

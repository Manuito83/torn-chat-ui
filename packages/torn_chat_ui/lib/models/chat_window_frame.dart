import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueChanged;
import 'package:flutter/painting.dart';
import 'package:flutter/semantics.dart';
import 'package:torn_chat_core/split_side.dart';

enum ChatWindowSize {
  s(Size(260, 300)),
  m(Size(340, 440)),
  l(Size(420, 640));

  const ChatWindowSize(this.size);

  final Size size;

  String get label => name.toUpperCase();

  ChatWindowSize get next => values[(index + 1) % values.length];
}

const Size chatWindowMinSize = Size(220, 200);
const Size chatBigWindowMinSize = Size(280, 360);
const double chatKeyboardMinHeight = 250;

/// [area] on [side] of the divider
Rect chatWindowPanel(Rect area, Rect? divider, SplitSide? side) => switch ((divider, side)) {
  (final d?, SplitSide.left) => Rect.fromLTRB(area.left, area.top, math.max(area.left, d.left), area.bottom),
  (final d?, SplitSide.right) => Rect.fromLTRB(math.min(d.right, area.right), area.top, area.right, area.bottom),
  _ => area,
};

Rect chatWindowFit(Rect frame, Rect area, {Size min = chatWindowMinSize}) {
  final width = frame.width.clamp(math.min(min.width, area.width), area.width).toDouble();
  final height = frame.height.clamp(math.min(min.height, area.height), area.height).toDouble();
  // Rounding can invert the limits
  return Rect.fromLTWH(
    frame.left.clamp(area.left, math.max(area.left, area.right - width)).toDouble(),
    frame.top.clamp(area.top, math.max(area.top, area.bottom - height)).toDouble(),
    width,
    height,
  );
}

/// Shrinks over a keyboard, then rises
Rect chatWindowAboveKeyboard(Rect frame, Rect area) {
  if (frame.bottom <= area.bottom) return frame;
  final height = math.min(area.height, math.max(chatKeyboardMinHeight, area.bottom - frame.top));
  return Rect.fromLTWH(frame.left, area.bottom - height, frame.width, height);
}

/// Like [chatWindowFit] but free to leave sideways
Rect chatWindowLoose(Rect frame, Rect area, {Size min = chatWindowMinSize}) {
  final fitted = chatWindowFit(frame, area, min: min);
  final left = frame.left.clamp(area.left - fitted.width, area.right).toDouble();
  return Rect.fromLTWH(left, fitted.top, fitted.width, fitted.height);
}

/// Half the free room toward [direction]
Rect chatWindowNudge(Rect frame, Rect area, Offset direction) {
  final room = Size(math.max(0, area.width - frame.width), math.max(0, area.height - frame.height));
  return Rect.fromLTWH(
    (frame.left + direction.dx * room.width / 2).clamp(area.left, area.left + room.width).toDouble(),
    (frame.top + direction.dy * room.height / 2).clamp(area.top, area.top + room.height).toDouble(),
    frame.width,
    frame.height,
  );
}

/// Screen reader moves instead of dragging
Map<CustomSemanticsAction, VoidCallback> chatWindowMoves(Rect frame, Rect area, ValueChanged<Rect> onMove) {
  final directions = {
    if (frame.top > area.top + 0.5) 'Move up': const Offset(0, -1),
    if (frame.bottom < area.bottom - 0.5) 'Move down': const Offset(0, 1),
    if (frame.left > area.left + 0.5) 'Move left': const Offset(-1, 0),
    if (frame.right < area.right - 0.5) 'Move right': const Offset(1, 0),
  };
  return {
    for (final MapEntry(key: label, value: direction) in directions.entries)
      CustomSemanticsAction(label: label): () => onMove(chatWindowNudge(frame, area, direction)),
  };
}

/// Share of the width out of [area]
double chatWindowOutside(Rect frame, Rect area) {
  final out = math.max(0.0, area.left - frame.left) + math.max(0.0, frame.right - area.right);
  return frame.width <= 0 ? 0 : out / frame.width;
}

String encodeChatWindow(String roomId, Rect frame, ChatWindowSize? preset) => [
  roomId,
  for (final v in [frame.left, frame.top, frame.width, frame.height]) v.toStringAsFixed(1),
  preset?.name ?? '',
].join('|');

({String roomId, Rect? frame, ChatWindowSize? preset}) decodeChatWindow(String entry) {
  final parts = entry.split('|');
  if (parts.length < 6) return (roomId: entry, frame: null, preset: null);
  final roomId = parts.sublist(0, parts.length - 5).join('|');
  final v = parts.sublist(parts.length - 5, parts.length - 1).map(double.tryParse).toList();
  if (v.contains(null)) return (roomId: roomId, frame: null, preset: null);
  return (
    roomId: roomId,
    frame: Rect.fromLTWH(v[0]!, v[1]!, v[2]!, v[3]!),
    preset: ChatWindowSize.values.asNameMap()[parts.last],
  );
}

import 'package:material_ui/material_ui.dart';

import '../models/chat_svg_path.dart';

/// Torn's own icon of a player room
class ChatRoomIcon extends StatefulWidget {
  const ChatRoomIcon({super.key, required this.icon, required this.size, required this.color});

  final String? icon;
  final double size;
  final Color color;

  @override
  State<ChatRoomIcon> createState() => _ChatRoomIconState();
}

class _ChatRoomIconState extends State<ChatRoomIcon> {
  late ({Rect box, Path path})? _shape = chatRoomIconShape(widget.icon);

  @override
  void didUpdateWidget(ChatRoomIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.icon != widget.icon) _shape = chatRoomIconShape(widget.icon);
  }

  @override
  Widget build(BuildContext context) {
    final shape = _shape;
    if (shape == null) return Icon(Icons.groups_rounded, size: widget.size, color: widget.color);
    return ExcludeSemantics(
      child: CustomPaint(size: Size.square(widget.size), painter: _ShapePainter(shape.box, shape.path, widget.color)),
    );
  }
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter(this.box, this.path, this.color);

  final Rect box;
  final Path path;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / box.longestSide;
    canvas
      ..translate((size.width - box.width * scale) / 2, (size.height - box.height * scale) / 2)
      ..scale(scale)
      ..translate(-box.left, -box.top)
      ..drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ShapePainter old) => old.path != path || old.color != color;
}

import 'package:material_ui/material_ui.dart';

import '../models/chat_price_check.dart';
import '../models/chat_price_trend.dart';
import 'chat_scope.dart';

/// Hidden on failure
class ChatPriceTrendLine extends StatefulWidget {
  const ChatPriceTrendLine({super.key, required this.id, this.style, this.prefix = ''});

  final int id;
  final TextStyle? style;
  final String prefix;

  @override
  State<ChatPriceTrendLine> createState() => _ChatPriceTrendLineState();
}

class _ChatPriceTrendLineState extends State<ChatPriceTrendLine> {
  bool _loading = true;
  ChatPriceTrend? _trend;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final trend = await ChatScope.read(context).previews.priceTrend(widget.id, () => mounted);
    if (mounted) {
      setState(() {
        _trend = trend;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: 4, left: 2),
        child: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(width: 80, child: LinearProgressIndicator(minHeight: 2)),
        ),
      );
    }
    final trend = _trend;
    if (trend == null) return const SizedBox.shrink();
    final style = widget.style ?? DefaultTextStyle.of(context).style;
    final text = widget.id == ChatPriceCheck.pointsId ? '${trend.changeText} - ${trend.averageText}' : trend.changeText;
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: CustomPaint(
              size: const Size(48, 14),
              painter: _Sparkline(trend.prices, style.color ?? Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(child: Text('${widget.prefix}$text', style: style)),
        ],
      ),
    );
  }
}

class _Sparkline extends CustomPainter {
  _Sparkline(this.prices, this.color);

  final List<int> prices;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final low = prices.reduce((a, b) => a < b ? a : b);
    final high = prices.reduce((a, b) => a > b ? a : b);
    final range = high == low ? 1 : high - low;
    final path = Path();
    for (final (i, price) in prices.indexed) {
      final x = size.width * i / (prices.length - 1);
      final y = size.height - 1 - (size.height - 2) * (price - low) / range;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_Sparkline old) => old.color != color || !identical(old.prices, prices);
}

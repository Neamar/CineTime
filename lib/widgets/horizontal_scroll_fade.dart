import 'package:flutter/widgets.dart';

/// Fades the edges of a horizontal scrollable into [backgroundColor].
class HorizontalScrollFade extends StatefulWidget {
  const HorizontalScrollFade({
    super.key,
    required this.child,
    required this.backgroundColor,
    this.fadeWidth = 16,
    this.duration = const Duration(milliseconds: 150),
  }) : assert(fadeWidth >= 0 && fadeWidth < double.infinity);

  final Widget child;
  final Color backgroundColor;
  final double fadeWidth;
  final Duration duration;

  @override
  State<HorizontalScrollFade> createState() => _HorizontalScrollFadeState();
}

class _HorizontalScrollFadeState extends State<HorizontalScrollFade> {
  bool _showLeft = false;
  bool _showRight = false;

  bool _updateEdges(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.horizontal) return false;

    const tolerance = 0.5;
    final canScroll = metrics.maxScrollExtent > metrics.minScrollExtent;
    final before = canScroll && metrics.extentBefore > tolerance;
    final after = canScroll && metrics.extentAfter > tolerance;
    final forwardIsRight = metrics.axisDirection == AxisDirection.right;
    final left = forwardIsRight ? before : after;
    final right = forwardIsRight ? after : before;

    if (left != _showLeft || right != _showRight) {
      setState(() {
        _showLeft = left;
        _showRight = right;
      });
    }
    return false;
  }

  Widget _edge({required bool left, required bool visible}) {
    final color = widget.backgroundColor;
    final transparent = color.withValues(alpha: 0);

    return Flexible(
      child: AnimatedContainer(
        width: widget.fadeWidth,
        duration: widget.duration,
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: left ? Alignment.centerLeft : Alignment.centerRight,
            end: left ? Alignment.centerRight : Alignment.centerLeft,
            colors: [visible ? color : transparent, transparent],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _updateEdges(n.metrics, n.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _updateEdges(n.metrics, n.depth),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: Row(
                  // The children correspond to physical left and right edges.
                  textDirection: TextDirection.ltr,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _edge(left: true, visible: _showLeft),
                    _edge(left: false, visible: _showRight),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

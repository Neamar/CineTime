import 'package:flutter/material.dart';

/// Widget that ensures its parent is at least as big as [minSizeWidget],
/// while showing the [child].
class MinSizeBy extends StatelessWidget {
  const new({
    super.key,
    required this.minSizeWidget,
    required this.child,
    this.alignment = AlignmentDirectional.topStart,
  });

  /// The widget whose size is used as the minimum size constraint for the parent.
  final Widget minSizeWidget;

  final Widget child;

  /// How to align [child] and [minSizeWidget] within the stack.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: alignment,
      children: [
        // Hidden widget that sizes parent
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: minSizeWidget,
        ),

        // Content
        child,
      ],
    );
  }
}


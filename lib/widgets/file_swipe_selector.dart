import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

/// Slides a file row with a finger and springs it back on release. Mouse
/// gestures remain available to the surrounding desktop drag-and-drop widget.
class FileSwipeSelector extends StatefulWidget {
  const FileSwipeSelector({
    super.key,
    required this.child,
    required this.onSwipe,
  });

  final Widget child;
  final VoidCallback onSwipe;

  @override
  State<FileSwipeSelector> createState() => _FileSwipeSelectorState();
}

class _FileSwipeSelectorState extends State<FileSwipeSelector> {
  static const _selectionDistance = 40.0;
  static const _maxVisibleSlide = 44.0;
  static const _returnDuration = Duration(milliseconds: 190);

  double _startX = 0;
  double _distance = 0;
  bool _dragging = false;

  void _finish({required bool select}) {
    final shouldSelect = select && _distance.abs() >= _selectionDistance;
    setState(() {
      _dragging = false;
      _distance = 0;
    });
    if (shouldSelect) widget.onSwipe();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final duration = _dragging ? Duration.zero : _returnDuration;
        final slide = _distance.clamp(-_maxVisibleSlide, _maxVisibleSlide);
        final width = constraints.maxWidth;
        return GestureDetector(
          supportedDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
          },
          onHorizontalDragDown: (details) =>
              _startX = details.globalPosition.dx,
          onHorizontalDragStart: (details) => setState(() {
            _dragging = true;
            _distance = details.globalPosition.dx - _startX;
          }),
          onHorizontalDragUpdate: (details) =>
              setState(() => _distance = details.globalPosition.dx - _startX),
          onHorizontalDragEnd: (_) => _finish(select: true),
          onHorizontalDragCancel: () => _finish(select: false),
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            color: Theme.of(
              context,
            ).colorScheme.primary.withAlpha(_distance.abs() > 0 ? 28 : 0),
            child: AnimatedSlide(
              duration: duration,
              curve: Curves.easeOutBack,
              offset: Offset(
                width.isFinite && width > 0 ? slide / width : 0,
                0,
              ),
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}

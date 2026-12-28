import 'package:material_ui/material_ui.dart';

/// Optional deliberate horizontal swipe; never changes tabs while a note is
/// dirty/saving, the keyboard is open, or an editable control has focus.
/// Only the incoming child animates, so stateful editors are not double-mounted.
class TabMotion extends StatefulWidget {
  const TabMotion({
    required this.index,
    required this.count,
    required this.onSelect,
    required this.swipeEnabled,
    required this.transitionEnabled,
    required this.locked,
    required this.child,
    super.key,
  });
  final int index;
  final int count;
  final ValueChanged<int> onSelect;
  final bool swipeEnabled;
  final bool transitionEnabled;
  final bool locked;
  final Widget child;

  @override
  State<TabMotion> createState() => _TabMotionState();
}

class _TabMotionState extends State<TabMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade;
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant TabMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index &&
        widget.transitionEnabled &&
        !MediaQuery.disableAnimationsOf(context)) {
      _fade.forward(from: 0.35);
    } else if (!widget.transitionEnabled) {
      _fade.value = 1;
    }
  }

  bool get _canSwipe {
    if (!widget.swipeEnabled ||
        widget.locked ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return false;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<EditableText>() == null &&
        focused?.widget is! EditableText;
  }

  @override
  Widget build(BuildContext context) {
    final noMotion = MediaQuery.disableAnimationsOf(context);
    final animation = widget.transitionEnabled && !noMotion
        ? _fade
        : const AlwaysStoppedAnimation<double>(1);
    final enabled = _canSwipe;
    // Keep wrappers mounted when a keyboard/dirty editor disables swiping.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: enabled ? (_) => _drag = 0 : null,
      onHorizontalDragUpdate:
          enabled ? (details) => _drag += details.primaryDelta ?? 0 : null,
      onHorizontalDragCancel: enabled ? () => _drag = 0 : null,
      onHorizontalDragEnd: enabled
          ? (details) {
              final delta = _drag;
              _drag = 0;
              if (!_canSwipe || delta.abs() < 70) {
                return;
              }
              final velocity = details.primaryVelocity ?? 0;
              if (velocity.abs() > 60 && velocity.sign != delta.sign) {
                return;
              }
              final next = widget.index + (delta < 0 ? 1 : -1);
              if (next >= 0 && next < widget.count) {
                widget.onSelect(next);
              }
            }
          : null,
      child: FadeTransition(opacity: animation, child: widget.child),
    );
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }
}

import 'package:flutter/material.dart';

class SydexMotion {
  static const quick = Duration(milliseconds: 110);
  static const standard = Duration(milliseconds: 180);
  static const navigation = Duration(milliseconds: 260);
  static const emphasis = Duration(milliseconds: 360);

  static const curve = Curves.easeOutCubic;
  static const emphasizedCurve = Curves.easeInOutCubic;
}

class SydexFadeSlide extends StatelessWidget {
  const SydexFadeSlide({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = const Offset(0, .025),
  });

  final Widget child;
  final Duration delay;
  final Offset offset;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(
      begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0,
      end: 1,
    ),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SydexMotion.navigation + delay,
    curve: SydexMotion.curve,
    builder: (context, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(
          offset.dx * (1 - value) * 120,
          offset.dy * (1 - value) * 120,
        ),
        child: child,
      ),
    ),
    child: child,
  );
}

class SydexPressable extends StatefulWidget {
  const SydexPressable({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius = BorderRadius.zero,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;

  @override
  State<SydexPressable> createState() => _SydexPressableState();
}

class _SydexPressableState extends State<SydexPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _pressed && !MediaQuery.disableAnimationsOf(context) ? .985 : 1,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SydexMotion.quick,
    curve: SydexMotion.curve,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: widget.borderRadius,
        onTap: widget.onTap,
        onTapDown: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = true),
        onTapCancel: widget.onTap == null
            ? null
            : () => setState(() => _pressed = false),
        onTapUp: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = false),
        child: ClipRRect(
          borderRadius: widget.borderRadius,
          child: widget.child,
        ),
      ),
    ),
  );
}

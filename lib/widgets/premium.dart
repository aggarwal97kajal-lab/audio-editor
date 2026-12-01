import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Soft, slowly drifting colour glows behind the UI (cheap: three radial gradients, no blur filter).
class Aurora extends StatefulWidget {
  final List<Color> colors;
  final bool animate;
  const Aurora({
    super.key,
    this.colors = const [Color(0x66FF4A6E), Color(0x557B5CFF), Color(0x302EE6F0)],
    this.animate = true,
  });
  @override
  State<Aurora> createState() => _AuroraState();
}

class _AuroraState extends State<Aurora> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 24));

  @override
  void initState() {
    super.initState();
    if (widget.animate) c.repeat();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) => CustomPaint(painter: _AuroraPainter(c.value, widget.colors), size: Size.infinite),
        ),
      );
}

class _AuroraPainter extends CustomPainter {
  final double t;
  final List<Color> colors;
  _AuroraPainter(this.t, this.colors);

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = C.bg);
    const base = [Offset(0.85, 0.05), Offset(0.05, 0.45), Offset(0.8, 0.85)];
    for (int i = 0; i < colors.length && i < base.length; i++) {
      final a = (t + i / 3) * 2 * math.pi;
      final c = Offset(
        s.width * (base[i].dx + 0.12 * math.sin(a)),
        s.height * (base[i].dy + 0.06 * math.cos(a * 1.3)),
      );
      final r = s.width * (0.75 + 0.08 * math.sin(a * 0.7));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [colors[i], colors[i].withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter o) => o.t != t;
}

/// Scaffold with the aurora behind everything and a transparent app bar.
class AuroraScaffold extends StatelessWidget {
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final List<Color>? colors;
  const AuroraScaffold({super.key, this.appBar, required this.body, this.bottomNavigationBar, this.colors});

  @override
  Widget build(BuildContext context) {
    final top = appBar == null ? 0.0 : MediaQuery.of(context).padding.top + appBar!.preferredSize.height;
    return Scaffold(
      backgroundColor: C.bg,
      extendBodyBehindAppBar: true,
      appBar: appBar,
      bottomNavigationBar: bottomNavigationBar,
      body: Stack(children: [
        Positioned.fill(child: colors == null ? const Aurora() : Aurora(colors: colors!)),
        Positioned.fill(top: top, child: body),
      ]),
    );
  }
}

BoxDecoration glassDecoration({double radius = 20, Color? tint, Color? borderColor, bool glow = false}) => BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: tint == null
            ? [Colors.white.withValues(alpha: 0.09), Colors.white.withValues(alpha: 0.03)]
            : [tint.withValues(alpha: 0.22), tint.withValues(alpha: 0.06)],
      ),
      border: Border.all(color: borderColor ?? Colors.white.withValues(alpha: 0.10)),
      boxShadow: [
        BoxShadow(color: Colors.black.withValues(alpha: 0.22), blurRadius: 24, offset: const Offset(0, 10)),
        if (glow && tint != null) BoxShadow(color: tint.withValues(alpha: 0.30), blurRadius: 24),
      ],
    );

/// Frosted card with a thin highlight on its top edge.
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint, borderColor;
  final bool glow;
  const Glass(
      {super.key, required this.child, this.radius = 20, this.padding = EdgeInsets.zero, this.tint, this.borderColor, this.glow = false});
  @override
  Widget build(BuildContext context) => Container(
        decoration: glassDecoration(radius: radius, tint: tint, borderColor: borderColor, glow: glow),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [Colors.white.withValues(alpha: 0.06), Colors.white.withValues(alpha: 0)],
          ),
        ),
        padding: padding,
        child: child,
      );
}

/// Text painted with the brand gradient.
class GradientText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Gradient gradient;
  const GradientText(this.text,
      {super.key,
      required this.style,
      this.gradient = const LinearGradient(colors: [Color(0xFFFF8A5B), Color(0xFFFF4A6E), Color(0xFFC86BFF)])});
  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => gradient.createShader(Rect.fromLTWH(0, 0, r.width, r.height)),
        child: Text(text, style: style),
      );
}

/// Shrinks slightly with a spring while pressed.
class PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  const PressScale({super.key, required this.child, required this.onTap, this.scale = 0.95});
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => setState(() => down = true),
        onTapCancel: () => setState(() => down = false),
        onTapUp: (_) => setState(() => down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: down ? widget.scale : 1,
          duration: Duration(milliseconds: down ? 90 : 260),
          curve: down ? Curves.easeOut : Curves.elasticOut,
          child: widget.child,
        ),
      );
}

/// Gradient square with an icon and a soft coloured glow.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final List<Color> colors;
  final double size;
  const IconBadge(this.icon, this.colors, {super.key, this.size = 44});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.32),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          boxShadow: [BoxShadow(color: colors.first.withValues(alpha: 0.40), blurRadius: 16, offset: const Offset(0, 6))],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.32),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [Colors.white.withValues(alpha: 0.30), Colors.white.withValues(alpha: 0)],
          ),
        ),
        child: Icon(icon, color: Colors.white, size: size * 0.5),
      );
}

/// A light streak that slides across its child every few seconds.
class Shine extends StatefulWidget {
  final Widget child;
  final BorderRadius radius;
  const Shine({super.key, required this.child, required this.radius});
  @override
  State<Shine> createState() => _ShineState();
}

class _ShineState extends State<Shine> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: widget.radius,
        child: Stack(children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: c,
                builder: (_, __) {
                  final p = Curves.easeInOut.transform((c.value / 0.45).clamp(0.0, 1.0));
                  return FractionalTranslation(
                    translation: Offset(-1.2 + 2.6 * p, 0),
                    child: Transform(
                      transform: Matrix4.skewX(-0.35),
                      child: FractionallySizedBox(
                        widthFactor: 0.25,
                        alignment: Alignment.centerLeft,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.28),
                              Colors.white.withValues(alpha: 0),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ]),
      );
}

/// Round glass icon button.
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  const GlassIconButton(this.icon, {super.key, this.onTap, this.size = 42});
  @override
  Widget build(BuildContext context) => PressScale(
        onTap: onTap,
        scale: 0.9,
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: Glass(
            radius: size * 0.34,
            child: SizedBox(width: size, height: size, child: Icon(icon, size: size * 0.5)),
          ),
        ),
      );
}

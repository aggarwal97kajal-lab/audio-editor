import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/theme.dart';
import '../widgets/common.dart';

Future<File> _flag() async => File('${(await getApplicationDocumentsDirectory()).path}/.intro_done');
Future<bool> introSeen() async => (await _flag()).existsSync();
Future<void> markIntroSeen() async => (await _flag()).writeAsString('1');

Route<T> fadeRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 550),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(c), child: child),
        );
      },
    );

/// Waveform logo in a glass tile. [t] 0..1 springs the bars in; [sweep] 0..1 moves a light streak across.
class LogoMark extends StatelessWidget {
  final double t, sweep;
  final double size;
  const LogoMark({super.key, this.t = 1, this.sweep = -1, this.size = 132});
  @override
  Widget build(BuildContext context) {
    const hs = [0.35, 0.6, 0.95, 0.7, 0.45];
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.29),
      child: Container(
        width: size,
        height: size,
        decoration: glassDecoration(radius: size * 0.29),
        child: Stack(children: [
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(hs.length, (i) {
                final local = Curves.elasticOut.transform(((t * 1.5) - i * 0.12).clamp(0.0, 1.0));
                return Container(
                  margin: EdgeInsets.symmetric(horizontal: size * 0.028),
                  width: size * 0.088,
                  height: math.max(2.0, size * 0.6 * hs[i] * local),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(size * 0.05),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFFFB0A0), Color(0xFFFF4A6E), Color(0xFFD94BB0)],
                    ),
                    boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.6 * local.clamp(0.0, 1.0)), blurRadius: 16)],
                  ),
                );
              }),
            ),
          ),
          if (sweep >= 0 && sweep <= 1)
            Positioned.fill(
              child: FractionalTranslation(
                translation: Offset(-1 + 2.2 * sweep, 0),
                child: Transform(
                  transform: Matrix4.skewX(-0.35),
                  child: FractionallySizedBox(
                    widthFactor: 0.32,
                    alignment: Alignment.centerLeft,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          Colors.white.withValues(alpha: 0),
                          Colors.white.withValues(alpha: 0.4),
                          Colors.white.withValues(alpha: 0),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _ParticlesPainter extends CustomPainter {
  final double t;
  _ParticlesPainter(this.t);
  static final _r = math.Random(11);
  static final _p = List.generate(34, (_) => (_r.nextDouble(), _r.nextDouble(), 0.8 + _r.nextDouble() * 2.4, _r.nextDouble()));
  @override
  void paint(Canvas canvas, Size s) {
    for (final (x, y, size, ph) in _p) {
      final yy = (y - t * 0.25 * (0.5 + ph)) % 1.0;
      final a = (0.25 + 0.6 * (0.5 + 0.5 * math.sin(t * 6 + ph * 10))) * math.min(1.0, t * 3);
      canvas.drawCircle(
        Offset(x * s.width, yy * s.height),
        size,
        Paint()..color = Color.lerp(const Color(0xFFFF8A9A), const Color(0xFFFFD0B0), ph)!.withValues(alpha: a.clamp(0.0, 1.0)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlesPainter o) => o.t != t;
}

class _OrbitPainter extends CustomPainter {
  final double t, appear;
  _OrbitPainter(this.t, this.appear);
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    for (final (r, a) in [(s.width * 0.36, 0.22), (s.width * 0.48, 0.10)]) {
      canvas.drawCircle(
          c,
          r * (0.85 + 0.15 * appear),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = const Color(0xFFFF7A8A).withValues(alpha: a * appear));
    }
    final r = s.width * 0.48 * (0.85 + 0.15 * appear);
    final rect = Rect.fromCircle(center: c, radius: r);
    final start = t * 2 * math.pi * 1.4;
    canvas.drawArc(
      rect,
      start,
      math.pi * 0.5,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          transform: GradientRotation(start),
          endAngle: math.pi * 0.5,
          colors: [const Color(0x00FF4A6E), const Color(0xFFFF4A6E).withValues(alpha: appear)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter o) => true;
}

class SplashScreen extends StatefulWidget {
  final Widget Function() home;
  const SplashScreen({super.key, required this.home});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final seen = introSeen();
    await c.forward();
    final s = await seen;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(fadeRoute(s ? widget.home() : IntroScreen(home: widget.home)));
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Audio Studio';
    return Scaffold(
      backgroundColor: C.bg,
      body: Stack(children: [
        const Positioned.fill(child: Aurora(colors: [Color(0x55FF4A6E), Color(0x507B5CFF), Color(0x302EE6F0)])),
        Positioned.fill(
          child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(painter: _ParticlesPainter(c.value))),
        ),
        AnimatedBuilder(
          animation: c,
          builder: (_, __) {
            final t = c.value;
            final appear = Curves.easeOutCubic.transform((t / 0.4).clamp(0.0, 1.0));
            final sweep = (t - 0.42) / 0.3;
            final tag = Curves.easeOut.transform(((t - 0.78) / 0.2).clamp(0.0, 1.0));
            return Column(children: [
              const Spacer(flex: 5),
              SizedBox(
                width: 320,
                height: 320,
                child: Stack(alignment: Alignment.center, children: [
                  Container(
                    width: 220,
                    height: 220,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [C.accent.withValues(alpha: 0.45 * appear), C.accent.withValues(alpha: 0)]),
                    ),
                  ),
                  CustomPaint(size: const Size(320, 320), painter: _OrbitPainter(t, appear)),
                  Transform.scale(scale: 0.8 + 0.2 * appear, child: LogoMark(t: t, sweep: sweep, size: 160)),
                ]),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(title.length, (i) {
                  final v = Curves.easeOut.transform(((t - 0.5 - i * 0.022) / 0.15).clamp(0.0, 1.0));
                  final ch = title[i];
                  const style = TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: -1, color: Colors.white);
                  return Opacity(
                    opacity: v,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - v)),
                      child: i >= 6 ? GradientText(ch, style: style) : Text(ch, style: style),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 10),
              Opacity(
                opacity: tag,
                child: const Text('Cut  ·  Mix  ·  Clean your sound',
                    style: TextStyle(color: C.muted, fontSize: 15, letterSpacing: 0.4)),
              ),
              const Spacer(flex: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(3, (i) {
                  final v = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 2 - i * 0.9);
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Color.lerp(Colors.white24, C.accent, v)),
                  );
                }),
              ),
              const SizedBox(height: 60),
            ]);
          },
        ),
      ]),
    );
  }
}

class IntroScreen extends StatefulWidget {
  final Widget Function() home;
  final bool replay;
  const IntroScreen({super.key, required this.home, this.replay = false});
  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with TickerProviderStateMixin {
  final pc = PageController();
  int page = 0;
  late final AnimationController loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))..repeat();
  late final AnimationController story = AnimationController(vsync: this, duration: const Duration(seconds: 7));

  static const pages = [
    ('Bring in', 'any sound.', 'Songs, voice notes, even videos. We pull the audio out for you.',
        [Color(0x552EE6F0), Color(0x557B5CFF), Color(0x22FF4A6E)]),
    ('Split it. Move it.', 'Anywhere.', 'Tap a clip, cut at the playhead and drag the piece onto any track.',
        [Color(0x55FF9A4D), Color(0x50FF4A6E), Color(0x307B5CFF)]),
    ('Export in', 'full quality.', 'MP3, WAV, M4A or FLAC. Everything stays on your phone. No ads, no watermark.',
        [Color(0x55D94BB0), Color(0x557B5CFF), Color(0x30FF4A6E)]),
  ];

  @override
  void initState() {
    super.initState();
    story.addStatusListener((s) {
      if (s == AnimationStatus.completed && page < pages.length - 1) _next();
    });
    story.forward();
  }

  @override
  void dispose() {
    loop.dispose();
    story.dispose();
    pc.dispose();
    super.dispose();
  }

  void _next() => pc.nextPage(duration: const Duration(milliseconds: 520), curve: Curves.easeOutCubic);

  Future<void> _finish() async {
    HapticFeedback.mediumImpact();
    await markIntroSeen();
    if (!mounted) return;
    if (widget.replay) {
      Navigator.pop(context);
    } else {
      Navigator.of(context).pushReplacement(fadeRoute(widget.home()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = page == pages.length - 1;
    return Scaffold(
      backgroundColor: C.bg,
      body: Stack(children: [
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 700),
            child: Aurora(key: ValueKey(page), colors: pages[page].$4),
          ),
        ),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 0),
              child: AnimatedBuilder(
                animation: story,
                builder: (_, __) => Row(
                  children: List.generate(pages.length, (i) {
                    final v = i < page ? 1.0 : (i == page ? story.value : 0.0);
                    return Expanded(
                      child: Container(
                        height: 3,
                        margin: EdgeInsets.only(right: i < pages.length - 1 ? 6 : 0),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(2)),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: v,
                          child: Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2))),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 22, 0),
              child: Row(children: [
                Text('0${page + 1} / 0${pages.length}', style: const TextStyle(color: C.muted, fontWeight: FontWeight.w600, fontSize: 13)),
                const Spacer(),
                AnimatedOpacity(
                  opacity: last ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: PressScale(
                    onTap: last ? null : () => _finish(),
                    child: Glass(
                      radius: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: const Text('Skip', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ),
                ),
              ]),
            ),
            Expanded(
              child: PageView.builder(
                controller: pc,
                itemCount: pages.length,
                onPageChanged: (i) {
                  HapticFeedback.selectionClick();
                  setState(() => page = i);
                  story.forward(from: 0);
                },
                itemBuilder: (_, i) {
                  final (h1, h2, body, _) = pages[i];
                  return AnimatedBuilder(
                    animation: pc,
                    builder: (_, child) {
                      double off = 0;
                      if (pc.hasClients && pc.position.haveDimensions) off = (pc.page ?? 0) - i;
                      return Opacity(
                        opacity: (1 - off.abs() * 0.8).clamp(0.0, 1.0),
                        child: Transform.translate(offset: Offset(-off * 60, 0), child: child),
                      );
                    },
                    child: Column(children: [
                      Expanded(
                        child: AnimatedBuilder(
                          animation: loop,
                          builder: (_, __) => [_ill1, _ill2, _ill3][i](loop.value),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        child: SizedBox(
                          width: double.infinity,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(h1, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.05)),
                            GradientText(h2, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.15)),
                            const SizedBox(height: 12),
                            Text(body, style: const TextStyle(color: C.muted, fontSize: 15, height: 1.55)),
                          ]),
                        ),
                      ),
                    ]),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
              child: Btn(
                last ? 'Get started' : 'Continue',
                trailing: Icons.arrow_forward_rounded,
                onTap: () {
                  if (last) {
                    _finish();
                  } else {
                    _next();
                  }
                },
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  // ---------- illustrations (v = 0..1 looping) ----------
  Widget _fileCard(String name, String dur, IconData icon, List<Color> cols) => Glass(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconBadge(icon, cols, size: 36),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text(dur, style: const TextStyle(color: C.muted, fontSize: 11)),
          ]),
        ]),
      );

  Widget _ill1(double v) {
    final a = v * 2 * math.pi;
    final breathe = 1 + 0.04 * math.sin(a * 2);
    return LayoutBuilder(builder: (_, box) {
      final cx = box.maxWidth / 2, cy = box.maxHeight / 2;
      Widget float(double x, double y, double rot, double ph, Widget w) => Positioned(
            left: cx + x,
            top: cy + y + 8 * math.sin(a + ph),
            child: Transform.rotate(angle: rot + 0.03 * math.sin(a + ph), child: w),
          );
      return Stack(clipBehavior: Clip.none, children: [
        for (final r in [300.0, 220.0])
          Positioned(
            left: cx - r / 2,
            top: cy - r / 2,
            child: Container(
              width: r,
              height: r,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: r > 250 ? 0.07 : 0.12))),
            ),
          ),
        Positioned(
          left: cx - 75,
          top: cy - 75,
          child: Transform.scale(
            scale: breathe,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  center: Alignment(-0.3, -0.4),
                  colors: [Color(0xFF7FF5FF), Color(0xFF16A8C8), Color(0xFF0B3D66)],
                  stops: [0, 0.45, 1],
                ),
                boxShadow: [BoxShadow(color: const Color(0xFF2EE6F0).withValues(alpha: 0.55), blurRadius: 60)],
              ),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(13, (i) {
                    final h = 6 + 30 * (0.5 + 0.5 * math.sin(a * 3 + i * 0.8)) * (1 - (i - 6).abs() / 8);
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      width: 3,
                      height: h,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(2)),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
        float(-150, -120, -0.1, 0, _fileCard('Song.mp3', '4:28', Icons.music_note_rounded, const [Color(0xFFFF8A5B), Color(0xFFFF4A6E)])),
        float(15, -40, 0.08, 2, _fileCard('Video.mp4', '1:12', Icons.play_arrow_rounded, const [Color(0xFFC86BFF), C.violet2])),
        float(-120, 70, 0.05, 4, _fileCard('Voice.m4a', '0:45', Icons.mic_rounded, const [Color(0xFF4BE38A), Color(0xFF16A876)])),
      ]);
    });
  }

  Widget _ill2(double v) {
    // 0-.25 playhead slides | .27 cut | .38-.7 piece lifts & moves | .7-.9 drops with a bounce | hold
    final ph = Curves.easeInOut.transform((v / 0.25).clamp(0.0, 1.0));
    final cut = v > 0.27;
    final flash = (v > 0.2 && v < 0.4) ? (1 - ((v - 0.27) / 0.08).abs()).clamp(0.0, 1.0) : 0.0;
    final mv = Curves.easeInOutCubic.transform(((v - 0.38) / 0.32).clamp(0.0, 1.0));
    final drop = v > 0.7 ? Curves.elasticOut.transform(((v - 0.7) / 0.2).clamp(0.0, 1.0)) : 0.0;
    final lift = v > 0.38 && v < 0.72 ? 1.0 : (v >= 0.72 ? (1 - drop).clamp(0.0, 1.0) : 0.0);
    const w = 300.0, h = 270.0;
    final playX = 40 + 100 * ph;
    Widget clip(double x, double y, double width, List<Color> cols, {double lift = 0}) => Positioned(
          left: x,
          top: y,
          child: Transform.rotate(
            angle: -0.04 * lift,
            child: Transform.scale(
              scale: 1 + 0.07 * lift,
              child: Container(
                width: width,
                height: 54,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: cols),
                  boxShadow: [
                    if (lift > 0.05) BoxShadow(color: Colors.black.withValues(alpha: 0.5 * lift), blurRadius: 24, offset: const Offset(0, 14)),
                    if (lift > 0.05) BoxShadow(color: cols.first.withValues(alpha: 0.45 * lift), blurRadius: 24),
                  ],
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.center,
                    colors: [Colors.white.withValues(alpha: 0.3), Colors.white.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        );
    const red = [Color(0xFFFF8A7E), Color(0xFFD9405A)];
    const orange = [Color(0xFFFFB067), Color(0xFFE8743B)];
    return Center(
      child: Glass(
        radius: 30,
        child: SizedBox(
          width: w,
          height: h,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: Stack(children: [
              Positioned(left: 0, right: 0, top: 50, height: 70, child: Container(color: Colors.white.withValues(alpha: 0.03))),
              Positioned(left: 0, right: 0, top: 134, height: 70, child: Container(color: Colors.white.withValues(alpha: 0.02))),
              if (!cut) clip(16, 58, 248, red),
              if (cut) clip(16, 58, 124, red),
              if (cut && mv > 0)
                Positioned(
                  left: 144,
                  top: 58,
                  child: Container(
                    width: 120,
                    height: 54,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.25 * mv), width: 1.5),
                    ),
                  ),
                ),
              if (cut) clip(144 + 26 * mv, 58 + 84 * mv - 6 * lift, 120, mv > 0 ? orange : red, lift: lift),
              Positioned(
                left: playX - 1,
                top: 18,
                bottom: 0,
                child: Container(
                  width: 2,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.accent, Color(0x33FF4F6E)]),
                    boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.8), blurRadius: 12)],
                  ),
                ),
              ),
              Positioned(
                left: playX - 11,
                top: 8,
                child: Transform.scale(
                  scale: 1 + 0.5 * flash,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: C.accent,
                      boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.8), blurRadius: 14 + 20 * flash)],
                    ),
                    child: const Icon(Icons.content_cut_rounded, size: 12, color: Colors.white),
                  ),
                ),
              ),
              if (flash > 0)
                Positioned(
                  left: playX - 30,
                  top: 50,
                  child: Container(
                    width: 60,
                    height: 70,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(colors: [Colors.white.withValues(alpha: 0.7 * flash), Colors.white.withValues(alpha: 0)]),
                    ),
                  ),
                ),
              if (mv > 0 && v < 0.95)
                Positioned(
                  left: 196 + 26 * mv,
                  top: 76 + 84 * mv,
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.85),
                      boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.15), spreadRadius: 10)],
                    ),
                  ),
                ),
              if (mv > 0.2)
                Positioned(
                  left: 120 + 26 * mv,
                  top: 214,
                  child: Opacity(
                    opacity: ((mv - 0.2) / 0.3).clamp(0.0, 1.0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9)),
                      child: Text('Track 2 · 0:0${(2.6 + mv).toStringAsFixed(2)}',
                          style: const TextStyle(color: C.bg, fontWeight: FontWeight.w800, fontSize: 12)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _ill3(double v) {
    final p = Curves.easeInOut.transform((v / 0.65).clamp(0.0, 1.0));
    final done = v > 0.68;
    final pop = done ? Curves.elasticOut.transform(((v - 0.68) / 0.25).clamp(0.0, 1.0)) : 0.0;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 200,
          height: 200,
          child: Stack(alignment: Alignment.center, children: [
            CustomPaint(size: const Size(200, 200), painter: _MiniRing(p)),
            Container(
              width: 116,
              height: 116,
              decoration: glassDecoration(radius: 58),
              alignment: Alignment.center,
              child: done
                  ? Transform.scale(
                      scale: pop,
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: C.accentGrad,
                          boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.6), blurRadius: 20)],
                        ),
                        child: const Icon(Icons.check_rounded, color: Colors.white, size: 34),
                      ),
                    )
                  : Text('${(p * 100).round()}%', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (t, i) in [('MP3', 0), ('WAV', 1), ('FLAC', 2)])
            Transform.translate(
              offset: Offset(0, 6 * math.sin(v * 2 * math.pi + i)),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 5),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: i == 0 ? BoxDecoration(gradient: C.accentGrad, borderRadius: BorderRadius.circular(14)) : glassDecoration(radius: 14),
                child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ),
            ),
        ]),
      ]),
    );
  }
}

class _MiniRing extends CustomPainter {
  final double p;
  _MiniRing(this.p);
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.width / 2 - 12;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..color = Colors.white.withValues(alpha: 0.08));
    final shader = const SweepGradient(
      transform: GradientRotation(-math.pi / 2),
      colors: [Color(0xFFFF8A5B), Color(0xFFFF4A6E), Color(0xFFD94BB0), Color(0xFFFF8A5B)],
    ).createShader(rect);
    final sweep = 2 * math.pi * p.clamp(0.001, 1.0);
    canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round
          ..shader = shader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..strokeCap = StrokeCap.round
          ..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _MiniRing o) => o.p != p;
}

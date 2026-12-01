import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../core/theme.dart';
import '../widgets/common.dart';

Future<File> _flag() async => File('${(await getApplicationDocumentsDirectory()).path}/.intro_done');
Future<bool> introSeen() async => (await _flag()).existsSync();
Future<void> markIntroSeen() async => (await _flag()).writeAsString('1');

Route<T> fadeRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 450),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: child,
      ),
    );

/// Full-screen navy gradient used behind the main screens.
class GradientBg extends StatelessWidget {
  final Widget child;
  final Color glow;
  const GradientBg({super.key, required this.child, this.glow = const Color(0xFF2A1E66)});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(gradient: C.bgGrad),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.6, 1.0),
              radius: 1.1,
              colors: [glow.withValues(alpha: 0.9), glow.withValues(alpha: 0)],
            ),
          ),
          child: child,
        ),
      );
}

/// Waveform logo: five glowing bars. [t] 0..1 animates them in.
class LogoMark extends StatelessWidget {
  final double t;
  final double size;
  const LogoMark({super.key, this.t = 1, this.size = 132});
  @override
  Widget build(BuildContext context) {
    const hs = [0.35, 0.6, 0.95, 0.7, 0.45];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.27),
        gradient: const LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1A2050), Color(0xFF0B1030)]),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, 18))],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(hs.length, (i) {
          final local = Curves.easeOutBack.transform(((t * 1.6) - i * 0.15).clamp(0.0, 1.0));
          return Container(
            margin: EdgeInsets.symmetric(horizontal: size * 0.026),
            width: size * 0.09,
            height: math.max(2.0, size * 0.6 * hs[i] * local),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(size * 0.05),
              gradient: const LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF8A8D), C.accent2]),
              boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.55 * local.clamp(0.0, 1.0)), blurRadius: 14)],
            ),
          );
        }),
      ),
    );
  }
}

class SplashScreen extends StatefulWidget {
  final Widget Function() home;
  const SplashScreen({super.key, required this.home});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700));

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
    return Scaffold(
      body: GradientBg(
        glow: const Color(0x33FF5A5F),
        child: AnimatedBuilder(
          animation: c,
          builder: (_, __) {
            final t = c.value;
            final text = Curves.easeOut.transform(((t - 0.45) / 0.4).clamp(0.0, 1.0));
            final ring = Curves.easeOut.transform(((t - 0.3) / 0.7).clamp(0.0, 1.0));
            return Column(children: [
              const Spacer(),
              SizedBox(
                width: 260,
                height: 260,
                child: Stack(alignment: Alignment.center, children: [
                  for (final k in [0, 1])
                    Container(
                      width: 170 + (60 + k * 50) * ring,
                      height: 170 + (60 + k * 50) * ring,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: C.accent.withValues(alpha: (k == 0 ? 0.22 : 0.1) * ring), width: 2),
                      ),
                    ),
                  LogoMark(t: t),
                ]),
              ),
              const SizedBox(height: 20),
              Opacity(
                opacity: text,
                child: Transform.translate(
                  offset: Offset(0, 16 * (1 - text)),
                  child: const Column(children: [
                    Text.rich(TextSpan(children: [
                      TextSpan(text: 'Audio ', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
                      TextSpan(
                          text: 'Studio', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: C.accent)),
                    ])),
                    SizedBox(height: 8),
                    Text('Cut · Mix · Clean your sound', style: TextStyle(color: C.muted, fontSize: 15)),
                  ]),
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(120, 0, 120, 70),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: t,
                    minHeight: 4,
                    color: C.accent,
                    backgroundColor: Colors.white.withValues(alpha: 0.1),
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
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

class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  final pc = PageController();
  int page = 0;
  late final AnimationController loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))
    ..repeat();

  static const pages = [
    ('STEP 1 OF 3', 'Pick any audio or video', 'MP3, WAV, M4A, FLAC or even an MP4. Audio is pulled out automatically.', C.teal),
    ('STEP 2 OF 3', 'Split, then move it anywhere', 'Tap a clip, hit Split, then drag any piece left, right or onto another track.', C.amber),
    ('STEP 3 OF 3', 'Export in full quality', 'Save as MP3, WAV, M4A or FLAC. Everything stays on your phone. No ads, no watermark.', C.magenta),
  ];

  @override
  void dispose() {
    loop.dispose();
    pc.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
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
      body: GradientBg(
        child: SafeArea(
          child: Column(children: [
            SizedBox(
              height: 44,
              child: Align(
                alignment: Alignment.centerRight,
                child: AnimatedOpacity(
                  opacity: last ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: TextButton(
                    onPressed: last ? null : _finish,
                    child: const Text('Skip', style: TextStyle(color: C.muted, fontWeight: FontWeight.w600, fontSize: 15)),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: pc,
                itemCount: pages.length,
                onPageChanged: (i) => setState(() => page = i),
                itemBuilder: (_, i) {
                  final (step, title, body, col) = pages[i];
                  return Column(children: [
                    Expanded(
                      child: Center(
                        child: Container(
                          width: 300,
                          height: 300,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(40),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [col.withValues(alpha: 0.16), col.withValues(alpha: 0.02)],
                            ),
                            border: Border.all(color: col.withValues(alpha: 0.15)),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(40),
                            child: AnimatedBuilder(
                              animation: loop,
                              builder: (_, __) => [_ill1, _ill2, _ill3][i](loop.value),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 30),
                      child: Column(children: [
                        Text(step,
                            style: const TextStyle(
                                color: C.muted, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1.5)),
                        const SizedBox(height: 8),
                        Text(title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.15)),
                        const SizedBox(height: 10),
                        Text(body,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: C.muted, fontSize: 15, height: 1.5)),
                      ]),
                    ),
                  ]);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
              child: Column(children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    pages.length,
                    (i) => AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.symmetric(horizontal: 3.5),
                      width: i == page ? 26 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == page ? C.accent : Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Btn(
                  last ? 'Get started' : 'Next',
                  onTap: () {
                    if (last) {
                      _finish();
                    } else {
                      pc.nextPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
                    }
                  },
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  // ---- illustrations (v = 0..1 looping) ----
  Widget _fileCard(String name, String dur, IconData icon, Color col, {bool on = false, double opacity = 1}) => Opacity(
        opacity: opacity,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? C.accent : Colors.white.withValues(alpha: 0.08), width: on ? 1.5 : 1),
            boxShadow: on ? [BoxShadow(color: C.accent.withValues(alpha: 0.25), blurRadius: 12)] : null,
          ),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: col.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: col, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                Text(dur, style: const TextStyle(color: C.muted, fontSize: 11)),
              ]),
            ),
            if (on) const Icon(Icons.check_rounded, color: C.accent, size: 20),
          ]),
        ),
      );

  Widget _finger(double scale) => Transform.scale(
        scale: scale,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.85),
            boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.15), spreadRadius: 10)],
          ),
        ),
      );

  Widget _ill1(double v) {
    final sel = v > 0.35;
    final tap = v > 0.25 && v < 0.45 ? 0.85 : 1.0;
    return Stack(children: [
      Center(
        child: SizedBox(
          width: 232,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _fileCard('Song.mp3', '4:28', Icons.music_note_rounded, C.teal),
            _fileCard('Video.mp4', '1:12', Icons.play_arrow_rounded, C.magenta, on: sel),
            _fileCard('Voice note.m4a', '0:45', Icons.mic_rounded, C.green, opacity: 0.5),
          ]),
        ),
      ),
      Positioned(left: 200, top: 148 + (1 - math.min(1.0, v * 3)) * 60, child: _finger(tap)),
    ]);
  }

  Widget _ill2(double v) {
    // the right piece lifts from lane 1 to lane 2 and back
    final m = Curves.easeInOutCubic.transform(v < 0.5 ? (v / 0.5).clamp(0.0, 1.0) : ((1 - v) / 0.5).clamp(0.0, 1.0));
    Widget clip(double x, double y, double w, {bool sel = false, double lift = 0}) => Positioned(
          left: x,
          top: y,
          child: Transform.scale(
            scale: 1 + 0.06 * lift,
            child: Container(
              width: w,
              height: 54,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                gradient: const LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF7A7E), Color(0xFFC23E48)]),
                border: sel ? Border.all(color: Colors.white, width: 2) : null,
                boxShadow: lift > 0.1 ? [BoxShadow(color: Colors.black.withValues(alpha: 0.5 * lift), blurRadius: 20, offset: const Offset(0, 12))] : null,
              ),
            ),
          ),
        );
    return Stack(children: [
      Positioned(left: 0, right: 0, top: 70, height: 70, child: Container(color: Colors.white.withValues(alpha: 0.03))),
      Positioned(left: 0, right: 0, top: 150, height: 70, child: Container(color: Colors.white.withValues(alpha: 0.02))),
      clip(18, 78, 110, sel: true),
      Positioned(
        left: 136,
        top: 78,
        child: Container(
          width: 120,
          height: 54,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.2 * m), width: 1.5),
          ),
        ),
      ),
      Positioned(
        left: 131,
        top: 0,
        bottom: 0,
        child: Container(
          width: 2,
          decoration: BoxDecoration(color: C.accent, boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.7), blurRadius: 10)]),
        ),
      ),
      clip(136 + 20 * m, 78 + 80 * m, 120, lift: m),
      Positioned(left: 196 + 20 * m, top: 100 + 80 * m, child: _finger(1)),
      Positioned(
        left: 92,
        top: 238,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
          child: const Row(children: [
            Icon(Icons.content_cut_rounded, size: 14, color: C.bg),
            SizedBox(width: 4),
            Text('Split', style: TextStyle(color: C.bg, fontWeight: FontWeight.w800, fontSize: 12)),
          ]),
        ),
      ),
    ]);
  }

  Widget _ill3(double v) {
    final p = Curves.easeInOut.transform(v);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 214,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Text('Export', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              Spacer(),
              Text('MP3 · 320k', style: TextStyle(color: C.accent, fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Stack(children: [
                Container(height: 8, color: Colors.white.withValues(alpha: 0.1)),
                FractionallySizedBox(
                  widthFactor: p,
                  child: Container(
                      height: 8,
                      decoration: const BoxDecoration(gradient: LinearGradient(colors: [C.accent, C.magenta]))),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Text(p > 0.98 ? 'Saved ✓' : '${(p * 100).round()}% · Mixing 3 tracks',
                style: const TextStyle(color: C.muted, fontSize: 11)),
          ]),
        ),
        const SizedBox(height: 16),
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (t, on) in [('Save', true), ('Share', false), ('MP3', false)])
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: on ? C.accent : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: on ? C.accent : Colors.white.withValues(alpha: 0.1)),
              ),
              child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
        ]),
      ]),
    );
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import 'premium.dart';

export 'premium.dart';

class Label extends StatelessWidget {
  final String text;
  const Label(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10, left: 2),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 11.5, color: C.muted, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
      );
}

/// Glass card. [color] tints it.
class Box extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;
  const Box({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.color, this.onTap});
  @override
  Widget build(BuildContext context) {
    final card = Glass(radius: 20, padding: padding, tint: color, child: child);
    return onTap == null ? card : PressScale(onTap: onTap, scale: 0.97, child: card);
  }
}

/// Premium button: gradient, glossy top, moving shine, glow. [primary] false gives a glass button.
class Btn extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool primary;
  final IconData? icon;
  final IconData? trailing;
  const Btn(this.text, {super.key, this.onTap, this.primary = true, this.icon, this.trailing});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = !enabled ? C.muted : Colors.white;
    final content = Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
      Flexible(
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg, letterSpacing: 0.2)),
      ),
      if (trailing != null && enabled) ...[
        const SizedBox(width: 10),
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.22)),
          child: Icon(trailing, size: 16, color: Colors.white),
        ),
      ],
    ]);
    const r = BorderRadius.all(Radius.circular(20));
    Widget body;
    if (primary && enabled) {
      body = Container(
        height: 58,
        decoration: BoxDecoration(
          borderRadius: r,
          gradient: C.accentGrad,
          boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.42), blurRadius: 26, offset: const Offset(0, 12))],
        ),
        child: Shine(
          radius: r,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [Colors.white.withValues(alpha: 0.26), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: Center(child: content),
          ),
        ),
      );
    } else {
      body = SizedBox(
        height: 58,
        child: Glass(radius: 20, child: Center(child: content)),
      );
    }
    return PressScale(
      onTap: enabled
          ? () {
              HapticFeedback.lightImpact();
              onTap!();
            }
          : null,
      child: AnimatedOpacity(opacity: enabled ? 1 : 0.55, duration: const Duration(milliseconds: 200), child: body),
    );
  }
}

class ChoiceRow<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  const ChoiceRow(
      {super.key, required this.values, required this.selected, required this.label, required this.onChanged});
  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: values.map((v) {
          final on = v == selected;
          return PressScale(
            scale: 0.92,
            onTap: () {
              HapticFeedback.selectionClick();
              onChanged(v);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
              decoration: on
                  ? BoxDecoration(
                      gradient: C.accentGrad,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 5))],
                    )
                  : glassDecoration(radius: 14),
              child: Text(label(v),
                  style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? Colors.white : C.text)),
            ),
          );
        }).toList(),
      );
}

class SwitchRow extends StatelessWidget {
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;
  const SwitchRow(this.text, this.value, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
        Switch(
            value: value,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              onChanged(v);
            }),
      ]);
}

class SliderRow extends StatelessWidget {
  final String text;
  final String valueText;
  final double value, min, max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  const SliderRow(
      {super.key,
      required this.text,
      required this.valueText,
      required this.value,
      required this.min,
      required this.max,
      this.divisions,
      required this.onChanged});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: C.muted))),
          Text(valueText, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        ]),
        Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, divisions: divisions, onChanged: onChanged),
      ]);
}

Future<List<String>> pickAudio({bool multi = false}) async {
  final r = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: multi);
  if (r == null) return [];
  return r.files.where((f) => f.path != null).map((f) => f.path!).toList();
}

// ======================= PROGRESS (export) =======================
class _JobState {
  final progress = ValueNotifier<double>(0);
  final done = ValueNotifier<bool>(false);
}

/// Full-screen progress with a glowing ring; ends with a check and a confetti burst.
Future<FFResult> runJob(BuildContext context, String title,
    Future<FFResult> Function(void Function(double) onProgress) job,
    {String? subtitle}) async {
  final st = _JobState();
  final nav = Navigator.of(context, rootNavigator: true);
  showGeneralDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 320),
    transitionBuilder: (_, a, __, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ),
    pageBuilder: (_, __, ___) => PopScope(canPop: false, child: _ProgressView(title: title, subtitle: subtitle, st: st)),
  );
  FFResult r;
  try {
    r = await job((v) => st.progress.value = v);
  } catch (e) {
    r = FFResult(false, e.toString());
  }
  if (r.ok) {
    st.progress.value = 1;
    st.done.value = true;
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 1100));
  }
  nav.pop();
  return r;
}

class _ProgressView extends StatefulWidget {
  final String title;
  final String? subtitle;
  final _JobState st;
  const _ProgressView({required this.title, this.subtitle, required this.st});
  @override
  State<_ProgressView> createState() => _ProgressViewState();
}

class _ProgressViewState extends State<_ProgressView> with TickerProviderStateMixin {
  late final AnimationController spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  late final AnimationController burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  final sw = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    widget.st.done.addListener(() {
      if (widget.st.done.value) burst.forward();
    });
  }

  @override
  void dispose() {
    spin.dispose();
    burst.dispose();
    super.dispose();
  }

  String _eta(double p) {
    if (p < 0.03) return '';
    final total = sw.elapsedMilliseconds / p;
    final left = ((total - sw.elapsedMilliseconds) / 1000).round();
    return left <= 1 ? 'almost done' : '~$left s left';
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Stack(children: [
        const Positioned.fill(child: Aurora(colors: [Color(0x77FF4A6E), Color(0x557B5CFF), Color(0x302EE6F0)])),
        SafeArea(
          child: Column(children: [
            const Spacer(),
            AnimatedBuilder(
              animation: Listenable.merge([widget.st.progress, widget.st.done, spin, burst]),
              builder: (_, __) {
                final p = widget.st.progress.value;
                final done = widget.st.done.value;
                return SizedBox(
                  width: 260,
                  height: 260,
                  child: Stack(alignment: Alignment.center, children: [
                    CustomPaint(size: const Size(260, 260), painter: _RingPainter(p, spin.value, indeterminate: p <= 0)),
                    if (burst.value > 0) CustomPaint(size: const Size(260, 260), painter: _ConfettiPainter(burst.value)),
                    Container(
                      width: 150,
                      height: 150,
                      decoration: glassDecoration(radius: 75),
                      alignment: Alignment.center,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        transitionBuilder: (c, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.elasticOut), child: c),
                        child: done
                            ? Container(
                                key: const ValueKey('ok'),
                                width: 74,
                                height: 74,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: C.accentGrad,
                                  boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.6), blurRadius: 24)],
                                ),
                                child: const Icon(Icons.check_rounded, size: 42, color: Colors.white),
                              )
                            : Column(key: const ValueKey('p'), mainAxisSize: MainAxisSize.min, children: [
                                Text(p > 0 ? '${(p * 100).round()}' : '…',
                                    style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1)),
                                if (p > 0) const Text('%', style: TextStyle(color: C.muted, fontWeight: FontWeight.w700)),
                              ]),
                      ),
                    ),
                  ]),
                );
              },
            ),
            const SizedBox(height: 34),
            ValueListenableBuilder<bool>(
              valueListenable: widget.st.done,
              builder: (_, done, __) => Text(done ? 'Saved!' : widget.title,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
            ),
            if (widget.subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(widget.subtitle!, style: const TextStyle(color: C.muted, fontSize: 14)),
              ),
            const SizedBox(height: 20),
            SizedBox(
              width: 220,
              height: 34,
              child: AnimatedBuilder(
                animation: Listenable.merge([spin, widget.st.progress]),
                builder: (_, __) => CustomPaint(painter: _BarsPainter(spin.value, widget.st.progress.value)),
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Glass(
                radius: 20,
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: C.green, boxShadow: [BoxShadow(color: C.green.withValues(alpha: 0.8), blurRadius: 10)]),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Stays on your phone · full quality', style: TextStyle(fontSize: 13))),
                  ValueListenableBuilder<double>(
                    valueListenable: widget.st.progress,
                    builder: (_, p, __) => Text(_eta(p), style: const TextStyle(color: C.muted, fontSize: 12)),
                  ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
              child: ValueListenableBuilder<bool>(
                valueListenable: widget.st.done,
                builder: (_, done, __) => Btn(done ? 'Done' : 'Cancel', primary: false, onTap: done ? null : () => FF.cancel()),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double p, spin;
  final bool indeterminate;
  _RingPainter(this.p, this.spin, {this.indeterminate = false});
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.width / 2 - 14;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..color = Colors.white.withValues(alpha: 0.07));
    final start = indeterminate ? spin * 2 * math.pi : -math.pi / 2;
    final sweep = indeterminate ? math.pi * 0.6 : 2 * math.pi * p.clamp(0.001, 1.0);
    final shader = SweepGradient(
      startAngle: 0,
      endAngle: 2 * math.pi,
      transform: GradientRotation(start),
      colors: const [Color(0xFFFF8A5B), Color(0xFFFF4A6E), Color(0xFFD94BB0), Color(0xFFFF8A5B)],
    ).createShader(rect);
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round
      ..shader = shader
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14);
    canvas.drawArc(rect, start, sweep, false, glow);
    canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _RingPainter o) => true;
}

class _ConfettiPainter extends CustomPainter {
  final double t;
  _ConfettiPainter(this.t);
  static final _rnd = math.Random(7);
  static final _parts = List.generate(36, (_) => (_rnd.nextDouble() * 2 * math.pi, 0.6 + _rnd.nextDouble() * 0.6, _rnd.nextInt(5)));
  static const _cols = [Color(0xFFFF8A5B), Color(0xFFFF4A6E), Color(0xFFC86BFF), Color(0xFF3EE8E0), Color(0xFFFFC24D)];
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final e = Curves.easeOutCubic.transform(t);
    for (final (a, sp, ci) in _parts) {
      final d = 70 + 120 * e * sp;
      final pos = c + Offset(math.cos(a), math.sin(a)) * d + Offset(0, 40 * t * t);
      canvas.drawCircle(pos, 4 * (1 - t) + 1, Paint()..color = _cols[ci].withValues(alpha: (1 - t).clamp(0.0, 1.0)));
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter o) => o.t != t;
}

class _BarsPainter extends CustomPainter {
  final double t, p;
  _BarsPainter(this.t, this.p);
  @override
  void paint(Canvas canvas, Size s) {
    const n = 40;
    final w = s.width / n;
    for (int i = 0; i < n; i++) {
      final h = (0.25 + 0.75 * (0.5 + 0.5 * math.sin(i * 0.7 + t * 2 * math.pi * 2)) * (0.4 + 0.6 * ((i * 37) % 11) / 10)) * s.height;
      final on = i / n <= p;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(i * w + w / 2, s.height / 2), width: w * 0.55, height: h), const Radius.circular(2)),
        Paint()..color = on ? const Color(0xFFFF6F86) : Colors.white.withValues(alpha: 0.18),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter o) => true;
}

void showError(BuildContext context, String msg, [String log = '']) {
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Something went wrong'),
      content: SingleChildScrollView(
        child: Text(
          log.isEmpty ? msg : '$msg\n\n${log.length > 1500 ? log.substring(log.length - 1500) : log}',
          style: const TextStyle(fontSize: 12, color: C.muted),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    ),
  );
}

void showSaved(BuildContext context, List<String> paths) {
  if (paths.isEmpty) return;
  final where = File(paths.first).parent.path.replaceFirst('/storage/emulated/0/', '');
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    duration: const Duration(seconds: 6),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    content: Text(paths.length == 1 ? 'Saved ${fileName(paths.first)}\nin $where' : 'Saved ${paths.length} files in $where'),
    action: SnackBarAction(
      label: 'Share',
      textColor: C.accent,
      onPressed: () => Share.shareXFiles(paths.map((p) => XFile(p)).toList()),
    ),
  ));
}

Future<void> shareFiles(List<String> paths) => Share.shareXFiles(paths.map((p) => XFile(p)).toList());

/// Shared look for bottom sheets.
Future<T?> showGlassSheet<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, 10 + MediaQuery.of(ctx).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xF0282C5A), Color(0xF5121634)],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 40, offset: Offset(0, -6))],
        ),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 42,
              height: 5,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(3)),
            ),
            builder(ctx),
          ]),
        ),
      ),
    ),
  );
}

/// A list row used inside sheets.
class SheetItem extends StatelessWidget {
  final IconData icon;
  final List<Color> colors;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  const SheetItem({super.key, required this.icon, required this.colors, required this.title, this.subtitle, required this.onTap});
  @override
  Widget build(BuildContext context) => PressScale(
        onTap: onTap,
        scale: 0.97,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Row(children: [
            IconBadge(icon, colors, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                if (subtitle != null) Text(subtitle!, style: const TextStyle(color: C.muted, fontSize: 12)),
              ]),
            ),
          ]),
        ),
      );
}

/// Bottom sheet: file name, format, quality. Returns null if cancelled.
Future<ExportOpts?> showSaveSheet(BuildContext context, String defaultName, {String title = 'Save audio'}) {
  final ctrl = TextEditingController(text: defaultName);
  String format = 'mp3';
  String quality = '320';
  return showGlassSheet<ExportOpts>(
    context,
    (ctx) => StatefulBuilder(builder: (ctx, set) {
      final lossless = format == 'wav' || format == 'flac';
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
          const Label('File name'),
          TextField(
            controller: ctrl,
            style: const TextStyle(fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.05),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              enabledBorder:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: C.accent)),
            ),
          ),
          const Label('Format'),
          ChoiceRow<String>(
            values: const ['mp3', 'wav', 'm4a', 'aac', 'flac', 'ogg'],
            selected: format,
            label: (v) => v.toUpperCase(),
            onChanged: (v) => set(() => format = v),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            child: lossless
                ? const SizedBox(width: double.infinity)
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Label('Quality'),
                    ChoiceRow<String>(
                      values: const ['128', '192', '320', 'same'],
                      selected: quality,
                      label: (v) => v == 'same' ? 'Best' : '${v}k',
                      onChanged: (v) => set(() => quality = v),
                    ),
                  ]),
          ),
          const SizedBox(height: 22),
          SizedBox(
            width: double.infinity,
            child: Btn('Save', trailing: Icons.check_rounded, onTap: () => Navigator.pop(ctx, ExportOpts(ctrl.text, format, quality))),
          ),
        ]),
      );
    }),
  );
}

/// Transparent top bar with a glass back button, used by the tool screens.
PreferredSizeWidget topBar(BuildContext context, String title, {List<Widget> actions = const []}) => AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      automaticallyImplyLeading: false,
      titleSpacing: 16,
      title: Row(children: [
        GlassIconButton(Icons.arrow_back_ios_new_rounded, size: 40, onTap: () => Navigator.maybePop(context)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(title,
              overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
        ),
      ]),
      actions: [...actions, const SizedBox(width: 12)],
    );

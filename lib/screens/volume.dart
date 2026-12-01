import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

class VolumeScreen extends StatefulWidget {
  final String path;
  const VolumeScreen({super.key, required this.path});
  @override
  State<VolumeScreen> createState() => _VolumeScreenState();
}

class _VolumeScreenState extends State<VolumeScreen> {
  final player = AudioPlayer();
  double dur = 0;
  double percent = 200;
  double bass = 0;
  bool normalize = false;
  bool limiter = true;
  bool previewBusy = false;
  String? previewFor; // settings signature the preview was rendered with

  @override
  void initState() {
    super.initState();
    FF.duration(widget.path).then((d) {
      if (mounted) setState(() => dur = d);
    });
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  String get filter {
    final f = <String>['volume=${(percent / 100).toStringAsFixed(2)}'];
    if (bass > 0) f.add('bass=g=${bass.toStringAsFixed(1)}:f=110');
    if (normalize) {
      f.add('loudnorm=I=-14:TP=-1:LRA=11');
      f.add('aresample=44100');
    }
    if (limiter) f.add('alimiter=limit=0.95:level=0');
    return f.join(',');
  }

  Future<void> _preview() async {
    final playing = player.playing;
    if (playing) {
      await player.pause();
      setState(() {});
      return;
    }
    final sig = filter;
    if (previewFor != sig) {
      setState(() => previewBusy = true);
      final tmp = await FF.tempPath('vol_preview', 'wav');
      final r = await FF.run(['-i', widget.path, '-t', '30', '-vn', '-af', sig, '-c:a', 'pcm_s16le', tmp]);
      if (!mounted) return;
      setState(() => previewBusy = false);
      if (!r.ok) {
        showError(context, 'Preview failed.', r.log);
        return;
      }
      await player.setFilePath(tmp);
      previewFor = sig;
    }
    player.play();
    setState(() {});
  }

  Future<void> _save() async {
    await player.pause();
    if (!mounted) return;
    final opts = await showSaveSheet(context, '${baseName(widget.path)}_boosted');
    if (opts == null || !mounted) return;
    final out = await FF.outPath(opts.name, opts.format);
    if (!mounted) return;
    final r = await runJob(context, 'Boosting volume…',
        (p) => FF.run(['-i', widget.path, '-vn', '-af', filter, ...opts.codecArgs(), out], totalSec: dur, onProgress: p));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Volume boost failed.', r.log);
  }

  @override
  Widget build(BuildContext context) {
    final db = 20 * math.log(percent / 100) / math.ln10;
    return AuroraScaffold(
      appBar: topBar(context, 'Volume Booster'),
      body: ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
        Text('${fileName(widget.path)} · ${fmtTime(dur)}', style: const TextStyle(color: C.muted, fontSize: 13)),
        const SizedBox(height: 16),
        Center(
          child: SizedBox(
            width: 230,
            height: 230,
            child: CustomPaint(
              painter: _Dial((percent - 100) / 300),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${percent.round()}%', style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800)),
                  Text('+${db.toStringAsFixed(1)} dB', style: const TextStyle(color: C.muted)),
                ]),
              ),
            ),
          ),
        ),
        Slider(
            value: percent,
            min: 100,
            max: 400,
            divisions: 60,
            onChanged: (v) => setState(() => percent = v)),
        Center(
          child: ChoiceRow<double>(
            values: const [150, 200, 300, 400],
            selected: percent,
            label: (v) => v == 400 ? 'Max' : '${v.toInt()}%',
            onChanged: (v) => setState(() => percent = v),
          ),
        ),
        const SizedBox(height: 18),
        Box(
          child: Column(children: [
            SliderRow(
              text: 'Bass boost',
              valueText: bass == 0 ? 'Off' : '+${bass.toStringAsFixed(0)} dB',
              value: bass,
              min: 0,
              max: 12,
              divisions: 12,
              onChanged: (v) => setState(() => bass = v),
            ),
            SwitchRow('Normalize loudness', normalize, (v) => setState(() => normalize = v)),
            SwitchRow('Limiter (stops distortion)', limiter, (v) => setState(() => limiter = v)),
          ]),
        ),
        if (percent > 300)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('⚠ Above 300% may distort. Keep the limiter on.',
                style: TextStyle(color: C.amber, fontSize: 13)),
          ),
        const SizedBox(height: 10),
        const Text('Preview plays the first 30 seconds with your settings.',
            style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 20),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Row(children: [
            Expanded(
              child: StreamBuilder<bool>(
                stream: player.playingStream,
                builder: (_, s) => Btn(
                  previewBusy ? 'Preparing…' : ((s.data ?? false) ? 'Stop' : 'Preview'),
                  primary: false,
                  icon: (s.data ?? false) ? Icons.stop_rounded : Icons.play_arrow_rounded,
                  onTap: previewBusy ? null : _preview,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Btn('Save', onTap: _save)),
          ]),
        ),
      ),
    );
  }
}

class _Dial extends CustomPainter {
  final double f;
  _Dial(this.f);
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 12;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: r);
    const startA = math.pi * 0.75, sweep = math.pi * 1.5;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startA, sweep, false, p..color = C.border);
    canvas.drawArc(rect, startA, sweep * f.clamp(0.0, 1.0), false, p..color = C.accent);
  }

  @override
  bool shouldRepaint(covariant _Dial o) => o.f != f;
}

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/waveform.dart';

enum NoiseType { auto, hiss, fan, hum, wind }

class NoiseScreen extends StatefulWidget {
  final String path;
  const NoiseScreen({super.key, required this.path});
  @override
  State<NoiseScreen> createState() => _NoiseScreenState();
}

class _NoiseScreenState extends State<NoiseScreen> {
  final player = AudioPlayer();
  double dur = 0;
  NoiseType type = NoiseType.auto;
  double strength = 0.5;
  bool keepVoice = true;
  List<double>? before, after;
  String? rawPreview, cleanPreview, cleanFor;
  bool hearClean = true;
  bool busy = false;

  static const previewLen = 20.0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    dur = await FF.duration(widget.path);
    final raw = await FF.tempPath('noise_raw', 'wav');
    final r = await FF.run(['-i', widget.path, '-t', '$previewLen', '-vn', '-c:a', 'pcm_s16le', raw]);
    if (r.ok) {
      rawPreview = raw;
      before = await FF.peaks(raw, buckets: 200);
    } else {
      before = List<double>.filled(200, 0.05);
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  String get filter {
    final nr = (6 + strength * 30).toStringAsFixed(1);
    final hn = (4 + strength * 18).toStringAsFixed(1);
    final f = <String>[];
    switch (type) {
      case NoiseType.auto:
        f.add('afftdn=nr=$nr:nf=-30:tn=1');
        break;
      case NoiseType.hiss:
        f.add('afftdn=nr=$nr:nf=-35:nt=w');
        break;
      case NoiseType.fan:
        f.add('highpass=f=70');
        f.add('afftdn=nr=$nr:nf=-28:tn=1');
        break;
      case NoiseType.hum:
        f.add('highpass=f=45');
        for (final hz in [50, 100, 150, 200]) {
          f.add('bandreject=f=$hz:t=q:w=10');
        }
        f.add('afftdn=nr=$hn:nf=-35');
        break;
      case NoiseType.wind:
        f.add('highpass=f=150');
        f.add('afftdn=nr=$nr:nf=-30:tn=1');
        break;
    }
    if (keepVoice) f.add('equalizer=f=3000:t=q:w=1:g=2');
    return f.join(',');
  }

  Future<bool> _makePreview() async {
    if (rawPreview == null) return false;
    if (cleanFor == filter && cleanPreview != null) return true;
    setState(() => busy = true);
    final out = await FF.tempPath('noise_clean', 'wav');
    final sig = filter;
    final r = await FF.run(['-i', rawPreview!, '-af', sig, '-c:a', 'pcm_s16le', out]);
    if (!mounted) return false;
    if (!r.ok) {
      setState(() => busy = false);
      showError(context, 'Preview failed.', r.log);
      return false;
    }
    cleanPreview = out;
    cleanFor = sig;
    after = await FF.peaks(out, buckets: 200);
    if (mounted) setState(() => busy = false);
    return true;
  }

  Future<void> _play(bool clean) async {
    setState(() => hearClean = clean);
    if (clean && !await _makePreview()) return;
    final p = clean ? cleanPreview : rawPreview;
    if (p == null) return;
    final pos = player.position;
    await player.setFilePath(p);
    await player.seek(pos);
    player.play();
  }

  Future<void> _save() async {
    await player.pause();
    if (!mounted) return;
    final opts = await showSaveSheet(context, '${baseName(widget.path)}_clean');
    if (opts == null || !mounted) return;
    final out = await FF.outPath(opts.name, opts.format);
    if (!mounted) return;
    final r = await runJob(context, 'Removing noise…',
        (p) => FF.run(['-i', widget.path, '-vn', '-af', filter, ...opts.codecArgs(), out], totalSec: dur, onProgress: p));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Noise removal failed.', r.log);
  }

  void _changed(VoidCallback f) => setState(() {
        f();
        after = null;
      });

  @override
  Widget build(BuildContext context) {
    return AuroraScaffold(
      appBar: topBar(context, 'Noise Remover'),
      body: ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
        Text('${fileName(widget.path)} · ${fmtTime(dur)}', style: const TextStyle(color: C.muted, fontSize: 13)),
        const SizedBox(height: 14),
        Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Before (first 20 s)', style: TextStyle(color: C.muted, fontSize: 12)),
            const SizedBox(height: 6),
            SizedBox(
              height: 60,
              child: before == null
                  ? const Center(child: LinearProgressIndicator(color: C.accent))
                  : CustomPaint(
                      size: Size.infinite,
                      painter: WavePainter(peaks: before!, active: const Color(0xFF6B7280), barWidth: 2)),
            ),
            const SizedBox(height: 12),
            const Text('After', style: TextStyle(color: C.accent, fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SizedBox(
              height: 60,
              child: busy
                  ? const Center(child: LinearProgressIndicator(color: C.accent))
                  : after == null
                      ? const Center(
                          child: Text('Tap "Hear cleaned" to preview', style: TextStyle(color: C.muted, fontSize: 12)))
                      : CustomPaint(size: Size.infinite, painter: WavePainter(peaks: after!, barWidth: 2)),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: C.surface2, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            _seg('Hear original', !hearClean, () => _play(false)),
            _seg('Hear cleaned', hearClean, () => _play(true)),
            IconButton(
              icon: const Icon(Icons.stop_rounded, color: C.muted),
              onPressed: () => player.pause(),
            ),
          ]),
        ),
        const Label('Noise type'),
        ChoiceRow<NoiseType>(
          values: NoiseType.values,
          selected: type,
          label: (t) => const {
            NoiseType.auto: 'Auto detect',
            NoiseType.hiss: 'Hiss',
            NoiseType.fan: 'Fan / AC',
            NoiseType.hum: 'Hum 50 Hz',
            NoiseType.wind: 'Wind',
          }[t]!,
          onChanged: (t) => _changed(() => type = t),
        ),
        const Label('Strength'),
        Box(
          child: Column(children: [
            Row(children: [
              const Text('Light', style: TextStyle(color: C.muted, fontSize: 12)),
              const Spacer(),
              Text(strength < 0.34 ? 'Light' : strength < 0.67 ? 'Medium' : 'Strong',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const Spacer(),
              const Text('Strong', style: TextStyle(color: C.muted, fontSize: 12)),
            ]),
            Slider(value: strength, onChanged: (v) => setState(() => strength = v), onChangeEnd: (_) => _changed(() {})),
            SwitchRow('Keep voice clear', keepVoice, (v) => _changed(() => keepVoice = v)),
          ]),
        ),
        const SizedBox(height: 10),
        const Text('Works best on steady noise (fan, AC, hiss, hum). Traffic or people talking won\'t clean fully.',
            style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 20),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Btn('Remove noise', onTap: _save),
        ),
      ),
    );
  }

  Widget _seg(String t, bool on, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? C.accent : Colors.transparent, borderRadius: BorderRadius.circular(9)),
            child: Text(t,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? C.onAccent : C.muted)),
          ),
        ),
      );
}

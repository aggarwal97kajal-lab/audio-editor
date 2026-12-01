import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/player.dart';
import '../widgets/waveform.dart';

enum SplitMode { markers, equal, every }

class SplitScreen extends StatefulWidget {
  final String path;
  const SplitScreen({super.key, required this.path});
  @override
  State<SplitScreen> createState() => _SplitScreenState();
}

class _SplitScreenState extends State<SplitScreen> {
  final player = AudioPlayer();
  StreamSubscription<Duration>? _sub;
  List<double>? peaks;
  double dur = 0, pos = 0;
  SplitMode mode = SplitMode.markers;
  final List<double> markers = [];
  int parts = 2;
  int everyMin = 5;

  static const segColors = [C.teal, C.accent, C.violet, C.amber, C.blue];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    double d = await FF.duration(widget.path);
    try {
      final pd = await player.setFilePath(widget.path);
      if (d <= 0 && pd != null) d = pd.inMilliseconds / 1000;
    } catch (_) {}
    final p = await FF.peaks(widget.path);
    if (!mounted) return;
    setState(() {
      dur = d <= 0 ? 1 : d;
      peaks = p;
    });
    _sub = player.positionStream.listen((p) {
      if (mounted) setState(() => pos = p.inMilliseconds / 1000);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    player.dispose();
    super.dispose();
  }

  List<double> get cutPoints {
    switch (mode) {
      case SplitMode.markers:
        return ([...markers]..sort()).where((m) => m > 0.2 && m < dur - 0.2).toList();
      case SplitMode.equal:
        return List.generate(parts - 1, (i) => dur * (i + 1) / parts);
      case SplitMode.every:
        final step = everyMin * 60.0;
        final list = <double>[];
        for (double t = step; t < dur - 0.5; t += step) {
          list.add(t);
        }
        return list;
    }
  }

  List<List<double>> get segments {
    final cuts = [0.0, ...cutPoints, dur];
    return List.generate(cuts.length - 1, (i) => [cuts[i], cuts[i + 1]]);
  }

  Future<void> _save() async {
    player.pause();
    final segs = segments;
    if (segs.length < 2) {
      showError(context, 'Add at least one split point first.');
      return;
    }
    final opts = await showSaveSheet(context, baseName(widget.path), title: 'Save ${segs.length} parts');
    if (opts == null || !mounted) return;
    final outs = <String>[];
    final r = await runJob(context, 'Splitting…', (prog) async {
      for (int i = 0; i < segs.length; i++) {
        final out = await FF.outPath('${opts.name}_Part${i + 1}', opts.format);
        final s = segs[i];
        final res = await FF.run([
          '-i',
          widget.path,
          '-vn',
          '-af',
          'atrim=start=${s[0].toStringAsFixed(3)}:end=${s[1].toStringAsFixed(3)},asetpts=PTS-STARTPTS',
          ...opts.codecArgs(),
          out
        ], totalSec: s[1] - s[0], onProgress: (p) => prog((i + p) / segs.length));
        if (!res.ok) return res;
        outs.add(out);
      }
      return FFResult(true, '');
    });
    if (!mounted) return;
    r.ok ? showSaved(context, outs) : showError(context, 'Split failed.', r.log);
  }

  @override
  Widget build(BuildContext context) {
    final segs = peaks == null ? <List<double>>[] : segments;
    return AuroraScaffold(
      appBar: topBar(context, 'Split'),
      body: peaks == null
          ? const WaveLoading(height: 300)
          : ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
              Text('${fileName(widget.path)} · ${fmtTime(dur)}', style: const TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 14),
              ChoiceRow<SplitMode>(
                values: SplitMode.values,
                selected: mode,
                label: (m) => const {
                  SplitMode.markers: 'At markers',
                  SplitMode.equal: 'Equal parts',
                  SplitMode.every: 'Every N min',
                }[m]!,
                onChanged: (m) => setState(() => mode = m),
              ),
              const SizedBox(height: 30),
              LayoutBuilder(builder: (_, c) {
                final w = c.maxWidth;
                return GestureDetector(
                  onTapUp: (d) => player.seek(Duration(milliseconds: ((d.localPosition.dx / w) * dur * 1000).round())),
                  child: SizedBox(
                    height: 130,
                    width: w,
                    child: CustomPaint(
                      painter: WavePainter(
                        peaks: peaks!,
                        markers: cutPoints.map((m) => m / dur).toList(),
                        segmentColors: segColors,
                        playhead: pos / dur,
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 10),
              Center(child: Text(fmtTime(pos, tenths: true), style: const TextStyle(fontSize: 13))),
              const SizedBox(height: 10),
              if (mode == SplitMode.markers)
                Row(children: [
                  Expanded(
                    child: Btn('+ Add marker at ${fmtTime(pos)}',
                        primary: false, onTap: () => setState(() => markers.add(pos))),
                  ),
                  if (markers.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 90,
                      child: Btn('Undo', primary: false, onTap: () => setState(() => markers.removeLast())),
                    ),
                  ]
                ]),
              if (mode == SplitMode.equal)
                SliderRow(
                    text: 'Number of parts',
                    valueText: '$parts',
                    value: parts.toDouble(),
                    min: 2,
                    max: 20,
                    divisions: 18,
                    onChanged: (v) => setState(() => parts = v.round())),
              if (mode == SplitMode.every)
                SliderRow(
                    text: 'Part length',
                    valueText: '$everyMin min',
                    value: everyMin.toDouble(),
                    min: 1,
                    max: 30,
                    divisions: 29,
                    onChanged: (v) => setState(() => everyMin = v.round())),
              const SizedBox(height: 12),
              Transport(player: player),
              Label('Parts (${segs.length})'),
              ...List.generate(segs.length, (i) {
                final s = segs[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Box(
                    onTap: () {
                      player.seek(Duration(milliseconds: (s[0] * 1000).round()));
                      player.play();
                    },
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Container(
                          width: 6,
                          height: 36,
                          decoration: BoxDecoration(
                              color: segColors[i % segColors.length], borderRadius: BorderRadius.circular(3))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Part ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${fmtTime(s[0])} – ${fmtTime(s[1])}',
                              style: const TextStyle(color: C.muted, fontSize: 12)),
                        ]),
                      ),
                      Text(fmtTime(s[1] - s[0])),
                      const SizedBox(width: 8),
                      const Icon(Icons.play_arrow_rounded, color: C.muted),
                    ]),
                  ),
                );
              }),
              const SizedBox(height: 20),
            ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Btn(segs.length < 2 ? 'Add a split point' : 'Split into ${segs.length} files',
              onTap: segs.length < 2 ? null : _save),
        ),
      ),
    );
  }
}

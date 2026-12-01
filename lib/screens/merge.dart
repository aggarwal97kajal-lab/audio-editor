import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

class _Item {
  final String path;
  double dur;
  _Item(this.path, this.dur);
}

class MergeScreen extends StatefulWidget {
  final List<String> paths;
  const MergeScreen({super.key, required this.paths});
  @override
  State<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends State<MergeScreen> {
  final items = <_Item>[];
  final player = AudioPlayer();
  bool crossfade = false;
  double xfLen = 1.5;
  bool matchLoud = false;
  double gap = 0;
  String? playing;

  static const colors = [C.accent, C.teal, C.violet, C.amber, C.blue];

  @override
  void initState() {
    super.initState();
    _add(widget.paths);
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  Future<void> _add(List<String> paths) async {
    for (final p in paths) {
      final it = _Item(p, 0);
      setState(() => items.add(it));
      final d = await FF.duration(p);
      if (mounted) setState(() => it.dur = d);
    }
  }

  double get total {
    double t = items.fold(0.0, (a, b) => a + b.dur);
    if (items.length > 1) {
      if (crossfade) {
        t -= _xf * (items.length - 1);
      } else {
        t += gap * (items.length - 1);
      }
    }
    return t;
  }

  double get _xf {
    if (items.isEmpty) return xfLen;
    final shortest = items.map((e) => e.dur).fold<double>(1e9, math.min);
    return math.min(xfLen, math.max(0.1, shortest / 2 - 0.05));
  }

  Future<void> _preview(String path) async {
    if (playing == path) {
      await player.stop();
      setState(() => playing = null);
      return;
    }
    setState(() => playing = path);
    try {
      await player.setFilePath(path);
      player.play();
    } catch (_) {}
  }

  Future<void> _merge() async {
    await player.stop();
    setState(() => playing = null);
    if (!mounted) return;
    final opts = await showSaveSheet(context, 'merged_${items.length}_files');
    if (opts == null || !mounted) return;
    final out = await FF.outPath(opts.name, opts.format);
    final n = items.length;
    final args = <String>[];
    for (final it in items) {
      args.addAll(['-i', it.path]);
    }
    final fc = StringBuffer();
    for (int i = 0; i < n; i++) {
      final chain = <String>[];
      if (matchLoud) chain.add('loudnorm=I=-16:TP=-1.5:LRA=11');
      chain.add('aresample=44100');
      chain.add('aformat=sample_fmts=fltp:channel_layouts=stereo');
      if (!crossfade && gap > 0 && i < n - 1) chain.add('apad=pad_dur=$gap');
      fc.write('[$i:a]${chain.join(',')}[a$i];');
    }
    if (crossfade && n > 1) {
      final d = _xf.toStringAsFixed(2);
      String prev = 'a0';
      for (int i = 1; i < n; i++) {
        final lbl = i == n - 1 ? 'out' : 'x$i';
        fc.write('[$prev][a$i]acrossfade=d=$d:c1=tri:c2=tri[$lbl]');
        if (i < n - 1) fc.write(';');
        prev = lbl;
      }
    } else {
      for (int i = 0; i < n; i++) {
        fc.write('[a$i]');
      }
      fc.write('concat=n=$n:v=0:a=1[out]');
    }
    args.addAll(['-filter_complex', fc.toString(), '-map', '[out]', ...opts.codecArgs(), out]);
    if (!mounted) return;
    final r = await runJob(context, 'Merging…', (p) => FF.run(args, totalSec: total, onProgress: p));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Merge failed.', r.log);
  }

  @override
  Widget build(BuildContext context) {
    return AuroraScaffold(
      appBar: topBar(context, 'Merge', actions: [
        IconButton(
          icon: const Icon(Icons.add_rounded),
          onPressed: () async => _add(await pickAudio(multi: true)),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
        const Text('Hold and drag to reorder · files play one after another',
            style: TextStyle(color: C.muted, fontSize: 13)),
        const SizedBox(height: 14),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: items.length,
          onReorder: (a, b) => setState(() {
            if (b > a) b--;
            items.insert(b, items.removeAt(a));
          }),
          itemBuilder: (_, i) {
            final it = items[i];
            final col = colors[i % colors.length];
            return Padding(
              key: ObjectKey(it),
              padding: const EdgeInsets.only(bottom: 8),
              child: Box(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Row(children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.drag_indicator, color: C.muted)),
                  ),
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration:
                        BoxDecoration(color: col.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                    child: Text('${i + 1}', style: TextStyle(color: col, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(fileName(it.path),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(it.dur > 0 ? fmtTime(it.dur) : '…', style: const TextStyle(color: C.muted, fontSize: 12)),
                    ]),
                  ),
                  IconButton(
                    icon: Icon(playing == it.path ? Icons.stop_rounded : Icons.play_arrow_rounded, color: C.muted),
                    onPressed: () => _preview(it.path),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: C.muted),
                    onPressed: () => setState(() => items.remove(it)),
                  ),
                ]),
              ),
            );
          },
        ),
        Btn('+ Add files', primary: false, onTap: () async => _add(await pickAudio(multi: true))),
        const Label('Join settings'),
        Box(
          child: Column(children: [
            SwitchRow('Crossfade between files', crossfade, (v) => setState(() => crossfade = v)),
            if (crossfade)
              SliderRow(
                text: 'Crossfade length',
                valueText: '${xfLen.toStringAsFixed(1)}s',
                value: xfLen,
                min: 0.5,
                max: 8,
                divisions: 15,
                onChanged: (v) => setState(() => xfLen = v),
              ),
            SwitchRow('Match loudness', matchLoud, (v) => setState(() => matchLoud = v)),
            if (!crossfade) ...[
              const SizedBox(height: 6),
              Row(children: [
                const Expanded(child: Text('Gap between files', style: TextStyle(fontSize: 15))),
                ChoiceRow<double>(
                  values: const [0, 0.5, 1, 2],
                  selected: gap,
                  label: (v) => v == 0 ? '0s' : '${v}s',
                  onChanged: (v) => setState(() => gap = v),
                ),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 20),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Total length ${fmtTime(total)}', style: const TextStyle(color: C.muted, fontSize: 12)),
            const SizedBox(height: 8),
            Btn(items.length < 2 ? 'Add at least 2 files' : 'Merge ${items.length} files',
                onTap: items.length < 2 ? null : _merge),
          ]),
        ),
      ),
    );
  }
}

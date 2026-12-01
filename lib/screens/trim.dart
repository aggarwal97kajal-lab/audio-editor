import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/player.dart';
import '../widgets/waveform.dart';

class TrimScreen extends StatefulWidget {
  final String path;
  const TrimScreen({super.key, required this.path});
  @override
  State<TrimScreen> createState() => _TrimScreenState();
}

class _TrimScreenState extends State<TrimScreen> {
  final player = AudioPlayer();
  StreamSubscription<Duration>? _posSub;
  List<double>? peaks;
  double dur = 0, start = 0, end = 0, pos = 0;
  bool removeMiddle = false;
  double fadeIn = 0, fadeOut = 0;
  int? _dragging; // 0 = start handle, 1 = end handle
  bool _playSel = false;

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
      end = dur;
      peaks = p;
    });
    _posSub = player.positionStream.listen((p) {
      final s = p.inMilliseconds / 1000;
      if (_playSel && !removeMiddle && s >= end) {
        player.pause();
        _playSel = false;
      }
      if (mounted) setState(() => pos = s);
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    player.dispose();
    super.dispose();
  }

  void _drag(double x, double w, {bool begin = false}) {
    final t = (x / w).clamp(0.0, 1.0) * dur;
    if (begin) _dragging = (t - start).abs() <= (t - end).abs() ? 0 : 1;
    setState(() {
      if (_dragging == 0) {
        start = t.clamp(0.0, end - 0.1).toDouble();
      } else {
        end = t.clamp(start + 0.1, dur).toDouble();
      }
    });
  }

  void _nudge(bool isStart, double d) => setState(() {
        if (isStart) {
          start = (start + d).clamp(0.0, end - 0.1).toDouble();
        } else {
          end = (end + d).clamp(start + 0.1, dur).toDouble();
        }
      });

  double get outLen => removeMiddle ? dur - (end - start) : end - start;

  Future<void> _save() async {
    player.pause();
    final opts = await showSaveSheet(context, '${baseName(widget.path)}_trimmed');
    if (opts == null || !mounted) return;
    final out = await FF.outPath(opts.name, opts.format);
    final fades = <String>[];
    if (fadeIn > 0) fades.add('afade=t=in:st=0:d=$fadeIn');
    if (fadeOut > 0) fades.add('afade=t=out:st=${(outLen - fadeOut).clamp(0, 1e9).toStringAsFixed(3)}:d=$fadeOut');
    final s = start.toStringAsFixed(3), e = end.toStringAsFixed(3);
    final List<String> args;
    if (!removeMiddle) {
      final f = ['atrim=start=$s:end=$e', 'asetpts=PTS-STARTPTS', ...fades].join(',');
      args = ['-i', widget.path, '-vn', '-af', f, ...opts.codecArgs(), out];
    } else {
      final tail = fades.isEmpty ? '' : ',${fades.join(',')}';
      final fc = '[0:a]atrim=end=$s,asetpts=PTS-STARTPTS[a];'
          '[0:a]atrim=start=$e,asetpts=PTS-STARTPTS[b];'
          '[a][b]concat=n=2:v=0:a=1$tail[out]';
      args = ['-i', widget.path, '-filter_complex', fc, '-map', '[out]', ...opts.codecArgs(), out];
    }
    if (!mounted) return;
    final r = await runJob(context, 'Trimming…', (p) => FF.run(args, totalSec: outLen, onProgress: p));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Trim failed.', r.log);
  }

  @override
  Widget build(BuildContext context) {
    return AuroraScaffold(
      appBar: topBar(context, 'Trim'),
      body: peaks == null
          ? const WaveLoading(height: 300)
          : ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
              Text('${fileName(widget.path)} · ${fmtTime(dur)}', style: const TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 14),
              ChoiceRow<bool>(
                values: const [false, true],
                selected: removeMiddle,
                label: (v) => v ? 'Remove middle' : 'Keep selected',
                onChanged: (v) => setState(() => removeMiddle = v),
              ),
              const SizedBox(height: 30),
              LayoutBuilder(builder: (_, c) {
                final w = c.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) => _drag(d.localPosition.dx, w, begin: true),
                  onHorizontalDragUpdate: (d) => _drag(d.localPosition.dx, w),
                  onTapUp: (d) => player.seek(Duration(milliseconds: ((d.localPosition.dx / w) * dur * 1000).round())),
                  child: SizedBox(
                    height: 150,
                    width: w,
                    child: CustomPaint(
                      painter: WavePainter(
                        peaks: peaks!,
                        selStart: start / dur,
                        selEnd: end / dur,
                        invertSel: removeMiddle,
                        playhead: pos / dur,
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 14),
              Row(children: [
                Text('0:00', style: const TextStyle(color: C.muted, fontSize: 12)),
                const Spacer(),
                Text(fmtTime(pos, tenths: true), style: const TextStyle(fontSize: 12)),
                const Spacer(),
                Text(fmtTime(dur), style: const TextStyle(color: C.muted, fontSize: 12)),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: _timeCard('Start', start, true)),
                const SizedBox(width: 10),
                Expanded(child: _timeCard('End', end, false)),
              ]),
              const Label('Fade in'),
              ChoiceRow<double>(
                  values: const [0, 1, 2, 3, 5],
                  selected: fadeIn,
                  label: (v) => v == 0 ? 'Off' : '${v.toInt()}s',
                  onChanged: (v) => setState(() => fadeIn = v)),
              const Label('Fade out'),
              ChoiceRow<double>(
                  values: const [0, 1, 2, 3, 5],
                  selected: fadeOut,
                  label: (v) => v == 0 ? 'Off' : '${v.toInt()}s',
                  onChanged: (v) => setState(() => fadeOut = v)),
              const SizedBox(height: 20),
              Transport(
                player: player,
                onPlay: () {
                  _playSel = true;
                  if (!removeMiddle && (pos < start || pos >= end)) {
                    player.seek(Duration(milliseconds: (start * 1000).round()));
                  }
                  player.play();
                },
              ),
              const SizedBox(height: 8),
              Center(
                  child: Text('Result length: ${fmtTime(outLen, tenths: true)}',
                      style: const TextStyle(color: C.muted, fontSize: 13))),
              const SizedBox(height: 24),
            ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Btn('Save', onTap: peaks == null ? null : _save),
        ),
      ),
    );
  }

  Widget _timeCard(String label, double v, bool isStart) => Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: C.muted, fontSize: 12)),
          const SizedBox(height: 4),
          Text(fmtTime(v, tenths: true), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          Row(children: [
            _nudgeBtn('−0.1', () => _nudge(isStart, -0.1)),
            _nudgeBtn('+0.1', () => _nudge(isStart, 0.1)),
            _nudgeBtn('Here', () => setState(() {
                  if (isStart) {
                    start = pos.clamp(0.0, end - 0.1).toDouble();
                  } else {
                    end = pos.clamp(start + 0.1, dur).toDouble();
                  }
                })),
          ]),
        ]),
      );

  Widget _nudgeBtn(String t, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 14, 2),
          child: Text(t, style: const TextStyle(color: C.accent, fontWeight: FontWeight.w700, fontSize: 13)),
        ),
      );
}

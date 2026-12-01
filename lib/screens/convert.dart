import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

Widget _loading() => const Center(child: CircularProgressIndicator(color: C.accent));

Widget _fileCard(String path, MediaInfo? info, Color col) {
  final ext = path.split('.').last.toUpperCase();
  return Box(
    child: Row(children: [
      Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: col.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
        child: Text(ext.length > 4 ? ext.substring(0, 4) : ext,
            style: TextStyle(color: col, fontWeight: FontWeight.w800, fontSize: 12)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(fileName(path), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(info == null ? '…' : '${fmtSize(info.size)} · ${fmtTime(info.dur)}',
              style: const TextStyle(color: C.muted, fontSize: 12)),
        ]),
      ),
    ]),
  );
}

List<String> _encode(String format, int kbps) {
  switch (format) {
    case 'wav':
      return ['-c:a', 'pcm_s16le'];
    case 'flac':
      return ['-c:a', 'flac'];
    case 'm4a':
    case 'aac':
      return ['-c:a', 'aac', '-b:a', '${kbps}k'];
    case 'ogg':
      return ['-c:a', 'libvorbis', '-b:a', '${kbps}k'];
    default:
      return ['-c:a', 'libmp3lame', '-b:a', '${kbps}k'];
  }
}

Widget _bottom(Widget child) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 12), child: child));

// ======================= VIDEO TO MP3 =======================
class VideoToMp3Screen extends StatefulWidget {
  final String path;
  const VideoToMp3Screen({super.key, required this.path});
  @override
  State<VideoToMp3Screen> createState() => _VideoToMp3State();
}

class _VideoToMp3State extends State<VideoToMp3Screen> {
  MediaInfo? info;
  String format = 'mp3';
  String quality = '320';
  RangeValues? part;

  @override
  void initState() {
    super.initState();
    mediaInfo(widget.path).then((i) {
      if (mounted) setState(() => info = i);
    });
  }

  Future<void> _choosePart() async {
    final dur = info?.dur ?? 0;
    if (dur <= 0) return;
    RangeValues v = part ?? RangeValues(0, dur);
    final r = await showDialog<RangeValues>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: C.surface,
          title: const Text('Choose part'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            RangeSlider(
                values: v,
                min: 0,
                max: dur,
                onChanged: (n) {
                  if (n.end - n.start >= 0.5) set(() => v = n);
                }),
            Text('${fmtTime(v.start, tenths: true)}  →  ${fmtTime(v.end, tenths: true)}',
                style: const TextStyle(color: C.muted)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: C.muted))),
            TextButton(onPressed: () => Navigator.pop(ctx, v), child: const Text('Use this part')),
          ],
        ),
      ),
    );
    if (r != null) setState(() => part = (r.start <= 0.05 && r.end >= dur - 0.05) ? null : r);
  }

  Future<void> _extract() async {
    final i = info;
    if (i == null) return;
    if (i.codec == null) {
      showError(context, 'This file has no audio track.');
      return;
    }
    final copy = format == 'orig';
    final ext = copy ? i.copyExt : format;
    final out = await FF.outPath('${baseName(widget.path)}_audio', ext);
    final args = <String>['-i', widget.path];
    if (part != null) args.addAll(['-ss', part!.start.toStringAsFixed(3), '-to', part!.end.toStringAsFixed(3)]);
    args.addAll(['-vn', '-sn', '-dn']);
    args.addAll(copy ? ['-c:a', 'copy'] : _encode(format, int.parse(quality)));
    args.add(out);
    final len = part == null ? i.dur : part!.end - part!.start;
    if (!mounted) return;
    final r = await runJob(context, 'Extracting audio…', (p) => FF.run(args, totalSec: len, onProgress: p));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Could not extract audio.', r.log);
  }

  @override
  Widget build(BuildContext context) {
    final i = info;
    final lossy = format == 'mp3' || format == 'm4a';
    return AuroraScaffold(
      appBar: topBar(context, 'Video to MP3'),
      body: i == null
          ? _loading()
          : ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
              Container(
                height: 190,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(colors: [Color(0xFF3B2470), Color(0xFF1A2050)]),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Stack(children: [
                  Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.15)),
                      child: Icon(i.hasVideo ? Icons.movie_rounded : Icons.music_note_rounded, size: 28),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 70,
                    bottom: 12,
                    child: Text(fileName(widget.path),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(6)),
                      child: Text(fmtTime(i.dur), style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              Box(
                child: Row(children: [
                  const Text('Audio inside', style: TextStyle(color: C.muted, fontSize: 13)),
                  const Spacer(),
                  Flexible(
                    child: Text(i.codec == null ? 'No audio found' : i.describe(),
                        textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                ]),
              ),
              const Label('Save as'),
              ChoiceRow<String>(
                values: const ['mp3', 'm4a', 'wav', 'flac', 'orig'],
                selected: format,
                label: (v) => v == 'orig' ? 'Original (no re-encode)' : v.toUpperCase(),
                onChanged: (v) => setState(() => format = v),
              ),
              if (lossy) ...[
                const Label('Quality'),
                ChoiceRow<String>(
                  values: const ['128', '192', '320'],
                  selected: quality,
                  label: (v) => '${v}k',
                  onChanged: (v) => setState(() => quality = v),
                ),
              ],
              if (format == 'orig')
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text('Fastest, and exactly the same sound as in the video.',
                      style: TextStyle(color: C.muted, fontSize: 12)),
                ),
              const Label('Part'),
              Box(
                onTap: _choosePart,
                child: Row(children: [
                  Text(part == null ? 'Whole video' : '${fmtTime(part!.start)} – ${fmtTime(part!.end)}',
                      style: const TextStyle(fontSize: 15)),
                  const Spacer(),
                  if (part != null)
                    GestureDetector(
                      onTap: () => setState(() => part = null),
                      child: const Padding(
                          padding: EdgeInsets.only(right: 12), child: Icon(Icons.close_rounded, size: 18, color: C.muted)),
                    ),
                  const Text('Choose part', style: TextStyle(color: C.accent, fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
              ),
              const SizedBox(height: 20),
            ]),
      bottomNavigationBar: _bottom(Btn('Extract audio', onTap: i == null ? null : _extract)),
    );
  }
}

// ======================= FORMAT CONVERTER =======================
class FormatScreen extends StatefulWidget {
  final String path;
  const FormatScreen({super.key, required this.path});
  @override
  State<FormatScreen> createState() => _FormatState();
}

class _FormatState extends State<FormatScreen> {
  MediaInfo? info;
  String format = 'mp3';
  double kbps = 320;
  int sampleRate = 0; // 0 = original
  int channels = 0; // 0 = original

  static const formats = ['mp3', 'm4a', 'wav', 'flac', 'ogg', 'aac'];

  @override
  void initState() {
    super.initState();
    mediaInfo(widget.path).then((i) {
      if (mounted) setState(() => info = i);
    });
  }

  bool get lossy => format != 'wav' && format != 'flac';

  double get estBytes {
    final i = info;
    if (i == null) return 0;
    final sr = sampleRate == 0 ? (i.sampleRate ?? 44100) : sampleRate;
    final ch = channels == 0 ? (i.channels ?? 2) : channels;
    if (format == 'wav') return sr * ch * 2 * i.dur;
    if (format == 'flac') return sr * ch * 2 * i.dur * 0.6;
    return kbps * 1000 / 8 * i.dur;
  }

  Future<void> _convert() async {
    final i = info;
    if (i == null) return;
    final out = await FF.outPath('${baseName(widget.path)}_converted', format);
    final args = <String>['-i', widget.path, '-vn', ..._encode(format, kbps.round())];
    if (sampleRate != 0) args.addAll(['-ar', '$sampleRate']);
    if (channels != 0) args.addAll(['-ac', '$channels']);
    args.add(out);
    if (!mounted) return;
    final r = await runJob(context, 'Converting…', (p) => FF.run(args, totalSec: i.dur, onProgress: p));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Conversion failed.', r.log);
  }

  @override
  Widget build(BuildContext context) {
    final i = info;
    return AuroraScaffold(
      appBar: topBar(context, 'Format Converter'),
      body: i == null
          ? _loading()
          : ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
              _fileCard(widget.path, i, C.green),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Icon(Icons.arrow_downward_rounded, color: C.accent),
              ),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.1,
                children: formats.map((f) {
                  final on = f == format;
                  return GestureDetector(
                    onTap: () => setState(() => format = f),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on ? C.accent.withValues(alpha: 0.14) : C.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: on ? C.accent : C.border, width: on ? 1.5 : 1),
                      ),
                      child: Text(f.toUpperCase(),
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: on ? C.accent : C.text)),
                    ),
                  );
                }).toList(),
              ),
              if (lossy) ...[
                const Label('Bitrate'),
                Box(
                  child: SliderRow(
                    text: 'Higher = better sound',
                    valueText: '${kbps.round()} kbps',
                    value: kbps,
                    min: 64,
                    max: 320,
                    divisions: 8,
                    onChanged: (v) => setState(() => kbps = v),
                  ),
                ),
              ],
              const Label('Advanced'),
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Sample rate', style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 8),
                  ChoiceRow<int>(
                    values: const [0, 22050, 44100, 48000],
                    selected: sampleRate,
                    label: (v) => v == 0 ? 'Original' : '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)} kHz',
                    onChanged: (v) => setState(() => sampleRate = v),
                  ),
                  const SizedBox(height: 14),
                  const Text('Channels', style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 8),
                  ChoiceRow<int>(
                    values: const [0, 2, 1],
                    selected: channels,
                    label: (v) => v == 0 ? 'Original' : (v == 2 ? 'Stereo' : 'Mono'),
                    onChanged: (v) => setState(() => channels = v),
                  ),
                ]),
              ),
              const SizedBox(height: 20),
            ]),
      bottomNavigationBar: _bottom(Column(mainAxisSize: MainAxisSize.min, children: [
        if (i != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Estimated size ≈ ${fmtSize(estBytes)}', style: const TextStyle(color: C.muted, fontSize: 12)),
          ),
        Btn('Convert', onTap: i == null ? null : _convert),
      ])),
    );
  }
}

// ======================= COMPRESSOR =======================
class CompressScreen extends StatefulWidget {
  final String path;
  const CompressScreen({super.key, required this.path});
  @override
  State<CompressScreen> createState() => _CompressState();
}

class _CompressState extends State<CompressScreen> {
  MediaInfo? info;
  final player = AudioPlayer();
  int preset = 1; // 0 small, 1 balanced, 2 high, 3 custom
  double targetMb = 0;
  bool previewBusy = false;
  String? previewFor;

  static const presets = [('Small', '64k · voice', 64, true), ('Balanced', '96k', 96, false), ('High', '160k · music', 160, false)];

  @override
  void initState() {
    super.initState();
    mediaInfo(widget.path).then((i) {
      if (!mounted) return;
      setState(() {
        info = i;
        targetMb = (i.size / 1024 / 1024 / 3).clamp(0.5, math.max(0.6, i.size / 1024 / 1024)).toDouble();
      });
    });
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  int get kbps {
    if (preset < 3) return presets[preset].$3;
    final d = info?.dur ?? 1;
    return (targetMb * 8 * 1024 * 1024 / 1000 / math.max(1, d)).round().clamp(24, 320);
  }

  bool get mono => preset == 0 || (preset == 3 && kbps < 56);
  double get estBytes => kbps * 1000 / 8 * (info?.dur ?? 0);

  List<String> get encArgs => ['-c:a', 'libmp3lame', '-b:a', '${kbps}k', if (mono) ...['-ac', '1']];

  Future<void> _preview() async {
    if (player.playing) {
      await player.pause();
      setState(() {});
      return;
    }
    final sig = encArgs.join(' ');
    if (previewFor != sig) {
      setState(() => previewBusy = true);
      final tmp = await FF.tempPath('cmp_preview', 'mp3');
      final r = await FF.run(['-i', widget.path, '-t', '20', '-vn', ...encArgs, tmp]);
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

  Future<void> _compress() async {
    await player.pause();
    final i = info;
    if (i == null) return;
    final out = await FF.outPath('${baseName(widget.path)}_compressed', 'mp3');
    if (!mounted) return;
    final r = await runJob(context, 'Compressing…',
        (p) => FF.run(['-i', widget.path, '-vn', ...encArgs, out], totalSec: i.dur, onProgress: p));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Compression failed.', r.log);
  }

  Widget _bar(String size, String label, double fill, Gradient g, Color txt) => Column(children: [
        Container(
          width: 90,
          height: 150,
          alignment: Alignment.bottomCenter,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16)),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: fill.clamp(0.04, 1.0)),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => Container(
              height: 150 * v,
              decoration: BoxDecoration(gradient: g, borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(size, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: txt)),
        Text(label, style: const TextStyle(color: C.muted, fontSize: 12)),
      ]);

  @override
  Widget build(BuildContext context) {
    final i = info;
    return AuroraScaffold(
      appBar: topBar(context, 'Compressor'),
      body: i == null
          ? _loading()
          : ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
              Text('${fileName(widget.path)} · ${fmtTime(i.dur)}', style: const TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 24),
              Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
                _bar(fmtSize(i.size), 'Original', 1,
                    const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8C93B5), Color(0xFF5B6182)]),
                    C.text),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Icon(Icons.arrow_forward_rounded, color: C.accent)),
                _bar(
                    fmtSize(estBytes),
                    estBytes < i.size ? 'After · −${(100 - estBytes / math.max(1, i.size) * 100).round()}%' : 'After · bigger',
                    estBytes / math.max(1, i.size),
                    const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF6B6F), C.magenta]),
                    C.accent),
              ]),
              const Label('Preset'),
              Row(
                children: List.generate(presets.length, (k) {
                  final (name, sub, _, __) = presets[k];
                  final on = preset == k;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => preset = k),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin: EdgeInsets.only(right: k < presets.length - 1 ? 8 : 0),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: on ? C.accent.withValues(alpha: 0.12) : C.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: on ? C.accent : C.border),
                        ),
                        child: Column(children: [
                          Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 3),
                          Text(sub, style: const TextStyle(color: C.muted, fontSize: 11)),
                        ]),
                      ),
                    ),
                  );
                }),
              ),
              const Label('Custom target size'),
              Box(
                color: preset == 3 ? C.accent.withValues(alpha: 0.08) : null,
                child: SliderRow(
                  text: preset == 3 ? 'Target · $kbps kbps' : 'Drag to set your own size',
                  valueText: '${targetMb.toStringAsFixed(1)} MB',
                  value: targetMb,
                  min: 0.5,
                  max: math.max(0.6, i.size / 1024 / 1024),
                  onChanged: (v) => setState(() {
                    targetMb = v;
                    preset = 3;
                  }),
                ),
              ),
              if (kbps <= 48)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text('⚠ Very small sizes sound muffled. Fine for speech, not for music.',
                      style: TextStyle(color: C.amber, fontSize: 12)),
                ),
              const SizedBox(height: 20),
            ]),
      bottomNavigationBar: _bottom(Row(children: [
        Expanded(
          child: StreamBuilder<bool>(
            stream: player.playingStream,
            builder: (_, s) => Btn(
              previewBusy ? 'Preparing…' : ((s.data ?? false) ? 'Stop' : 'Preview'),
              primary: false,
              icon: (s.data ?? false) ? Icons.stop_rounded : Icons.play_arrow_rounded,
              onTap: previewBusy || i == null ? null : _preview,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(flex: 3, child: Btn('Compress', onTap: i == null ? null : _compress)),
      ])),
    );
  }
}

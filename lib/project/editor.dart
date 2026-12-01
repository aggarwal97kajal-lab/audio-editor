import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/player.dart';
import '../widgets/waveform.dart';
import 'mixer.dart';
import 'model.dart';

const double _headW = 78;
const double _laneH = 84;
const double _rulerH = 30;

/// Creates a project from picked files. [ownTracks] puts each file on its own track (for mixing).
Future<Project?> createProject(BuildContext context, List<String> paths, {bool ownTracks = false, String? name}) async {
  final p = Project(name: name ?? 'Project ${DateTime.now().day}-${DateTime.now().month} ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}');
  if (paths.isEmpty) {
    p.tracks.add(Track(name: 'Track 1', colorIndex: 0));
    await ProjectStore.save(p);
    return p;
  }
  final r = await runJob(context, 'Loading audio…', (prog) async {
    double t = 0;
    for (int i = 0; i < paths.length; i++) {
      final track = ownTracks || p.tracks.isEmpty
          ? (Track(name: ownTracks ? baseName(paths[i]) : 'Track 1', colorIndex: p.tracks.length % C.trackColors.length))
          : p.tracks.first;
      if (!p.tracks.contains(track)) p.tracks.add(track);
      final c = await makeClip(paths[i], start: ownTracks ? 0.0 : t);
      track.clips.add(c);
      t = c.end;
      prog((i + 1) / paths.length);
    }
    return FFResult(true, '');
  });
  if (!r.ok) {
    if (context.mounted) showError(context, 'Could not load audio.', r.log);
    return null;
  }
  await ProjectStore.save(p);
  return p;
}

class EditorScreen extends StatefulWidget {
  final Project project;
  final String? hint;
  const EditorScreen({super.key, required this.project, this.hint});
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late Project p = widget.project;
  final player = AudioPlayer();
  final hScroll = ScrollController();
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;
  final List<String> _undo = [];
  double pps = 20; // pixels per second
  double playhead = 0;
  String? selClip;
  String? selTrack;
  bool dirty = true;
  bool rendering = false;
  bool playing = false;
  String? mixPath;
  bool _fitted = false;

  @override
  void initState() {
    super.initState();
    selTrack = p.tracks.isNotEmpty ? p.tracks.first.id : null;
    _posSub = player.positionStream.listen((d) {
      if (playing && mounted) setState(() => playhead = d.inMilliseconds / 1000);
    });
    _stateSub = player.playerStateStream.listen((s) {
      final pl = s.playing && s.processingState != ProcessingState.completed;
      if (s.processingState == ProcessingState.completed) player.pause();
      if (mounted && pl != playing) setState(() => playing = pl);
    });
    if (widget.hint != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.hint!)));
        }
      });
    }
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _stateSub?.cancel();
    player.dispose();
    hScroll.dispose();
    ProjectStore.save(p);
    super.dispose();
  }

  // ---------- helpers ----------
  Track? get track => p.tracks.where((t) => t.id == selTrack).firstOrNull;
  (Track, AudioClip)? get clipSel {
    for (final t in p.tracks) {
      for (final c in t.clips) {
        if (c.id == selClip) return (t, c);
      }
    }
    return null;
  }

  void _mutate(VoidCallback f) {
    _undo.add(p.encode());
    if (_undo.length > 40) _undo.removeAt(0);
    if (playing) player.pause();
    setState(() {
      f();
      dirty = true;
    });
    ProjectStore.save(p);
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    if (playing) player.pause();
    setState(() {
      p = Project.decode(_undo.removeLast());
      dirty = true;
    });
    ProjectStore.save(p);
  }

  void _toast(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  // ---------- playback ----------
  Future<void> _togglePlay() async {
    if (playing) {
      await player.pause();
      return;
    }
    if (p.clipCount == 0) {
      _toast('Insert some audio first');
      return;
    }
    if (dirty || mixPath == null) {
      setState(() => rendering = true);
      final out = await FF.tempPath('preview', 'wav');
      final args = buildMixArgs(p, out, ['-c:a', 'pcm_s16le']);
      if (args == null) {
        setState(() => rendering = false);
        _toast('All tracks are muted');
        return;
      }
      final r = await FF.run(args);
      if (!mounted) return;
      setState(() => rendering = false);
      if (!r.ok) {
        showError(context, 'Preview failed.', r.log);
        return;
      }
      await player.setFilePath(out);
      mixPath = out;
      dirty = false;
    }
    if (playhead >= p.length - 0.05) playhead = 0;
    await player.seek(Duration(milliseconds: (playhead * 1000).round()));
    player.play();
  }

  // ---------- tools ----------
  Future<void> _insert() async {
    final paths = await pickAudio(multi: true);
    if (paths.isEmpty || !mounted) return;
    bool push = false;
    final t0 = track ?? (p.tracks.isNotEmpty ? p.tracks.first : null);
    final hasLater = t0 != null && t0.clips.any((c) => c.end > playhead + 0.01);
    if (hasLater) {
      final choice = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: C.surface,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('How to insert?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.call_split_rounded, color: C.accent),
              title: const Text('Insert & push the rest later'),
              subtitle: const Text('Cuts at the playhead and makes room', style: TextStyle(color: C.muted)),
              onTap: () => Navigator.pop(ctx, true),
            ),
            ListTile(
              leading: const Icon(Icons.layers_rounded, color: C.accent),
              title: const Text('Overlay at the playhead'),
              subtitle: const Text('Plays on top of what is already there', style: TextStyle(color: C.muted)),
              onTap: () => Navigator.pop(ctx, false),
            ),
            const SizedBox(height: 8),
          ]),
        ),
      );
      if (choice == null) return;
      push = choice;
    }
    if (!mounted) return;
    final clips = <AudioClip>[];
    final r = await runJob(context, 'Loading audio…', (prog) async {
      for (int i = 0; i < paths.length; i++) {
        clips.add(await makeClip(paths[i]));
        prog((i + 1) / paths.length);
      }
      return FFResult(true, '');
    });
    if (!r.ok || !mounted) return;
    _mutate(() {
      Track t = t0 ?? Track(name: 'Track 1');
      if (!p.tracks.contains(t)) p.tracks.add(t);
      final total = clips.fold(0.0, (a, c) => a + c.len);
      if (push) {
        final spanning = t.clips.where((c) => c.start < playhead && c.end > playhead).toList();
        for (final c in spanning) {
          t.clips.add(_splitClip(c, playhead));
        }
        for (final c in t.clips) {
          if (c.start >= playhead - 0.001) c.start += total;
        }
      }
      double at = playhead;
      for (final c in clips) {
        c.start = at;
        at += c.len;
        t.clips.add(c);
      }
      selTrack = t.id;
      selClip = clips.last.id;
    });
  }

  /// Cuts [c] at timeline time [at]; [c] keeps the left part, the returned clip is the right part.
  AudioClip _splitClip(AudioClip c, double at) {
    final offset = at - c.start;
    final right = AudioClip(
      path: c.path,
      start: at,
      inPt: c.inPt + offset,
      outPt: c.outPt,
      srcDur: c.srcDur,
      gainDb: c.gainDb,
      fadeOut: c.fadeOut,
      peaks: c.peaks,
    );
    c.outPt = c.inPt + offset;
    c.fadeOut = 0;
    return right;
  }

  void _split() {
    final s = clipSel;
    if (s == null) return _toast('Select a clip first');
    final (t, c) = s;
    if (playhead <= c.start + 0.05 || playhead >= c.end - 0.05) return _toast('Move the playhead inside the clip');
    _mutate(() {
      final r = _splitClip(c, playhead);
      t.clips.add(r);
      selClip = r.id;
    });
  }

  void _delete() {
    final s = clipSel;
    if (s == null) return _toast('Select a clip first');
    _mutate(() {
      s.$1.clips.remove(s.$2);
      selClip = null;
    });
  }

  Future<void> _trim() async {
    final s = clipSel;
    if (s == null) return _toast('Select a clip first');
    final c = s.$2;
    RangeValues v = RangeValues(c.inPt, c.outPt);
    final res = await _dialog<RangeValues>('Trim clip', (set) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 60,
          child: CustomPaint(
            size: Size.infinite,
            painter: WavePainter(peaks: c.peaks, selStart: v.start / c.srcDur, selEnd: v.end / c.srcDur, barWidth: 2),
          ),
        ),
        RangeSlider(
          values: v,
          min: 0,
          max: c.srcDur,
          onChanged: (n) {
            if (n.end - n.start >= 0.1) set(() => v = n);
          },
        ),
        Text('${fmtTime(v.start, tenths: true)}  →  ${fmtTime(v.end, tenths: true)}   (${fmtTime(v.end - v.start, tenths: true)})',
            style: const TextStyle(color: C.muted)),
      ]);
    }, () => v);
    if (res == null) return;
    _mutate(() {
      c.start += res.start - c.inPt;
      if (c.start < 0) c.start = 0;
      c.inPt = res.start;
      c.outPt = res.end;
    });
  }

  Future<void> _volume() async {
    final s = clipSel;
    if (s == null) return _toast('Select a clip first');
    final c = s.$2;
    double g = c.gainDb;
    final res = await _dialog<double>('AudioClip volume', (set) {
      return SliderRow(
        text: 'Gain',
        valueText: '${g >= 0 ? '+' : ''}${g.toStringAsFixed(1)} dB',
        value: g,
        min: -30,
        max: 15,
        divisions: 90,
        onChanged: (n) => set(() => g = n),
      );
    }, () => g);
    if (res == null) return;
    _mutate(() => c.gainDb = res);
  }

  Future<void> _fade() async {
    final s = clipSel;
    if (s == null) return _toast('Select a clip first');
    final c = s.$2;
    final maxF = math.max(0.1, math.min(10.0, c.len / 2));
    double fi = math.min(c.fadeIn, maxF), fo = math.min(c.fadeOut, maxF);
    final res = await _dialog<List<double>>('Fades', (set) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SliderRow(
            text: 'Fade in',
            valueText: '${fi.toStringAsFixed(1)}s',
            value: fi,
            min: 0,
            max: maxF,
            onChanged: (n) => set(() => fi = n)),
        SliderRow(
            text: 'Fade out',
            valueText: '${fo.toStringAsFixed(1)}s',
            value: fo,
            min: 0,
            max: maxF,
            onChanged: (n) => set(() => fo = n)),
      ]);
    }, () => [fi, fo]);
    if (res == null) return;
    _mutate(() {
      c.fadeIn = res[0];
      c.fadeOut = res[1];
    });
  }

  Future<void> _mixer() async {
    if (playing) await player.pause();
    if (!mounted) return;
    _undo.add(p.encode());
    await Navigator.push(context, MaterialPageRoute(builder: (_) => MixerScreen(project: p)));
    setState(() => dirty = true);
    ProjectStore.save(p);
  }

  Future<T?> _dialog<T>(String title, Widget Function(StateSetter set) body, T Function() result) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: C.surface,
          title: Text(title),
          content: SizedBox(width: 320, child: body(set)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel', style: TextStyle(color: C.muted))),
            TextButton(onPressed: () => Navigator.pop(ctx, result()), child: const Text('Apply')),
          ],
        ),
      ),
    );
  }

  Future<void> _export() async {
    if (playing) await player.pause();
    if (!mounted) return;
    if (p.clipCount == 0) return _toast('Nothing to export yet');
    final opts = await showSaveSheet(context, p.name, title: 'Export mix');
    if (opts == null || !mounted) return;
    final out = await FF.outPath(opts.name, opts.format);
    final args = buildMixArgs(p, out, opts.codecArgs());
    if (args == null) return _toast('All tracks are muted');
    if (!mounted) return;
    final r = await runJob(context, 'Mixing & exporting…', (prog) => FF.run(args, totalSec: p.length, onProgress: prog));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Export failed.', r.log);
  }

  Future<void> _rename() async {
    final ctrl = TextEditingController(text: p.name);
    final n = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.surface,
        title: const Text('Project name'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save'))],
      ),
    );
    if (n != null && n.trim().isNotEmpty) _mutate(() => p.name = n.trim());
  }

  Future<void> _trackMenu(Track t) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.edit_rounded), title: const Text('Rename track'), onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(
              leading: const Icon(Icons.palette_rounded), title: const Text('Change colour'), onTap: () => Navigator.pop(ctx, 'color')),
          ListTile(
              leading: const Icon(Icons.delete_rounded, color: C.amber),
              title: const Text('Delete track'),
              onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!mounted || a == null) return;
    if (a == 'delete') {
      _mutate(() {
        p.tracks.remove(t);
        if (selTrack == t.id) selTrack = p.tracks.isNotEmpty ? p.tracks.first.id : null;
      });
    } else if (a == 'color') {
      _mutate(() => t.colorIndex = (t.colorIndex + 1) % C.trackColors.length);
    } else {
      final ctrl = TextEditingController(text: t.name);
      final n = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: C.surface,
          title: const Text('Track name'),
          content: TextField(controller: ctrl, autofocus: true),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save'))],
        ),
      );
      if (n != null && n.trim().isNotEmpty) _mutate(() => t.name = n.trim());
    }
  }

  // ---------- UI ----------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
            onTap: _rename, child: Text(p.name, style: const TextStyle(fontSize: 17), overflow: TextOverflow.ellipsis)),
        actions: [
          IconButton(icon: const Icon(Icons.undo_rounded), onPressed: _undo.isEmpty ? null : _undoLast),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _export, child: const Text('Export')),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Row(children: [
            IconButton(
                icon: const Icon(Icons.zoom_out_rounded, color: C.muted),
                onPressed: () => setState(() => pps = math.max(2.0, pps / 1.5))),
            const Spacer(),
            Text(fmtTime(playhead, tenths: true), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(width: 16),
            PlayCircle(playing: playing, busy: rendering, size: 46, onTap: _togglePlay),
            const SizedBox(width: 16),
            Text('/ ${fmtTime(p.length, tenths: true)}', style: const TextStyle(color: C.muted, fontSize: 13)),
            const Spacer(),
            IconButton(
                icon: const Icon(Icons.zoom_in_rounded, color: C.muted),
                onPressed: () => setState(() => pps = math.min(400.0, pps * 1.5))),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFF1E222A)),
        Expanded(child: LayoutBuilder(builder: (_, box) {
          final laneW = box.maxWidth - _headW;
          if (!_fitted && laneW > 0) {
            _fitted = true;
            pps = laneW / math.max(30, p.length + 5);
          }
          final contentW = math.max(laneW, (p.length + 30) * pps);
          return SingleChildScrollView(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: _headW,
                child: Column(children: [
                  const SizedBox(height: _rulerH),
                  ...p.tracks.map(_header),
                ]),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: hScroll,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: contentW,
                    child: Stack(children: [
                      Column(children: [
                        _ruler(contentW),
                        ...p.tracks.map((t) => _lane(t, contentW)),
                        SizedBox(
                          height: 80,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: EdgeInsets.only(left: math.max(8.0, hScrollOffset() + 8)),
                              child: OutlinedButton.icon(
                                onPressed: () => _mutate(() {
                                  final t = Track(
                                      name: 'Track ${p.tracks.length + 1}',
                                      colorIndex: p.tracks.length % C.trackColors.length);
                                  p.tracks.add(t);
                                  selTrack = t.id;
                                }),
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('Add track'),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: C.muted, side: const BorderSide(color: C.border)),
                              ),
                            ),
                          ),
                        ),
                      ]),
                      Positioned(
                        left: playhead * pps - 1,
                        top: 0,
                        bottom: 80,
                        child: IgnorePointer(child: Container(width: 2, color: Colors.white)),
                      ),
                    ]),
                  ),
                ),
              ),
            ]),
          );
        })),
        _toolbar(),
      ]),
    );
  }

  double hScrollOffset() => hScroll.hasClients ? hScroll.offset : 0;

  Widget _header(Track t) {
    final col = C.trackColors[t.colorIndex % C.trackColors.length];
    final sel = t.id == selTrack;
    return GestureDetector(
      onTap: () => setState(() => selTrack = t.id),
      onLongPress: () => _trackMenu(t),
      child: Container(
        height: _laneH,
        padding: const EdgeInsets.fromLTRB(8, 10, 4, 6),
        decoration: BoxDecoration(
          color: sel ? const Color(0xFF181C23) : const Color(0xFF12151A),
          border: Border(
            bottom: const BorderSide(color: Color(0xFF1E222A)),
            left: BorderSide(color: sel ? col : Colors.transparent, width: 3),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: col, fontWeight: FontWeight.w700, fontSize: 12)),
          const Spacer(),
          Row(children: [
            _ms('M', t.mute, C.amber, () => _mutate(() => t.mute = !t.mute)),
            const SizedBox(width: 4),
            _ms('S', t.solo, C.teal, () => _mutate(() => t.solo = !t.solo)),
          ]),
        ]),
      ),
    );
  }

  Widget _ms(String l, bool on, Color c, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 26,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? c : const Color(0xFF23272F), borderRadius: BorderRadius.circular(5)),
          child: Text(l,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: on ? C.onAccent : C.muted)),
        ),
      );

  Widget _ruler(double w) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _setPlayhead(d.localPosition.dx / pps),
        onHorizontalDragUpdate: (d) => _setPlayhead(d.localPosition.dx / pps),
        child: SizedBox(height: _rulerH, width: w, child: CustomPaint(painter: _RulerPainter(pps))),
      );

  void _setPlayhead(double t) {
    if (playing) player.pause();
    setState(() => playhead = t.clamp(0.0, math.max(0.0, p.length + 30)).toDouble());
  }

  Widget _lane(Track t, double w) {
    final col = C.trackColors[t.colorIndex % C.trackColors.length];
    final dim = t.mute || (p.tracks.any((x) => x.solo) && !t.solo);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        setState(() {
          selTrack = t.id;
          selClip = null;
        });
        _setPlayhead(d.localPosition.dx / pps);
      },
      child: Container(
        height: _laneH,
        width: w,
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF1E222A)))),
        child: Stack(children: t.clips.map((c) => _clip(t, c, col, dim)).toList()),
      ),
    );
  }

  Widget _clip(Track t, AudioClip c, Color col, bool dim) {
    final sel = c.id == selClip;
    final w = math.max(6.0, c.len * pps);
    List<double> slice = c.peaks;
    if (c.peaks.isNotEmpty && c.srcDur > 0) {
      final a = (c.inPt / c.srcDur * c.peaks.length).floor().clamp(0, c.peaks.length - 1);
      final b = (c.outPt / c.srcDur * c.peaks.length).ceil().clamp(a + 1, c.peaks.length);
      slice = c.peaks.sublist(a, b);
    }
    return Positioned(
      left: c.start * pps,
      top: 8,
      bottom: 8,
      width: w,
      child: GestureDetector(
        onTap: () => setState(() {
          selClip = c.id;
          selTrack = t.id;
        }),
        onHorizontalDragStart: sel
            ? (_) {
                _undo.add(p.encode());
                if (playing) player.pause();
              }
            : null,
        onHorizontalDragUpdate: sel
            ? (d) => setState(() {
                  c.start = math.max(0.0, c.start + d.delta.dx / pps);
                  dirty = true;
                })
            : null,
        onHorizontalDragEnd: sel ? (_) => ProjectStore.save(p) : null,
        child: Opacity(
          opacity: dim ? 0.35 : 1,
          child: Container(
            clipBehavior: Clip.hardEdge,
            padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
            decoration: BoxDecoration(
              color: col.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: sel ? Colors.white : col.withValues(alpha: 0.45), width: sel ? 2 : 1),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: col)),
              Expanded(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: WavePainter(peaks: slice, active: col, barWidth: 2),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _toolbar() {
    final tools = <(String, IconData, VoidCallback, Color)>[
      ('Insert', Icons.add_rounded, _insert, C.text),
      ('Split', Icons.content_cut_rounded, _split, C.text),
      ('Trim', Icons.crop_rounded, _trim, C.text),
      ('Volume', Icons.volume_up_rounded, _volume, C.text),
      ('Fade', Icons.trending_up_rounded, _fade, C.text),
      ('Mixer', Icons.tune_rounded, _mixer, C.text),
      ('Delete', Icons.delete_outline_rounded, _delete, C.amber),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF12151A),
        border: Border(top: BorderSide(color: Color(0xFF1E222A))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: tools
                .map((t) => InkWell(
                      onTap: t.$3,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(t.$2, color: t.$4, size: 22),
                          const SizedBox(height: 4),
                          Text(t.$1, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                        ]),
                      ),
                    ))
                .toList(),
          ),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double pps;
  _RulerPainter(this.pps);
  @override
  void paint(Canvas canvas, Size size) {
    const steps = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600];
    final step = steps.firstWhere((s) => s * pps >= 60, orElse: () => 600);
    final line = Paint()..color = C.border;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (double t = 0; t * pps < size.width; t += step) {
      final x = t * pps;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      tp.text = TextSpan(text: fmtTime(t), style: const TextStyle(color: C.muted, fontSize: 10));
      tp.layout();
      tp.paint(canvas, Offset(x + 3, 8));
    }
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), line);
  }

  @override
  bool shouldRepaint(covariant _RulerPainter o) => o.pps != pps;
}

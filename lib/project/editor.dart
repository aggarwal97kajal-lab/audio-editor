import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../core/ff.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/player.dart';
import '../widgets/waveform.dart';
import 'mixer.dart';
import 'model.dart';

const double _rulerH = 34;
const double _laneH = 64;
const double _laneGap = 10;
const double _lanesTop = _rulerH + 12;
const double _minPps = 0.5;
const double _maxPps = 600;

/// Creates a project from picked files. [ownTracks] puts each file on its own track (for mixing).
Future<Project?> createProject(BuildContext context, List<String> paths, {bool ownTracks = false, String? name}) async {
  final now = DateTime.now();
  final p = Project(name: name ?? 'Project ${now.day}-${now.month} ${now.hour}:${now.minute.toString().padLeft(2, '0')}');
  if (paths.isEmpty) {
    p.tracks.add(Track(name: 'Track 1', colorIndex: 0));
    await ProjectStore.save(p);
    return p;
  }
  final r = await runJob(context, 'Loading audio…', (prog) async {
    double t = 0;
    for (int i = 0; i < paths.length; i++) {
      final track = ownTracks || p.tracks.isEmpty
          ? Track(name: ownTracks ? baseName(paths[i]) : 'Track 1', colorIndex: p.tracks.length % C.trackColors.length)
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
  final bool autoPlay;
  const EditorScreen({super.key, required this.project, this.hint, this.autoPlay = false});
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with TickerProviderStateMixin {
  late Project p = widget.project;
  final player = AudioPlayer();
  final _tlKey = GlobalKey();
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;
  final List<String> _undo = [], _redo = [];

  // view
  double pps = 20; // pixels per second
  double viewT = 0; // time under the fixed playhead
  double vOff = 0; // vertical scroll of lanes
  double W = 0, H = 0;
  bool _fitted = false;
  double _scaleStartPps = 20;
  int _lastPointers = 1;
  late final AnimationController _fling;
  late final AnimationController _zoom;
  late final AnimationController _settle;
  double _zoomFrom = 0, _zoomTo = 0;

  // selection / playback
  String? selClip, selTrack;
  bool dirty = true, rendering = false, playing = false;
  String? mixPath;

  // clip drag
  String? _dragId;
  double _grabT = 0, _grabDy = 0, _candStart = 0;
  Offset _ptr = Offset.zero;
  int _hoverLane = 0;
  double? _snapT;
  List<double> _snapTargets = [];
  Timer? _edgeTimer;
  int _edgeDir = 0;
  bool _edgeArmed = false; // auto-scroll only after the finger has left the edge once
  String? _settleId;
  double _settleDy = 0;

  // trim handles
  double _tStart = 0, _tIn = 0, _tOut = 0, _tAcc = 0;
  bool _trimming = false;

  @override
  void initState() {
    super.initState();
    selTrack = p.tracks.isNotEmpty ? p.tracks.first.id : null;
    _fling = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        final v = _fling.value;
        if (v < 0 || v > _maxT) _fling.stop();
        setState(() => viewT = v.clamp(0.0, _maxT).toDouble());
      });
    _zoom = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
      ..addListener(() {
        setState(() => pps = _zoomFrom + (_zoomTo - _zoomFrom) * Curves.easeOutCubic.transform(_zoom.value));
      });
    _settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 240))
      ..addListener(() => setState(() {}))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) _settleId = null;
      });
    _posSub = player.positionStream.listen((d) {
      if (playing && mounted) setState(() => viewT = d.inMilliseconds / 1000);
    });
    _stateSub = player.playerStateStream.listen((s) {
      final done = s.processingState == ProcessingState.completed;
      if (done) player.pause();
      final pl = s.playing && !done;
      if (mounted && pl != playing) setState(() => playing = pl);
    });
    _scheduleRender(delayMs: 0);
    _upgradePeaks();
    if (widget.autoPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _togglePlay();
      });
    }
    if (widget.hint != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.hint!)));
      });
    }
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _stateSub?.cancel();
    _edgeTimer?.cancel();
    _renderDebounce?.cancel();
    if (_renderSession != null) ffCancel(_renderSession!);
    _fling.dispose();
    _zoom.dispose();
    _settle.dispose();
    player.dispose();
    ProjectStore.save(p);
    super.dispose();
  }

  /// Projects made before the detailed waveform have ~400 values per file; rebuild those once.
  Future<void> _upgradePeaks() async {
    final done = <String, List<double>>{};
    for (final t in p.tracks) {
      for (final c in t.clips) {
        if (c.peaks.length >= c.srcDur * 10) continue;
        final pk = done[c.path] ??= await FF.clipPeaks(c.path, c.srcDur);
        if (!mounted) return;
        setState(() => c.peaks = pk);
      }
    }
    if (done.isNotEmpty) ProjectStore.save(p);
  }

  // ---------- geometry ----------
  double get _maxT => math.max(1.0, p.length);
  double xOf(double t) => W / 2 + (t - viewT) * pps;
  double tAt(double x) => viewT + (x - W / 2) / pps;
  double laneTop(int i) => _lanesTop + i * (_laneH + _laneGap) - vOff;
  int laneAt(double y) => ((y + vOff - _lanesTop) / (_laneH + _laneGap)).floor().clamp(0, p.tracks.length);
  double get _maxVOff => math.max(0.0, _lanesTop + (p.tracks.length + 1) * (_laneH + _laneGap) - H + 16);
  Color _col(Track t) => C.trackColors[t.colorIndex % C.trackColors.length];

  Offset _toLocal(Offset global) {
    final box = _tlKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? global : box.globalToLocal(global);
  }

  (Track, AudioClip)? _findClip(String? id) {
    if (id == null) return null;
    for (final t in p.tracks) {
      for (final c in t.clips) {
        if (c.id == id) return (t, c);
      }
    }
    return null;
  }

  (Track, AudioClip)? get clipSel => _findClip(selClip);
  Track? get track => p.tracks.where((t) => t.id == selTrack).firstOrNull;

  // ---------- history ----------
  void _pushUndo() {
    _undo.add(p.encode());
    if (_undo.length > 50) _undo.removeAt(0);
    _redo.clear();
  }

  void _mutate(VoidCallback f) {
    _pushUndo();
    if (playing) player.pause();
    setState(() {
      f();
      dirty = true;
    });
    ProjectStore.save(p);
    _scheduleRender();
  }

  void _restore(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    if (playing) player.pause();
    HapticFeedback.selectionClick();
    to.add(p.encode());
    setState(() {
      p = Project.decode(from.removeLast());
      dirty = true;
      if (clipSel == null) selClip = null;
    });
    ProjectStore.save(p);
    _scheduleRender();
  }

  void _toast(String s) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  // ---------- zoom ----------
  void _animateZoom(double factor) {
    HapticFeedback.selectionClick();
    _zoomFrom = pps;
    _zoomTo = (pps * factor).clamp(_minPps, _maxPps).toDouble();
    _zoom.forward(from: 0);
  }

  // ---------- playback ----------
  // The mix is rebuilt in the background shortly after every edit, so Play starts instantly.
  int _renderGen = 0;
  Timer? _renderDebounce;
  Future<void>? _renderFuture;
  int? _renderSession;

  void _scheduleRender({int delayMs = 350}) {
    _renderDebounce?.cancel();
    _renderDebounce = Timer(Duration(milliseconds: delayMs), () => _renderFuture = _renderMix());
  }

  Future<void> _renderMix() async {
    final gen = ++_renderGen;
    if (_renderSession != null) {
      ffCancel(_renderSession!);
      _renderSession = null;
    }
    if (p.clipCount == 0) return;
    final out = await FF.tempPath('preview', 'wav');
    final args = buildMixArgs(p, out, ['-c:a', 'pcm_s16le']);
    if (args == null) return;
    final (id, fut) = await ffStart(args);
    _renderSession = id;
    final r = await fut;
    if (_renderSession == id) _renderSession = null;
    if (gen != _renderGen || !r.ok || !mounted) {
      try {
        File(out).deleteSync();
      } catch (_) {}
      return;
    }
    final old = mixPath;
    if (!playing) {
      try {
        await player.setFilePath(out);
      } catch (_) {}
    }
    mixPath = out;
    dirty = false;
    if (old != null && old != out && !playing) {
      try {
        File(old).deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _togglePlay() async {
    if (playing) {
      await player.pause();
      return;
    }
    _fling.stop();
    if (p.clipCount == 0) {
      _toast('Add some audio first');
      return;
    }
    if (p.tracks.every((t) => t.mute || t.clips.isEmpty) || buildMixArgs(p, '/dev/null', const []) == null) {
      _toast('All tracks are muted');
      return;
    }
    if (dirty || mixPath == null) {
      // only happens if Play is tapped right after an edit
      setState(() => rendering = true);
      _renderDebounce?.cancel();
      for (int i = 0; i < 3 && mounted && (dirty || mixPath == null); i++) {
        _renderFuture = _renderMix();
        await _renderFuture;
      }
      if (!mounted) return;
      setState(() => rendering = false);
      if (dirty || mixPath == null) {
        showError(context, 'Could not prepare the preview. Try again.');
        return;
      }
    }
    if (viewT >= p.length - 0.05) setState(() => viewT = 0);
    HapticFeedback.lightImpact();
    await player.seek(Duration(milliseconds: (viewT * 1000).round()));
    player.play();
  }

  // ---------- timeline gestures ----------
  void _onScaleStart(ScaleStartDetails d) {
    _fling.stop();
    _zoom.stop();
    if (playing) player.pause();
    _scaleStartPps = pps;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    _lastPointers = d.pointerCount;
    setState(() {
      if (d.pointerCount >= 2) {
        pps = (_scaleStartPps * d.scale).clamp(_minPps, _maxPps).toDouble();
      } else {
        viewT = (viewT - d.focalPointDelta.dx / pps).clamp(0.0, _maxT).toDouble();
        vOff = (vOff - d.focalPointDelta.dy).clamp(0.0, _maxVOff).toDouble();
      }
    });
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (_lastPointers != 1) return;
    final vx = d.velocity.pixelsPerSecond.dx;
    if (vx.abs() < 150) return;
    _fling.value = viewT;
    _fling.animateWith(FrictionSimulation(0.12, viewT, -vx / pps));
  }

  void _onTapUp(TapUpDetails d) {
    final i = laneAt(d.localPosition.dy);
    setState(() {
      selClip = null;
      if (i < p.tracks.length) selTrack = p.tracks[i].id;
    });
  }

  // ---------- clip drag (long press) ----------
  void _dragStart(Track t, AudioClip c, Offset global) {
    if (playing) player.pause();
    _fling.stop();
    HapticFeedback.mediumImpact();
    _pushUndo();
    final local = _toLocal(global);
    final li = p.tracks.indexOf(t);
    _snapTargets = <double>[
      0.0,
      for (final tr in p.tracks)
        for (final o in tr.clips)
          if (o.id != c.id) ...[o.start, o.end],
    ];
    _edgeArmed = false;
    _edgeDir = 0;
    setState(() {
      _dragId = c.id;
      selClip = c.id;
      selTrack = t.id;
      _grabT = tAt(local.dx) - c.start;
      _grabDy = local.dy - laneTop(li);
      _ptr = local;
      _candStart = c.start;
      _hoverLane = li;
    });
  }

  void _dragMove(Offset global) {
    _ptr = _toLocal(global);
    const zone = 36.0;
    if (!_edgeArmed && _ptr.dx > zone + 24 && _ptr.dx < W - zone - 24) _edgeArmed = true;
    final dir = !_edgeArmed ? 0 : (_ptr.dx < zone ? -1 : (_ptr.dx > W - zone ? 1 : 0));
    if (dir != _edgeDir) {
      _edgeDir = dir;
      _edgeTimer?.cancel();
      _edgeTimer = dir == 0
          ? null
          : Timer.periodic(const Duration(milliseconds: 16), (_) {
              // gentle: about 250 px per second
              viewT = (viewT + _edgeDir * 4 / pps).clamp(0.0, _maxT + 60).toDouble();
              _updateCand();
            });
    }
    _updateCand();
  }

  double? _snap(double t, List<double> targets, double thr) {
    double? best;
    for (final s in targets) {
      if ((s - t).abs() <= thr && (best == null || (s - t).abs() < (best - t).abs())) best = s;
    }
    return best;
  }

  void _updateCand() {
    final dc = _findClip(_dragId);
    if (dc == null) return;
    final c = dc.$2;
    double raw = math.max(0.0, tAt(_ptr.dx) - _grabT);
    final thr = 10 / pps;
    final targets = <double>[..._snapTargets, viewT];
    final s1 = _snap(raw, targets, thr);
    final s2 = _snap(raw + c.len, targets, thr);
    double? snapT;
    if (s1 != null && (s2 == null || (s1 - raw).abs() <= (s2 - raw - c.len).abs())) {
      raw = s1;
      snapT = s1;
    } else if (s2 != null) {
      raw = math.max(0.0, s2 - c.len);
      snapT = s2;
    }
    if (snapT != null && snapT != _snapT) HapticFeedback.selectionClick();
    final lane = laneAt(_ptr.dy - _grabDy + _laneH / 2);
    if (lane != _hoverLane) HapticFeedback.selectionClick();
    setState(() {
      _candStart = raw;
      _snapT = snapT;
      _hoverLane = lane;
    });
  }

  void _dragEnd() {
    _edgeTimer?.cancel();
    _edgeTimer = null;
    _edgeDir = 0;
    final dc = _findClip(_dragId);
    if (dc == null) {
      setState(() => _dragId = null);
      return;
    }
    final (from, c) = dc;
    final ghostTop = _ptr.dy - _grabDy;
    setState(() {
      Track to;
      if (_hoverLane >= p.tracks.length) {
        to = Track(name: 'Track ${p.tracks.length + 1}', colorIndex: p.tracks.length % C.trackColors.length);
        p.tracks.add(to);
      } else {
        to = p.tracks[_hoverLane];
      }
      if (to != from) {
        from.clips.remove(c);
        to.clips.add(c);
      }
      c.start = _candStart;
      selTrack = to.id;
      _settleId = c.id;
      _settleDy = ghostTop - laneTop(p.tracks.indexOf(to));
      _dragId = null;
      _snapT = null;
      dirty = true;
    });
    HapticFeedback.lightImpact();
    _settle.forward(from: 0);
    ProjectStore.save(p);
    _scheduleRender();
  }

  // ---------- trim handles ----------
  String? _trimClipId;
  bool _trimLeftSide = true;

  void _trimBegin(AudioClip c, bool left) {
    _trimClipId = c.id;
    _trimLeftSide = left;
    if (playing) player.pause();
    _pushUndo();
    HapticFeedback.selectionClick();
    setState(() => _trimming = true);
    _tStart = c.start;
    _tIn = c.inPt;
    _tOut = c.outPt;
    _tAcc = 0;
  }

  void _trimLeft(AudioClip c, double dx) {
    _tAcc += dx / pps;
    double newIn = (_tIn + _tAcc).clamp(0.0, _tOut - 0.1).toDouble();
    if (_tStart + (newIn - _tIn) < 0) newIn = _tIn - _tStart;
    double newStart = _tStart + (newIn - _tIn);
    final s = _snap(newStart, <double>[viewT, 0.0], 10 / pps);
    if (s != null) {
      final ni = _tIn + (s - _tStart);
      if (ni >= 0 && ni < _tOut - 0.1) {
        newIn = ni;
        newStart = s;
      }
    }
    if (s != null && s != _snapT) HapticFeedback.selectionClick();
    setState(() {
      c.inPt = newIn;
      c.start = newStart;
      _snapT = s;
      dirty = true;
    });
  }

  void _trimRight(AudioClip c, double dx) {
    _tAcc += dx / pps;
    double newOut = (_tOut + _tAcc).clamp(_tIn + 0.1, c.srcDur).toDouble();
    final s = _snap(c.start + (newOut - c.inPt), <double>[viewT], 10 / pps);
    if (s != null) {
      final no = c.inPt + (s - c.start);
      if (no <= c.srcDur && no > c.inPt + 0.1) newOut = no;
    }
    if (s != null && s != _snapT) HapticFeedback.selectionClick();
    setState(() {
      c.outPt = newOut;
      _snapT = s;
      dirty = true;
    });
  }

  void _trimEnd() {
    setState(() {
      _trimming = false;
      _snapT = null;
    });
    ProjectStore.save(p);
    _scheduleRender();
  }

  // ---------- tools ----------
  Future<void> _addAudio() async {
    final paths = await pickAudio(multi: true);
    if (paths.isEmpty || !mounted) return;
    bool push = false;
    final t0 = track ?? (p.tracks.isNotEmpty ? p.tracks.first : null);
    final hasLater = t0 != null && t0.clips.any((c) => c.end > viewT + 0.01);
    if (hasLater) {
      final choice = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: C.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 10),
            Container(
                width: 40, height: 5, decoration: BoxDecoration(color: C.border, borderRadius: BorderRadius.circular(3))),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Add at the playhead', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.call_split_rounded, color: C.accent),
              title: const Text('Insert & push the rest later'),
              subtitle: const Text('Cuts at the playhead and makes room', style: TextStyle(color: C.muted)),
              onTap: () => Navigator.pop(ctx, true),
            ),
            ListTile(
              leading: const Icon(Icons.layers_rounded, color: C.accent),
              title: const Text('Overlay on this track'),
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
      final t = t0 ?? Track(name: 'Track 1');
      if (!p.tracks.contains(t)) p.tracks.add(t);
      final total = clips.fold(0.0, (a, c) => a + c.len);
      if (push) {
        for (final c in t.clips.where((c) => c.start < viewT && c.end > viewT).toList()) {
          t.clips.add(_splitClip(c, viewT));
        }
        for (final c in t.clips) {
          if (c.start >= viewT - 0.001) c.start += total;
        }
      }
      double at = viewT;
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
    var s = clipSel;
    if (s == null) {
      // nothing selected: split whatever is under the playhead, active track first
      final order = <Track>[if (track != null) track!, ...p.tracks];
      for (final t in order) {
        final hit = t.clips.where((c) => c.start < viewT && c.end > viewT).firstOrNull;
        if (hit != null) {
          s = (t, hit);
          break;
        }
      }
    }
    if (s == null) {
      _toast('Put the playhead over a clip');
      return;
    }
    final (t, c) = s;
    if (viewT <= c.start + 0.05 || viewT >= c.end - 0.05) {
      _toast('Move the playhead inside the clip');
      return;
    }
    HapticFeedback.mediumImpact();
    _mutate(() {
      final r = _splitClip(c, viewT);
      t.clips.add(r);
      selClip = r.id;
    });
  }

  void _delete() {
    final s = clipSel;
    if (s == null) return;
    HapticFeedback.mediumImpact();
    _mutate(() {
      s.$1.clips.remove(s.$2);
      selClip = null;
    });
  }

  void _duplicate() {
    final s = clipSel;
    if (s == null) return;
    final c = s.$2;
    _mutate(() {
      final d = AudioClip(
          path: c.path,
          start: c.end,
          inPt: c.inPt,
          outPt: c.outPt,
          srcDur: c.srcDur,
          gainDb: c.gainDb,
          fadeIn: c.fadeIn,
          fadeOut: c.fadeOut,
          peaks: c.peaks);
      s.$1.clips.add(d);
      selClip = d.id;
    });
  }

  Future<void> _trimDialog() async {
    final s = clipSel;
    if (s == null) return;
    final c = s.$2;
    RangeValues v = RangeValues(c.inPt, c.outPt);
    final res = await _dialog<RangeValues>('Trim precisely', (set) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 60,
          child: CustomPaint(
            size: Size.infinite,
            painter: WavePainter(peaks: c.peaks, selStart: v.start / c.srcDur, selEnd: v.end / c.srcDur, barWidth: 2),
          ),
        ),
        const SizedBox(height: 8),
        RangeSlider(
          values: v,
          min: 0,
          max: c.srcDur,
          onChanged: (n) {
            if (n.end - n.start >= 0.1) set(() => v = n);
          },
        ),
        Text(
            '${fmtTime(v.start, tenths: true)}  →  ${fmtTime(v.end, tenths: true)}   (${fmtTime(v.end - v.start, tenths: true)})',
            style: const TextStyle(color: C.muted)),
      ]);
    }, () => v);
    if (res == null) return;
    _mutate(() {
      c.start = math.max(0.0, c.start + res.start - c.inPt);
      c.inPt = res.start;
      c.outPt = res.end;
    });
  }

  Future<void> _volume() async {
    final s = clipSel;
    if (s == null) return;
    final c = s.$2;
    double g = c.gainDb;
    final res = await _dialog<double>('Clip volume', (set) {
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
    if (res != null) _mutate(() => c.gainDb = res);
  }

  Future<void> _fade(bool fadeIn) async {
    final s = clipSel;
    if (s == null) return;
    final c = s.$2;
    final maxF = math.max(0.1, math.min(10.0, c.len / 2));
    double v = math.min(fadeIn ? c.fadeIn : c.fadeOut, maxF);
    final res = await _dialog<double>(fadeIn ? 'Fade in' : 'Fade out', (set) {
      return SliderRow(
          text: 'Length',
          valueText: v == 0 ? 'Off' : '${v.toStringAsFixed(1)}s',
          value: v,
          min: 0,
          max: maxF,
          onChanged: (n) => set(() => v = n));
    }, () => v);
    if (res == null) return;
    _mutate(() {
      if (fadeIn) {
        c.fadeIn = res;
      } else {
        c.fadeOut = res;
      }
    });
  }

  Future<void> _mixer() async {
    if (playing) await player.pause();
    if (!mounted) return;
    _pushUndo();
    await Navigator.push(context, MaterialPageRoute(builder: (_) => MixerScreen(project: p)));
    setState(() => dirty = true);
    ProjectStore.save(p);
    _scheduleRender(delayMs: 0);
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
    if (p.clipCount == 0) {
      _toast('Nothing to export yet');
      return;
    }
    final opts = await showSaveSheet(context, p.name, title: 'Export mix');
    if (opts == null || !mounted) return;
    final out = await FF.outPath(opts.name, opts.format);
    final args = buildMixArgs(p, out, opts.codecArgs());
    if (args == null) {
      _toast('All tracks are muted');
      return;
    }
    if (!mounted) return;
    final r = await runJob(context, 'Mixing & exporting…', (prog) => FF.run(args, totalSec: p.length, onProgress: prog));
    if (!mounted) return;
    r.ok ? showSaved(context, [out]) : showError(context, 'Export failed.', r.log);
  }

  Future<String?> _ask(String title, String initial) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.surface,
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save'))],
      ),
    );
  }

  Future<void> _rename() async {
    final n = await _ask('Project name', p.name);
    if (n != null && n.trim().isNotEmpty) _mutate(() => p.name = n.trim());
  }

  Future<void> _trackMenu(Track t) async {
    HapticFeedback.selectionClick();
    final a = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(t.name, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _col(t))),
          ),
          ListTile(
              leading: Icon(t.mute ? Icons.volume_up_rounded : Icons.volume_off_rounded),
              title: Text(t.mute ? 'Unmute track' : 'Mute track'),
              onTap: () => Navigator.pop(ctx, 'mute')),
          ListTile(
              leading: const Icon(Icons.headphones_rounded),
              title: Text(t.solo ? 'Stop solo' : 'Solo (hear only this track)'),
              onTap: () => Navigator.pop(ctx, 'solo')),
          ListTile(
              leading: const Icon(Icons.edit_rounded), title: const Text('Rename'), onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(
              leading: const Icon(Icons.palette_rounded),
              title: const Text('Change colour'),
              onTap: () => Navigator.pop(ctx, 'color')),
          ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: C.amber),
              title: const Text('Delete track'),
              onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!mounted || a == null) return;
    switch (a) {
      case 'mute':
        _mutate(() => t.mute = !t.mute);
      case 'solo':
        _mutate(() => t.solo = !t.solo);
      case 'color':
        _mutate(() => t.colorIndex = (t.colorIndex + 1) % C.trackColors.length);
      case 'delete':
        _mutate(() {
          p.tracks.remove(t);
          if (selTrack == t.id) selTrack = p.tracks.isNotEmpty ? p.tracks.first.id : null;
          selClip = null;
        });
      case 'rename':
        final n = await _ask('Track name', t.name);
        if (n != null && n.trim().isNotEmpty) _mutate(() => t.name = n.trim());
    }
  }

  // ---------- UI ----------
  Widget _exportBtn() => PressScale(
        onTap: _export,
        scale: 0.92,
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: C.accentGrad,
            boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 7))],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.center,
              colors: [Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)],
            ),
          ),
          child: const Text('Export', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final hasSel = clipSel != null;
    return Scaffold(
      backgroundColor: C.bg,
      body: Stack(children: [
        const Positioned.fill(child: Aurora(colors: [Color(0x40FF4A6E), Color(0x407B5CFF), Color(0x202EE6F0)])),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
              child: Row(children: [
                GlassIconButton(Icons.arrow_back_ios_new_rounded, size: 42, onTap: () => Navigator.maybePop(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: _rename,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      Text('Saved · ${p.tracks.length} track${p.tracks.length == 1 ? '' : 's'}',
                          style: const TextStyle(color: C.muted, fontSize: 11)),
                    ]),
                  ),
                ),
                GlassIconButton(Icons.undo_rounded, size: 38, onTap: _undo.isEmpty ? null : () => _restore(_undo, _redo)),
                const SizedBox(width: 6),
                GlassIconButton(Icons.redo_rounded, size: 38, onTap: _redo.isEmpty ? null : () => _restore(_redo, _undo)),
                const SizedBox(width: 8),
                _exportBtn(),
              ]),
            ),
            Expanded(child: _timeline()),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Glass(
                radius: 28,
                padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
                child: Row(children: [
                  SizedBox(
                    width: 100,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(fmtTime(viewT, tenths: true),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                      Text('of ${fmtTime(p.length, tenths: true)}', style: const TextStyle(color: C.muted, fontSize: 11)),
                    ]),
                  ),
                  const Spacer(),
                  PlayCircle(playing: playing, busy: rendering, size: 60, onTap: _togglePlay),
                  const Spacer(),
                  SizedBox(
                    width: 100,
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      GlassIconButton(Icons.remove_rounded, size: 38, onTap: () => _animateZoom(1 / 1.8)),
                      const SizedBox(width: 6),
                      GlassIconButton(Icons.add_rounded, size: 38, onTap: () => _animateZoom(1.8)),
                    ]),
                  ),
                ]),
              ),
            ),
            _toolbar(hasSel),
          ]),
        ),
      ]),
    );
  }

  Widget _timeline() {
    return LayoutBuilder(builder: (ctx, box) {
      W = box.maxWidth;
      H = box.maxHeight;
      if (!_fitted && W > 0) {
        _fitted = true;
        pps = (W * 0.8 / math.max(10.0, p.length)).clamp(_minPps, _maxPps).toDouble();
        viewT = 0;
      }
      final kids = <Widget>[];
      final laneCount = p.tracks.length + (_dragId != null ? 1 : 0);
      for (int i = 0; i < laneCount; i++) {
        final hover = _dragId != null && _hoverLane == i;
        final active = i < p.tracks.length && p.tracks[i].id == selTrack;
        kids.add(Positioned(
          key: ValueKey('lane$i'),
          left: 0,
          right: 0,
          top: laneTop(i) - 3,
          height: _laneH + 6,
          child: IgnorePointer(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              decoration: BoxDecoration(
                color: hover
                    ? C.accent.withValues(alpha: 0.10)
                    : (active ? const Color(0x0CFFFFFF) : const Color(0x05FFFFFF)),
                border: hover ? Border.all(color: C.accent.withValues(alpha: 0.5)) : null,
              ),
              child: i >= p.tracks.length
                  ? const Center(child: Text('Drop here for a new track', style: TextStyle(color: C.muted, fontSize: 12)))
                  : null,
            ),
          ),
        ));
      }
      final anySolo = p.tracks.any((t) => t.solo);
      final draggedKids = <Widget>[]; // painted after everything else so it is always on top
      for (int i = 0; i < p.tracks.length; i++) {
        final t = p.tracks[i];
        final dim = t.mute || (anySolo && !t.solo);
        for (final c in t.clips) {
          final dragging = c.id == _dragId;
          final w = math.max(8.0, c.len * pps);
          final left = xOf(dragging ? _candStart : c.start);
          double top = dragging ? _ptr.dy - _grabDy : laneTop(i);
          if (!dragging && c.id == _settleId) {
            top += _settleDy * (1 - Curves.easeOutCubic.transform(_settle.value));
          }
          if (!dragging && (left > W + 40 || left + w < -40)) continue;
          (dragging ? draggedKids : kids).add(Positioned(
            key: ValueKey('clip${c.id}'),
            left: left,
            top: top,
            width: w,
            height: _laneH,
            child: _clipWidget(t, c, _col(t), dim: dim, lifted: dragging),
          ));
        }
      }
      for (int i = 0; i < p.tracks.length; i++) {
        final t = p.tracks[i];
        kids.add(Positioned(
          key: ValueKey('chip${t.id}'),
          left: 6,
          top: laneTop(i) - 12,
          child: GestureDetector(
            onTap: () => _trackMenu(t),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                  color: const Color(0xE60A0F2C),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _col(t).withValues(alpha: 0.4))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 6, height: 6, decoration: BoxDecoration(color: _col(t), shape: BoxShape.circle)),
                const SizedBox(width: 5),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: Text(t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                ),
                if (t.mute) ...[const SizedBox(width: 4), const Icon(Icons.volume_off_rounded, size: 11, color: C.amber)],
                if (t.solo) ...[const SizedBox(width: 4), const Icon(Icons.headphones_rounded, size: 11, color: C.teal)],
              ]),
            ),
          ),
        ));
      }
      kids.addAll(draggedKids);
      if (p.clipCount == 0 && _dragId == null) {
        kids.add(const Positioned.fill(
          key: ValueKey('empty'),
          child: IgnorePointer(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.graphic_eq_rounded, size: 44, color: C.border),
                SizedBox(height: 10),
                Text('Tap  + Add  to start', style: TextStyle(color: C.muted)),
              ]),
            ),
          ),
        ));
      }
      if (_snapT != null) {
        kids.add(Positioned(
          key: const ValueKey('snap'),
          left: xOf(_snapT!) - 0.75,
          top: _rulerH,
          bottom: 0,
          child: IgnorePointer(child: Container(width: 1.5, color: C.teal)),
        ));
      }
      final tip = _tooltip();
      if (tip != null) kids.add(tip);
      kids.add(Positioned(
        key: const ValueKey('ruler'),
        left: 0,
        right: 0,
        top: 0,
        height: _rulerH,
        child: IgnorePointer(child: CustomPaint(painter: _RulerPainter(viewT: viewT, pps: pps))),
      ));
      kids.add(Positioned(
        key: const ValueKey('playhead'),
        left: W / 2 - 9,
        top: _rulerH - 14,
        bottom: 0,
        width: 18,
        child: IgnorePointer(
          child: Column(children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                border: Border.all(color: C.accent, width: 3),
                boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.8), blurRadius: 14)],
              ),
            ),
            Expanded(
              child: Container(
                width: 2,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white, Colors.white.withValues(alpha: 0.15)],
                  ),
                  boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.5), blurRadius: 10)],
                ),
              ),
            ),
          ]),
        ),
      ));
      return GestureDetector(
        key: _tlKey,
        behavior: HitTestBehavior.opaque,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        onScaleEnd: _onScaleEnd,
        onTapUp: _onTapUp,
        child: ClipRect(child: Stack(clipBehavior: Clip.none, children: kids)),
      );
    });
  }

  String _fmt2(double t) {
    final m = t ~/ 60;
    final s = t - m * 60;
    return '$m:${s.toStringAsFixed(2).padLeft(5, '0')}';
  }

  /// Small white label that follows a clip while it is moved or trimmed.
  Widget? _tooltip() {
    String? text;
    double? x, y;
    if (_dragId != null) {
      final dc = _findClip(_dragId);
      if (dc == null) return null;
      final lane = _hoverLane >= p.tracks.length ? 'New track' : 'Track ${_hoverLane + 1}';
      text = '$lane · ${_fmt2(_candStart)}';
      x = xOf(_candStart);
      y = _ptr.dy - _grabDy - 34;
    } else if (_trimming && _trimClipId != null) {
      final dc = _findClip(_trimClipId);
      if (dc == null) return null;
      final (t, c) = dc;
      text = _trimLeftSide ? 'Start trim ${_fmt2(c.inPt)}' : 'End trim ${_fmt2(c.outPt)}';
      x = xOf(_trimLeftSide ? c.start : c.end) - (_trimLeftSide ? 0 : 120);
      y = laneTop(p.tracks.indexOf(t)) - 34;
    }
    if (text == null) return null;
    return Positioned(
      key: const ValueKey('tooltip'),
      left: x!.clamp(4.0, math.max(4.0, W - 160)),
      top: math.max(_rulerH + 2, y!),
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Text(text,
              style: const TextStyle(
                  color: C.bg, fontWeight: FontWeight.w800, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
        ),
      ),
    );
  }

  Widget _clipWidget(Track t, AudioClip c, Color col, {required bool dim, required bool lifted}) {
    final sel = c.id == selClip;
    List<double> slice = c.peaks;
    if (c.peaks.isNotEmpty && c.srcDur > 0) {
      final a = (c.inPt / c.srcDur * c.peaks.length).floor().clamp(0, c.peaks.length - 1);
      final b = (c.outPt / c.srcDur * c.peaks.length).ceil().clamp(a + 1, c.peaks.length);
      slice = c.peaks.sublist(a, b);
    }
    final w = c.len * pps;
    final body = TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.scale(scaleY: 0.6 + 0.4 * v, child: child),
      ),
      child: AnimatedScale(
        scale: lifted ? 1.05 : 1,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: dim ? 0.35 : (lifted ? 0.92 : 1),
          duration: const Duration(milliseconds: 160),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            clipBehavior: Clip.antiAlias,
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0)],
              ),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.lerp(col, Colors.white, 0.08)!, Color.lerp(col, Colors.black, 0.25)!],
              ),
              border: Border.all(color: sel ? Colors.white : Colors.white.withValues(alpha: 0.12), width: sel ? 2 : 1),
              boxShadow: [
                if (lifted) const BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 10)),
                if (sel && !lifted) BoxShadow(color: col.withValues(alpha: 0.45), blurRadius: 14),
              ],
            ),
            child: Stack(children: [
              Positioned.fill(
                top: 4,
                bottom: 14,
                left: 2,
                right: 2,
                child: CustomPaint(
                    painter: WavePainter(peaks: slice, active: Colors.white.withValues(alpha: 0.85), barWidth: 2)),
              ),
              if (c.fadeIn > 0 || c.fadeOut > 0)
                Positioned.fill(child: CustomPaint(painter: _FadePainter(c.fadeIn * pps, c.fadeOut * pps))),
              Positioned(
                left: sel ? 20 : 6,
                right: sel ? 20 : 4,
                bottom: 2,
                child: Text(c.name,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: Color(0xDDFFFFFF))),
              ),
              if (sel && !lifted && w > 30) ...[
                Positioned(left: 0, top: 0, bottom: 0, child: _handle(c, true)),
                Positioned(right: 0, top: 0, bottom: 0, child: _handle(c, false)),
              ],
            ]),
          ),
        ),
      ),
    );
    return RawGestureDetector(
      gestures: {
        TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(),
          (r) {
            r.onTap = () {
              HapticFeedback.selectionClick();
              setState(() {
                selClip = c.id;
                selTrack = t.id;
              });
            };
          },
        ),
        LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 280)),
          (r) {
            r.onLongPressStart = (d) => _dragStart(t, c, d.globalPosition);
            r.onLongPressMoveUpdate = (d) => _dragMove(d.globalPosition);
            r.onLongPressEnd = (_) => _dragEnd();
          },
        ),
        // a selected clip can be grabbed and moved straight away, in any direction
        if (sel)
          PanGestureRecognizer: GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
            () => PanGestureRecognizer(),
            (r) {
              r.dragStartBehavior = DragStartBehavior.down;
              r.onStart = (d) => _dragStart(t, c, d.globalPosition);
              r.onUpdate = (d) => _dragMove(d.globalPosition);
              r.onEnd = (_) => _dragEnd();
              r.onCancel = () {
                if (_dragId != null) _dragEnd();
              };
            },
          ),
      },
      child: body,
    );
  }

  Widget _handle(AudioClip c, bool left) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _trimBegin(c, left),
        onHorizontalDragUpdate: (d) => left ? _trimLeft(c, d.delta.dx) : _trimRight(c, d.delta.dx),
        onHorizontalDragEnd: (_) => _trimEnd(),
        child: Container(
          width: 18,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.horizontal(
              left: Radius.circular(left ? 7 : 0),
              right: Radius.circular(left ? 0 : 7),
            ),
          ),
          child: Icon(left ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
              size: 16, color: _trimming ? C.accent : const Color(0xFF2A2F38)),
        ),
      );

  Widget _toolbar(bool hasSel) {
    final tools = <(String, IconData, VoidCallback, bool, Color)>[
      ('Split', Icons.content_cut_rounded, _split, false, C.text),
      ('Copy', Icons.copy_rounded, _duplicate, true, C.text),
      ('Trim', Icons.crop_rounded, _trimDialog, true, C.text),
      ('Volume', Icons.volume_up_rounded, _volume, true, C.text),
      ('Fade In', Icons.trending_up_rounded, () => _fade(true), true, C.text),
      ('Fade Out', Icons.trending_down_rounded, () => _fade(false), true, C.text),
      ('Mixer', Icons.tune_rounded, _mixer, false, C.text),
      ('Delete', Icons.delete_outline_rounded, _delete, true, C.amber),
    ];
    return SizedBox(
      height: 82,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        children: [
          PressScale(
            onTap: _addAudio,
            scale: 0.92,
            child: Container(
              height: 58,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: glassDecoration(radius: 18, tint: C.accent, borderColor: C.accent.withValues(alpha: 0.5)),
              child: const Row(children: [
                Icon(Icons.add_rounded, color: Color(0xFFFF8A9A)),
                SizedBox(width: 6),
                Text('Add', style: TextStyle(color: Color(0xFFFF8A9A), fontWeight: FontWeight.w800, fontSize: 14)),
              ]),
            ),
          ),
          ...tools.map((t) {
            final enabled = !t.$4 || hasSel;
            return Padding(
              padding: const EdgeInsets.only(left: 8),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                opacity: enabled ? 1 : 0.32,
                child: PressScale(
                  onTap: enabled
                      ? () {
                          HapticFeedback.selectionClick();
                          t.$3();
                        }
                      : null,
                  scale: 0.9,
                  child: Container(
                    width: 62,
                    height: 58,
                    decoration: glassDecoration(radius: 18),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(t.$2, color: t.$5, size: 20),
                      const SizedBox(height: 4),
                      Text(t.$1, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _FadePainter extends CustomPainter {
  final double inW, outW;
  _FadePainter(this.inW, this.outW);
  @override
  void paint(Canvas canvas, Size s) {
    final shade = Paint()..color = const Color(0x66000000);
    final line = Paint()
      ..color = Colors.white70
      ..strokeWidth = 1.2;
    if (inW > 0) {
      final w = math.min(inW, s.width);
      canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(w, 0)
            ..lineTo(0, s.height)
            ..close(),
          shade);
      canvas.drawLine(Offset(0, s.height), Offset(w, 0), line);
    }
    if (outW > 0) {
      final w = math.min(outW, s.width);
      canvas.drawPath(
          Path()
            ..moveTo(s.width, 0)
            ..lineTo(s.width - w, 0)
            ..lineTo(s.width, s.height)
            ..close(),
          shade);
      canvas.drawLine(Offset(s.width - w, 0), Offset(s.width, s.height), line);
    }
  }

  @override
  bool shouldRepaint(covariant _FadePainter o) => o.inW != inW || o.outW != outW;
}

class _RulerPainter extends CustomPainter {
  final double viewT, pps;
  _RulerPainter({required this.viewT, required this.pps});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xB3060918));
    const steps = [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 15.0, 30.0, 60.0, 120.0, 300.0, 600.0, 1200.0];
    final major = steps.firstWhere((s) => s * pps >= 70, orElse: () => 1200.0);
    final minor = major / ((major == 15 || major == 30 || major == 60 || major == 120) ? 6 : 5);
    final t0 = viewT - size.width / 2 / pps;
    final t1 = viewT + size.width / 2 / pps;
    final tick = Paint()
      ..color = const Color(0xFF3A404B)
      ..strokeWidth = 1;
    final majorTick = Paint()
      ..color = const Color(0xFF6B7280)
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    int k = (math.max(0.0, t0) / minor).floor();
    while (k * minor <= t1) {
      final t = k * minor;
      k++;
      final x = size.width / 2 + (t - viewT) * pps;
      final r = t / major;
      final isMajor = (r - r.round()).abs() < 1e-6;
      canvas.drawLine(Offset(x, size.height - (isMajor ? 12 : 6)), Offset(x, size.height), isMajor ? majorTick : tick);
      if (isMajor) {
        final label = major < 1 ? '${t.toStringAsFixed(1)}s' : (t < 60 ? '${t.round()}s' : fmtTime(t));
        tp.text = TextSpan(text: label, style: const TextStyle(color: C.muted, fontSize: 10));
        tp.layout();
        tp.paint(canvas, Offset(x - tp.width / 2, 4));
      }
    }
    canvas.drawLine(
        Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), Paint()..color = C.line);
  }

  @override
  bool shouldRepaint(covariant _RulerPainter o) => o.viewT != viewT || o.pps != pps;
}

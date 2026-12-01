import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';

import '../core/ff.dart';

String newId() => '${DateTime.now().microsecondsSinceEpoch}${math.Random().nextInt(9999)}';

class AudioClip {
  String id;
  String path;
  double start; // position on the timeline (s)
  double inPt; // offset into the source file (s)
  double outPt; // end offset into the source file (s)
  double srcDur;
  double gainDb;
  double fadeIn, fadeOut;
  List<double> peaks; // peaks for the whole source file

  AudioClip({
    String? id,
    required this.path,
    this.start = 0,
    this.inPt = 0,
    required this.outPt,
    required this.srcDur,
    this.gainDb = 0,
    this.fadeIn = 0,
    this.fadeOut = 0,
    this.peaks = const [],
  }) : id = id ?? newId();

  double get len => outPt - inPt;
  double get end => start + len;
  String get name => baseName(path).replaceFirst(RegExp(r'^\d{10,}_'), '');

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'start': start,
        'in': inPt,
        'out': outPt,
        'src': srcDur,
        'gain': gainDb,
        'fi': fadeIn,
        'fo': fadeOut,
        'peaks': peaks.map((p) => (p * 100).round()).toList(),
      };

  factory AudioClip.fromJson(Map<String, dynamic> j) => AudioClip(
        id: j['id'],
        path: j['path'],
        start: (j['start'] as num).toDouble(),
        inPt: (j['in'] as num).toDouble(),
        outPt: (j['out'] as num).toDouble(),
        srcDur: (j['src'] as num).toDouble(),
        gainDb: (j['gain'] as num? ?? 0).toDouble(),
        fadeIn: (j['fi'] as num? ?? 0).toDouble(),
        fadeOut: (j['fo'] as num? ?? 0).toDouble(),
        peaks: ((j['peaks'] as List?) ?? []).map((e) => (e as num) / 100.0).toList(),
      );
}

class Track {
  String id;
  String name;
  int colorIndex;
  double volDb;
  double pan; // -1 left .. 1 right
  bool mute, solo;
  List<AudioClip> clips;

  Track({String? id, required this.name, this.colorIndex = 0, this.volDb = 0, this.pan = 0, this.mute = false, this.solo = false, List<AudioClip>? clips})
      : id = id ?? newId(),
        clips = clips ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': colorIndex,
        'vol': volDb,
        'pan': pan,
        'mute': mute,
        'solo': solo,
        'clips': clips.map((c) => c.toJson()).toList(),
      };

  factory Track.fromJson(Map<String, dynamic> j) => Track(
        id: j['id'],
        name: j['name'],
        colorIndex: j['color'] ?? 0,
        volDb: (j['vol'] as num? ?? 0).toDouble(),
        pan: (j['pan'] as num? ?? 0).toDouble(),
        mute: j['mute'] ?? false,
        solo: j['solo'] ?? false,
        clips: ((j['clips'] as List?) ?? []).map((c) => AudioClip.fromJson(Map<String, dynamic>.from(c))).toList(),
      );
}

class Project {
  String id;
  String name;
  List<Track> tracks;
  double masterDb;
  bool limiter;
  DateTime updated;

  Project({String? id, required this.name, List<Track>? tracks, this.masterDb = 0, this.limiter = true, DateTime? updated})
      : id = id ?? newId(),
        tracks = tracks ?? [],
        updated = updated ?? DateTime.now();

  double get length => tracks.expand((t) => t.clips).fold(0.0, (m, c) => math.max(m, c.end));
  int get clipCount => tracks.fold(0, (n, t) => n + t.clips.length);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'master': masterDb,
        'limiter': limiter,
        'updated': updated.toIso8601String(),
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'],
        name: j['name'],
        masterDb: (j['master'] as num? ?? 0).toDouble(),
        limiter: j['limiter'] ?? true,
        updated: DateTime.tryParse(j['updated'] ?? '') ?? DateTime.now(),
        tracks: ((j['tracks'] as List?) ?? []).map((t) => Track.fromJson(Map<String, dynamic>.from(t))).toList(),
      );

  String encode() => jsonEncode(toJson());
  static Project decode(String s) => Project.fromJson(Map<String, dynamic>.from(jsonDecode(s)));
}

class ProjectStore {
  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/projects');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<void> save(Project p) async {
    p.updated = DateTime.now();
    final d = await _dir();
    await File('${d.path}/${p.id}.json').writeAsString(p.encode());
  }

  static Future<List<Project>> all() async {
    final d = await _dir();
    final list = <Project>[];
    for (final f in d.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      try {
        list.add(Project.decode(await f.readAsString()));
      } catch (_) {}
    }
    list.sort((a, b) => b.updated.compareTo(a.updated));
    return list;
  }

  static Future<void> delete(Project p) async {
    final d = await _dir();
    final f = File('${d.path}/${p.id}.json');
    if (f.existsSync()) await f.delete();
  }
}

/// Copies a picked file into app storage so projects keep working after the picker cache is cleared.
Future<String> importMedia(String path) async {
  final d = Directory('${(await getApplicationDocumentsDirectory()).path}/media');
  if (!d.existsSync()) d.createSync(recursive: true);
  if (path.startsWith(d.path)) return path;
  final dest = '${d.path}/${DateTime.now().millisecondsSinceEpoch}_${fileName(path)}';
  await File(path).copy(dest);
  return dest;
}

Future<AudioClip> makeClip(String pickedPath, {double start = 0}) async {
  final path = await importMedia(pickedPath);
  double d = await FF.duration(path);
  if (d <= 0) d = 1;
  final peaks = await FF.peaks(path, buckets: 400);
  return AudioClip(path: path, start: start, inPt: 0, outPt: d, srcDur: d, peaks: peaks);
}

/// Builds the ffmpeg arguments that mix the whole project into [out].
List<String>? buildMixArgs(Project p, String out, List<String> codec) {
  final anySolo = p.tracks.any((t) => t.solo);
  final active = <(Track, AudioClip)>[];
  for (final t in p.tracks) {
    if (t.mute || (anySolo && !t.solo)) continue;
    for (final c in t.clips) {
      if (c.len > 0.01) active.add((t, c));
    }
  }
  if (active.isEmpty) return null;
  final args = <String>[];
  for (final (_, c) in active) {
    args.addAll(['-i', c.path]);
  }
  final fc = StringBuffer();
  for (int i = 0; i < active.length; i++) {
    final (t, c) = active[i];
    final ch = <String>[
      'atrim=start=${c.inPt.toStringAsFixed(3)}:end=${c.outPt.toStringAsFixed(3)}',
      'asetpts=PTS-STARTPTS',
      'aresample=44100',
      'aformat=sample_fmts=fltp:channel_layouts=stereo',
      'volume=${dbToLin(c.gainDb + t.volDb).toStringAsFixed(4)}',
    ];
    if (c.fadeIn > 0) ch.add('afade=t=in:st=0:d=${c.fadeIn.toStringAsFixed(2)}');
    if (c.fadeOut > 0) {
      ch.add('afade=t=out:st=${math.max(0, c.len - c.fadeOut).toStringAsFixed(3)}:d=${c.fadeOut.toStringAsFixed(2)}');
    }
    if (t.pan.abs() > 0.01) {
      final l = math.min(1.0, 1 - t.pan).toStringAsFixed(3);
      final r = math.min(1.0, 1 + t.pan).toStringAsFixed(3);
      ch.add('pan=stereo|c0=$l*c0|c1=$r*c1');
    }
    final ms = (c.start * 1000).round();
    if (ms > 0) ch.add('adelay=$ms|$ms');
    fc.write('[$i:a]${ch.join(',')}[c$i];');
  }
  for (int i = 0; i < active.length; i++) {
    fc.write('[c$i]');
  }
  fc.write('amix=inputs=${active.length}:duration=longest:dropout_transition=0:normalize=0');
  fc.write(',volume=${dbToLin(p.masterDb).toStringAsFixed(4)}');
  if (p.limiter) fc.write(',alimiter=limit=0.95:level=0');
  fc.write('[out]');
  args.addAll(['-filter_complex', fc.toString(), '-map', '[out]', ...codec, out]);
  return args;
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:path_provider/path_provider.dart';

class FFResult {
  final bool ok;
  final String log;
  FFResult(this.ok, this.log);
}

/// Export settings chosen in the save sheet.
class ExportOpts {
  final String name;
  final String format; // mp3 wav m4a aac flac ogg
  final String quality; // 128 192 320 same
  ExportOpts(this.name, this.format, this.quality);

  List<String> codecArgs() {
    final kbps = quality == 'same' ? null : quality;
    switch (format) {
      case 'wav':
        return ['-c:a', 'pcm_s16le'];
      case 'flac':
        return ['-c:a', 'flac'];
      case 'm4a':
      case 'aac':
        return ['-c:a', 'aac', '-b:a', '${kbps ?? '256'}k'];
      case 'ogg':
        return ['-c:a', 'libvorbis', '-b:a', '${kbps ?? '256'}k'];
      case 'mp3':
      default:
        return kbps == null ? ['-c:a', 'libmp3lame', '-q:a', '0'] : ['-c:a', 'libmp3lame', '-b:a', '${kbps}k'];
    }
  }
}

class FF {
  static Directory? _out;
  static Directory? _tmp;

  /// Runs ffmpeg with an argument list (no shell quoting problems with file names).
  static Future<FFResult> run(List<String> args,
      {double totalSec = 0, void Function(double)? onProgress}) async {
    final done = Completer<FFResult>();
    await FFmpegKit.executeWithArgumentsAsync(
      ['-y', '-hide_banner', ...args],
      (session) async {
        final rc = await session.getReturnCode();
        final ok = ReturnCode.isSuccess(rc);
        String log = '';
        if (!ok) log = (await session.getAllLogsAsString()) ?? '';
        if (!done.isCompleted) done.complete(FFResult(ok, log));
      },
      null,
      (stats) {
        if (totalSec > 0 && onProgress != null) {
          final t = stats.getTime() / 1000.0;
          onProgress((t / totalSec).clamp(0.0, 1.0).toDouble());
        }
      },
    );
    return done.future;
  }

  static Future<void> cancel() => FFmpegKit.cancel();

  static Future<double> duration(String path) async {
    try {
      final s = await FFprobeKit.getMediaInformation(path);
      final d = s.getMediaInformation()?.getDuration();
      if (d != null) return double.tryParse(d) ?? 0;
    } catch (_) {}
    return 0;
  }

  /// Returns normalised peak values (0..1) for drawing a waveform.
  static Future<List<double>> peaks(String path, {int buckets = 600, double? start, double? length}) async {
    final raw = await tempPath('wave', 'raw');
    final args = <String>[];
    if (start != null) args.addAll(['-ss', start.toStringAsFixed(3)]);
    args.addAll(['-i', path]);
    if (length != null) args.addAll(['-t', length.toStringAsFixed(3)]);
    args.addAll(['-vn', '-ac', '1', '-ar', '4000', '-f', 's16le', '-acodec', 'pcm_s16le', raw]);
    final r = await run(args);
    if (!r.ok) return List<double>.filled(buckets, 0.05);
    final bytes = await File(raw).readAsBytes();
    try {
      File(raw).deleteSync();
    } catch (_) {}
    final bd = ByteData.sublistView(bytes);
    final n = bytes.length ~/ 2;
    if (n == 0) return List<double>.filled(buckets, 0.05);
    final per = math.max(1, n ~/ buckets);
    final count = math.min(buckets, (n / per).ceil());
    // loudness per bucket = RMS (average energy), so loud and quiet parts look different
    final rms = List<double>.filled(count, 0);
    for (int b = 0; b < count; b++) {
      final from = b * per;
      final to = math.min(n, from + per);
      double sum = 0;
      for (int i = from; i < to; i++) {
        final v = bd.getInt16(i * 2, Endian.little).toDouble();
        sum += v * v;
      }
      rms[b] = math.sqrt(sum / math.max(1, to - from));
    }
    // scale against the 98th percentile so one spike doesn't flatten everything else
    final sorted = [...rms]..sort();
    final ref = math.max(1.0, sorted[((sorted.length - 1) * 0.98).floor()]);
    return rms.map((v) => math.pow((v / ref).clamp(0.0, 1.0), 0.8).toDouble().clamp(0.02, 1.0).toDouble()).toList();
  }

  /// Peaks for the multi-track editor: about 25 values per second (capped for very long files).
  static Future<List<double>> clipPeaks(String path, double dur) =>
      peaks(path, buckets: (dur * 25).round().clamp(200, 30000));

  static Future<Directory> tmpDir() async {
    if (_tmp != null) return _tmp!;
    final d = Directory('${(await getTemporaryDirectory()).path}/work');
    if (!d.existsSync()) d.createSync(recursive: true);
    return _tmp = d;
  }

  static Future<String> tempPath(String prefix, String ext) async {
    final d = await tmpDir();
    return '${d.path}/${prefix}_${DateTime.now().microsecondsSinceEpoch}.$ext';
  }

  /// Output folder: Music/Audio Studio if writable, else the app's own folder.
  static Future<Directory> outDir() async {
    if (_out != null) return _out!;
    final candidates = <Directory>[Directory('/storage/emulated/0/Music/Audio Studio')];
    final ext = await getExternalStorageDirectory();
    if (ext != null) candidates.add(Directory('${ext.path}/Audio Studio'));
    candidates.add(Directory('${(await getApplicationDocumentsDirectory()).path}/Audio Studio'));
    for (final d in candidates) {
      try {
        if (!d.existsSync()) d.createSync(recursive: true);
        final probe = File('${d.path}/.probe_${DateTime.now().millisecondsSinceEpoch}.mp3');
        probe.writeAsStringSync('x');
        probe.deleteSync();
        return _out = d;
      } catch (_) {}
    }
    return _out = candidates.last;
  }

  static Future<String> outPath(String name, String ext) async {
    final d = await outDir();
    final safe = name.trim().isEmpty ? 'audio' : name.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    var p = '${d.path}/$safe.$ext';
    int i = 2;
    while (File(p).existsSync()) {
      p = '${d.path}/${safe}_$i.$ext';
      i++;
    }
    return p;
  }

  static Future<List<File>> outputs() async {
    final d = await outDir();
    if (!d.existsSync()) return [];
    final files = d
        .listSync()
        .whereType<File>()
        .where((f) => !f.path.split('/').last.startsWith('.'))
        .toList();
    files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files;
  }
}

String fmtTime(double sec, {bool tenths = false}) {
  if (sec.isNaN || sec < 0) sec = 0;
  final m = sec ~/ 60;
  final s = sec - m * 60;
  if (tenths) return '$m:${s.toStringAsFixed(1).padLeft(4, '0')}';
  return '$m:${s.floor().toString().padLeft(2, '0')}';
}

String baseName(String path) {
  final n = path.split('/').last;
  final i = n.lastIndexOf('.');
  return i > 0 ? n.substring(0, i) : n;
}

String fileName(String path) => path.split('/').last;

double dbToLin(double db) => math.pow(10, db / 20).toDouble();

class MediaInfo {
  final double dur;
  final int size;
  final String? codec;
  final int? sampleRate;
  final int? channels;
  final int? bitrateKbps;
  final bool hasVideo;
  MediaInfo(this.dur, this.size, this.codec, this.sampleRate, this.channels, this.bitrateKbps, this.hasVideo);

  String describe() {
    final parts = <String>[];
    if (codec != null) parts.add(codec!.toUpperCase());
    if (sampleRate != null) parts.add('${(sampleRate! / 1000).toStringAsFixed(sampleRate! % 1000 == 0 ? 0 : 1)} kHz');
    if (channels != null) parts.add(channels == 1 ? 'Mono' : channels == 2 ? 'Stereo' : '$channels ch');
    if (bitrateKbps != null) parts.add('$bitrateKbps kbps');
    return parts.isEmpty ? 'Unknown' : parts.join(' · ');
  }

  /// Extension that fits the audio codec when copying without re-encoding.
  String get copyExt {
    final c = (codec ?? '').toLowerCase();
    if (c == 'aac') return 'm4a';
    if (c == 'mp3') return 'mp3';
    if (c == 'opus' || c == 'vorbis') return 'ogg';
    if (c == 'flac') return 'flac';
    if (c.startsWith('pcm')) return 'wav';
    return 'mka';
  }
}

Future<MediaInfo> mediaInfo(String path) async {
    double dur = 0;
    String? codec;
    int? sr, ch, br;
    bool video = false;
    int size = 0;
    try {
      size = File(path).lengthSync();
    } catch (_) {}
    try {
      final s = await FFprobeKit.getMediaInformation(path);
      final mi = s.getMediaInformation();
      if (mi != null) {
        dur = double.tryParse(mi.getDuration() ?? '') ?? 0;
        for (final st in mi.getStreams()) {
          final type = st.getType();
          if (type == 'video') {
            final c = (st.getCodec() ?? '').toLowerCase();
            if (c != 'mjpeg' && c != 'png') video = true;
          }
          if (type == 'audio' && codec == null) {
            codec = st.getCodec();
            sr = int.tryParse(st.getSampleRate() ?? '');
            final props = st.getAllProperties();
            final chv = props?['channels'];
            ch = chv is int ? chv : int.tryParse('${chv ?? ''}');
            final b = int.tryParse(st.getBitrate() ?? '');
            if (b != null) br = (b / 1000).round();
          }
        }
        if (br == null) {
          final b = int.tryParse(mi.getBitrate() ?? '');
          if (b != null && !video) br = (b / 1000).round();
        }
      }
    } catch (_) {}
    return MediaInfo(dur, size, codec, sr, ch, br, video);
  }

String fmtSize(num bytes) {
  if (bytes >= 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).round()} KB';
}

/// Starts ffmpeg and returns its session id (so it can be cancelled) plus a future for the result.
Future<(int, Future<FFResult>)> ffStart(List<String> args) async {
  final done = Completer<FFResult>();
  final session = await FFmpegKit.executeWithArgumentsAsync(['-y', '-hide_banner', ...args], (s) async {
    final rc = await s.getReturnCode();
    final ok = ReturnCode.isSuccess(rc);
    final log = ok ? '' : ((await s.getAllLogsAsString()) ?? '');
    if (!done.isCompleted) done.complete(FFResult(ok, log));
  });
  return (session.getSessionId() ?? 0, done.future);
}

Future<void> ffCancel(int id) => FFmpegKit.cancel(id);

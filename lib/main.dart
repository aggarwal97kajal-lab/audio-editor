import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'core/ff.dart';
import 'core/theme.dart';
import 'project/editor.dart';
import 'project/model.dart';
import 'screens/convert.dart';
import 'screens/intro.dart';
import 'screens/merge.dart';
import 'screens/noise.dart';
import 'screens/split.dart';
import 'screens/trim.dart';
import 'screens/volume.dart';
import 'widgets/common.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: C.bg,
  ));
  runApp(const AudioStudioApp());
}

class AudioStudioApp extends StatelessWidget {
  const AudioStudioApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Audio Studio',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: SplashScreen(home: () => const Shell()),
      );
}

enum Tool { trim, multitrack, merge, mix, split, insert, volume, video, noise, format, compress }

class ToolInfo {
  final String name, sub;
  final IconData icon;
  final Color c1, c2;
  const ToolInfo(this.name, this.sub, this.icon, this.c1, this.c2);
  List<Color> get colors => [c1, c2];
}

const toolInfo = <Tool, ToolInfo>{
  Tool.multitrack: ToolInfo('Multi-track', 'Layers, drag, mix', Icons.multitrack_audio_rounded, Color(0xFFFFC24D), Color(0xFFE8743B)),
  Tool.trim: ToolInfo('Trim', 'Cut start & end', Icons.content_cut_rounded, Color(0xFF3EE8E0), Color(0xFF1689B8)),
  Tool.split: ToolInfo('Split', 'Into parts', Icons.call_split_rounded, Color(0xFF2EE6F0), Color(0xFF2B6DE8)),
  Tool.merge: ToolInfo('Merge', 'Join files', Icons.call_merge_rounded, Color(0xFF4BE38A), Color(0xFF16A876)),
  Tool.mix: ToolInfo('Mix', 'Layer tracks', Icons.tune_rounded, Color(0xFFF062F5), Color(0xFF8B4BFF)),
  Tool.insert: ToolInfo('Insert', 'Add in between', Icons.move_to_inbox_rounded, Color(0xFF3EE8E0), Color(0xFF16A876)),
  Tool.volume: ToolInfo('Volume', 'Up to 400%', Icons.volume_up_rounded, Color(0xFF4BE38A), Color(0xFF2BA8C8)),
  Tool.video: ToolInfo('Video to MP3', 'Extract sound', Icons.video_file_rounded, Color(0xFFF062F5), Color(0xFF8B4BFF)),
  Tool.noise: ToolInfo('Noise Remover', 'Clean hiss & hum', Icons.graphic_eq_rounded, Color(0xFF4BE38A), Color(0xFF16A876)),
  Tool.format: ToolInfo('Format', 'Convert type', Icons.swap_horiz_rounded, Color(0xFF4DA3FF), Color(0xFF2B6DE8)),
  Tool.compress: ToolInfo('Compressor', 'Smaller files', Icons.compress_rounded, Color(0xFFFF8A5B), Color(0xFFFF4A6E)),
};

Future<String?> _pickOne({bool video = false}) async {
  if (video) {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    return r?.files.firstOrNull?.path;
  }
  return (await pickAudio()).firstOrNull;
}

/// Opens a tool. If [path] is given, it is used instead of asking for a file.
Future<void> openTool(BuildContext context, Tool tool, {String? path}) async {
  final nav = Navigator.of(context);
  Future<String?> one({bool video = false}) async => path ?? await _pickOne(video: video);
  void go(Widget w) => nav.push(_route(w));
  switch (tool) {
    case Tool.trim:
      final f = await one();
      if (f != null) go(TrimScreen(path: f));
    case Tool.split:
      final f = await one();
      if (f != null) go(SplitScreen(path: f));
    case Tool.volume:
      final f = await one();
      if (f != null) go(VolumeScreen(path: f));
    case Tool.noise:
      final f = await one();
      if (f != null) go(NoiseScreen(path: f));
    case Tool.video:
      final f = await one(video: true);
      if (f != null) go(VideoToMp3Screen(path: f));
    case Tool.format:
      final f = await one();
      if (f != null) go(FormatScreen(path: f));
    case Tool.compress:
      final f = await one();
      if (f != null) go(CompressScreen(path: f));
    case Tool.merge:
      final fs = path != null ? [path] : await pickAudio(multi: true);
      if (fs.isNotEmpty) go(MergeScreen(paths: fs));
    case Tool.multitrack:
      if (!context.mounted) return;
      final p = await createProject(context, path != null ? [path] : []);
      if (p != null) go(EditorScreen(project: p, hint: 'Tap + Add to put audio at the playhead'));
    case Tool.insert:
      final f = await one();
      if (f == null || !context.mounted) return;
      final p = await createProject(context, [f]);
      if (p != null) go(EditorScreen(project: p, hint: 'Slide the timeline to place the playhead, then tap + Add'));
    case Tool.mix:
      final fs = path != null ? [path] : await pickAudio(multi: true);
      if (fs.isEmpty || !context.mounted) return;
      final p = await createProject(context, fs, ownTracks: true);
      if (p != null) go(EditorScreen(project: p, hint: 'Each file is on its own track. Tap a clip, then drag it anywhere'));
  }
}

/// Slide-up + fade page transition used across the app.
Route<T> _route<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
        return FadeTransition(
          opacity: c,
          child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(c), child: child),
        );
      },
    );

/// After picking a file from the + sheet: choose what to do with it.
Future<void> chooseToolFor(BuildContext context, String path) async {
  final t = await showGlassSheet<Tool>(
    context,
    (ctx) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
          child: Text(fileName(path), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Text('What do you want to do?', style: TextStyle(color: C.muted)),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.6),
          child: SingleChildScrollView(
            child: Column(
              children: [Tool.trim, Tool.multitrack, Tool.split, Tool.volume, Tool.noise, Tool.format, Tool.compress, Tool.merge]
                  .map((t) => SheetItem(
                        icon: toolInfo[t]!.icon,
                        colors: toolInfo[t]!.colors,
                        title: toolInfo[t]!.name,
                        subtitle: toolInfo[t]!.sub,
                        onTap: () => Navigator.pop(ctx, t),
                      ))
                  .toList(),
            ),
          ),
        ),
      ]),
    ),
  );
  if (t != null && context.mounted) await openTool(context, t, path: path);
}

// ======================= SHELL =======================
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  int refresh = 0;

  void _changed() => setState(() => refresh++);

  Future<void> _quickCreate() async {
    HapticFeedback.mediumImpact();
    final recent = await FF.outputs();
    if (!mounted) return;
    final a = await showGlassSheet<String>(context, (ctx) => _QuickCreate(recent: recent.firstOrNull));
    if (!mounted || a == null) return;
    switch (a) {
      case 'audio':
        final f = (await pickAudio()).firstOrNull;
        if (f != null && mounted) await chooseToolFor(context, f);
      case 'video':
        await openTool(context, Tool.video);
      case 'project':
        await openTool(context, Tool.multitrack);
      case 'recent':
        if (recent.isNotEmpty) await chooseToolFor(context, recent.first.path);
    }
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.bg,
      drawer: const _AppDrawer(),
      body: Stack(children: [
        const Positioned.fill(child: Aurora()),
        SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a), child: child),
            ),
            child: tab == 0 ? HomePage(key: ValueKey('h$refresh'), onChanged: _changed) : OutputsPage(key: ValueKey('o$refresh')),
          ),
        ),
        Positioned(
          left: 18,
          right: 18,
          bottom: 14 + MediaQuery.of(context).padding.bottom,
          child: _FloatingNav(
            index: tab,
            onTap: (i) {
              if (i == tab) return;
              HapticFeedback.selectionClick();
              setState(() {
                tab = i;
                refresh++;
              });
            },
            onPlus: _quickCreate,
          ),
        ),
      ]),
    );
  }
}

class _FloatingNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  final VoidCallback onPlus;
  const _FloatingNav({required this.index, required this.onTap, required this.onPlus});

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, String label) {
      final on = i == index;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(i),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              width: on ? 48 : 40,
              height: 30,
              decoration: BoxDecoration(
                color: on ? C.accent.withValues(alpha: 0.18) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 22, color: on ? const Color(0xFFFF6F86) : C.muted),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: on ? const Color(0xFFFF6F86) : C.muted),
              child: Text(label),
            ),
          ]),
        ),
      );
    }

    return SizedBox(
      height: 96,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
        Container(
          height: 70,
          decoration: BoxDecoration(
            color: const Color(0xE6121634),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 30, offset: Offset(0, 14))],
          ),
          child: Row(children: [
            item(0, Icons.home_rounded, 'Create'),
            const SizedBox(width: 76),
            item(1, Icons.folder_special_rounded, 'Outputs'),
          ]),
        ),
        Positioned(
          bottom: 30,
          child: PressScale(
            onTap: onPlus,
            scale: 0.88,
            child: Container(
              width: 62,
              height: 62,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: C.accentGrad,
                boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.55), blurRadius: 26, offset: const Offset(0, 12))],
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [Colors.white.withValues(alpha: 0.32), Colors.white.withValues(alpha: 0)],
                ),
              ),
              child: const Icon(Icons.add_rounded, size: 34, color: Colors.white),
            ),
          ),
        ),
      ]),
    );
  }
}

class _QuickCreate extends StatelessWidget {
  final File? recent;
  const _QuickCreate({this.recent});

  @override
  Widget build(BuildContext context) {
    final cards = [
      ('audio', 'Open audio', 'MP3 · WAV · M4A', Icons.music_note_rounded, const [Color(0xFFFF8A5B), Color(0xFFFF4A6E)]),
      ('video', 'From video', 'Extract the sound', Icons.play_arrow_rounded, const [Color(0xFFC86BFF), C.violet2]),
      ('project', 'New project', 'Multi-track editor', Icons.multitrack_audio_rounded, const [Color(0xFFFFC24D), Color(0xFFE8743B)]),
      ('recent', 'Recent file', recent == null ? 'Nothing yet' : baseName(recent!.path), Icons.history_rounded,
          const [Color(0xFF4BE38A), Color(0xFF16A876)]),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Start something new', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
        const SizedBox(height: 4),
        const Text('Pick a file, then choose what to do', style: TextStyle(color: C.muted, fontSize: 13)),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.35,
          children: [
            for (int i = 0; i < cards.length; i++)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 380 + i * 90),
                curve: Curves.easeOutBack,
                builder: (_, v, child) => Opacity(
                  opacity: v.clamp(0.0, 1.0),
                  child: Transform.scale(scale: 0.8 + 0.2 * v, child: child),
                ),
                child: PressScale(
                  onTap: (cards[i].$1 == 'recent' && recent == null) ? null : () => Navigator.pop(context, cards[i].$1),
                  child: Glass(
                    radius: 22,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Stack(children: [
                        Positioned(
                          right: -24,
                          bottom: -24,
                          child: Container(
                            width: 110,
                            height: 110,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(colors: [cards[i].$5.first.withValues(alpha: 0.45), cards[i].$5.first.withValues(alpha: 0)]),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            IconBadge(cards[i].$4, cards[i].$5, size: 42),
                            const Spacer(),
                            Text(cards[i].$2, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                            Text(cards[i].$3,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 11)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ]),
    );
  }
}

class _AppDrawer extends StatelessWidget {
  const _AppDrawer();
  @override
  Widget build(BuildContext context) => Drawer(
        backgroundColor: C.bg,
        child: Stack(children: [
          const Positioned.fill(child: Aurora(animate: false)),
          SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
                child: Row(children: [
                  LogoMark(size: 54),
                  SizedBox(width: 14),
                  Text('Audio ', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  GradientText('Studio', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                ]),
              ),
              const SizedBox(height: 16),
              SheetItem(
                icon: Icons.school_rounded,
                colors: const [Color(0xFFFF8A5B), Color(0xFFFF4A6E)],
                title: 'How to use',
                subtitle: 'Replay the intro',
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(context, fadeRoute(IntroScreen(home: () => const Shell(), replay: true)));
                },
              ),
              SheetItem(
                icon: Icons.folder_open_rounded,
                colors: const [Color(0xFF3EE8E0), Color(0xFF1689B8)],
                title: 'Where are my files?',
                subtitle: 'Saved audio folder',
                onTap: () async {
                  final d = await FF.outDir();
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Saved files'),
                      content: Text('Everything you save goes to:\n\n${d.path.replaceFirst('/storage/emulated/0/', 'Phone storage / ')}'),
                      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
                    ),
                  );
                },
              ),
              const Spacer(),
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Version 3.0 · Works offline · No ads', style: TextStyle(color: C.muted, fontSize: 12)),
              ),
            ]),
          ),
        ]),
      );
}

// ======================= HOME =======================
class HomePage extends StatefulWidget {
  final VoidCallback onChanged;
  const HomePage({super.key, required this.onChanged});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
  late final AnimationController intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();
  late final AnimationController wave = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  Project? last;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    ProjectStore.all().then((ps) {
      if (mounted) {
        setState(() {
          last = ps.where((p) => p.clipCount > 0).firstOrNull;
          loaded = true;
        });
      }
    });
  }

  @override
  void dispose() {
    intro.dispose();
    wave.dispose();
    super.dispose();
  }

  String get greeting {
    final h = DateTime.now().hour;
    if (h < 5) return 'Up late';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  Widget _appear(int order, Widget child) {
    final a = CurvedAnimation(
      parent: intro,
      curve: Interval((order * 0.055).clamp(0.0, 0.65), (order * 0.055 + 0.35).clamp(0.0, 1.0), curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: a,
      builder: (_, c) => Opacity(opacity: a.value, child: Transform.translate(offset: Offset(0, 26 * (1 - a.value)), child: c)),
      child: child,
    );
  }

  Future<void> _open(Tool t) async {
    HapticFeedback.lightImpact();
    await openTool(context, t);
    widget.onChanged();
  }

  Widget _tile(Tool t, int order) {
    final info = toolInfo[t]!;
    return _appear(
      order,
      PressScale(
        onTap: () => _open(t),
        child: Glass(
          radius: 22,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(children: [
              Positioned(
                right: -26,
                top: -26,
                child: Container(
                  width: 90,
                  height: 90,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [info.c1.withValues(alpha: 0.32), info.c1.withValues(alpha: 0)]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Row(children: [
                  IconBadge(info.icon, info.colors, size: 42),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(info.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(info.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 11)),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _wideMultitrack(int order) {
    final info = toolInfo[Tool.multitrack]!;
    return _appear(
      order,
      PressScale(
        onTap: () => _open(Tool.multitrack),
        child: Glass(
          radius: 24,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(children: [
              Positioned(
                right: -30,
                top: -40,
                child: Container(
                  width: 150,
                  height: 150,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [info.c1.withValues(alpha: 0.35), info.c1.withValues(alpha: 0)]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(15),
                child: Row(children: [
                  IconBadge(info.icon, info.colors, size: 50),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(info.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                      const SizedBox(height: 2),
                      Text(info.sub, style: const TextStyle(color: C.muted, fontSize: 12)),
                    ]),
                  ),
                  SizedBox(
                    width: 92,
                    height: 40,
                    child: AnimatedBuilder(
                      animation: wave,
                      builder: (_, __) => CustomPaint(painter: _LiveBars(wave.value, const [Color(0xFFFFC24D), Color(0xFFFF6F86), Color(0xFFF062F5)])),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _continueCard() {
    final p = last;
    if (!loaded) return const SizedBox(height: 150);
    if (p == null) {
      return _appear(
        0,
        PressScale(
          onTap: () => _open(Tool.multitrack),
          child: Glass(
            radius: 26,
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              IconBadge(Icons.auto_awesome_rounded, const [Color(0xFFFF8A5B), Color(0xFFFF4A6E)], size: 48),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Start your first project', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  SizedBox(height: 2),
                  Text('Layer, split and mix audio', style: TextStyle(color: C.muted, fontSize: 12)),
                ]),
              ),
              const Icon(Icons.arrow_forward_rounded, color: C.muted),
            ]),
          ),
        ),
      );
    }
    final peaks = p.tracks.expand((t) => t.clips).firstOrNull?.peaks ?? const <double>[];
    Future<void> open({bool play = false}) async {
      HapticFeedback.lightImpact();
      await Navigator.push(context, _route(EditorScreen(project: p, autoPlay: play)));
      widget.onChanged();
    }

    return _appear(
      0,
      PressScale(
        onTap: () => open(),
        scale: 0.97,
        child: Glass(
          radius: 26,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Stack(children: [
              Positioned(
                right: -30,
                top: -50,
                child: Container(
                  width: 170,
                  height: 170,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0x73FF9A4D), Color(0x00FF9A4D)]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Text('CONTINUE EDITING',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: Color(0xFFFFB067))),
                    const Spacer(),
                    Text(_ago(p.updated), style: const TextStyle(color: C.muted, fontSize: 11)),
                  ]),
                  const SizedBox(height: 6),
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                  Text('${p.tracks.length} tracks · ${fmtTime(p.length)}', style: const TextStyle(color: C.muted, fontSize: 12)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: SizedBox(
                        height: 38,
                        child: CustomPaint(painter: _StaticBars(peaks.isEmpty ? List.filled(40, 0.4) : peaks, 0.4, const Color(0xFFFFB067))),
                      ),
                    ),
                    const SizedBox(width: 14),
                    PressScale(
                      onTap: () => open(play: true),
                      scale: 0.88,
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: C.accentGrad,
                          boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.5), blurRadius: 20, offset: const Offset(0, 8))],
                        ),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                      ),
                    ),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _section(String t, String right, int order) => _appear(
        order,
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
          child: Row(children: [
            Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
            const Spacer(),
            Text(right, style: const TextStyle(color: C.muted, fontSize: 12)),
          ]),
        ),
      );

  Widget _grid(List<Tool> tools, int start) => GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.15,
        children: [for (int i = 0; i < tools.length; i++) _tile(tools[i], start + i)],
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 130), children: [
      _appear(
        0,
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(greeting, style: const TextStyle(color: C.muted, fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              const Row(children: [
                Text('Audio ', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
                GradientText('Studio', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.6)),
              ]),
            ]),
          ),
          GlassIconButton(Icons.menu_rounded, size: 46, onTap: () => Scaffold.of(context).openDrawer()),
        ]),
      ),
      const SizedBox(height: 16),
      _continueCard(),
      _section('Edit', '7 tools', 1),
      _wideMultitrack(2),
      const SizedBox(height: 10),
      _grid(const [Tool.trim, Tool.split, Tool.merge, Tool.mix, Tool.insert, Tool.volume], 3),
      _section('Process', '4 tools', 8),
      _grid(const [Tool.video, Tool.noise, Tool.format, Tool.compress], 9),
    ]);
  }
}

class _LiveBars extends CustomPainter {
  final double t;
  final List<Color> cols;
  _LiveBars(this.t, this.cols);
  @override
  void paint(Canvas canvas, Size s) {
    const n = 20;
    final w = s.width / n;
    for (int i = 0; i < n; i++) {
      final h = (0.2 + 0.8 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 2 + i * 0.65)) * (0.5 + 0.5 * ((i * 7) % 5) / 4)) * s.height;
      final c = cols[(i * cols.length) ~/ n];
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(i * w + w / 2, s.height / 2), width: w * 0.5, height: h), const Radius.circular(2)),
        Paint()..color = c,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiveBars o) => o.t != t;
}

class _StaticBars extends CustomPainter {
  final List<double> peaks;
  final double progress;
  final Color on;
  _StaticBars(this.peaks, this.progress, this.on);
  @override
  void paint(Canvas canvas, Size s) {
    final n = math.max(1, (s.width / 5).floor());
    final w = s.width / n;
    for (int i = 0; i < n; i++) {
      final pk = peaks[math.min(peaks.length - 1, (i / n * peaks.length).floor())];
      final h = math.max(3.0, pk * s.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(i * w + w / 2, s.height / 2), width: w * 0.55, height: h), const Radius.circular(2)),
        Paint()..color = i / n <= progress ? on : Colors.white.withValues(alpha: 0.22),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StaticBars o) => o.progress != progress || o.peaks != peaks;
}

// ======================= OUTPUTS =======================
(String, List<Color>) tagFor(String path) {
  final n = baseName(path).toLowerCase();
  if (n.endsWith('_trimmed')) return ('Trim', toolInfo[Tool.trim]!.colors);
  if (n.contains('_part')) return ('Split', toolInfo[Tool.split]!.colors);
  if (n.startsWith('merged')) return ('Merge', toolInfo[Tool.merge]!.colors);
  if (n.endsWith('_boosted')) return ('Volume', toolInfo[Tool.volume]!.colors);
  if (n.endsWith('_clean')) return ('Noise', toolInfo[Tool.noise]!.colors);
  if (n.endsWith('_audio')) return ('Video→MP3', toolInfo[Tool.video]!.colors);
  if (n.endsWith('_converted')) return ('Format', toolInfo[Tool.format]!.colors);
  if (n.endsWith('_compressed')) return ('Compress', toolInfo[Tool.compress]!.colors);
  return ('Mix', const [Color(0xFFFF8A5B), Color(0xFFFF4A6E)]);
}

class OutputsPage extends StatefulWidget {
  const OutputsPage({super.key});
  @override
  State<OutputsPage> createState() => _OutputsPageState();
}

class _OutputsPageState extends State<OutputsPage> {
  List<File>? files;
  List<Project>? projects;
  int filter = 0; // 0 all, 1 audio, 2 projects

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = await FF.outputs();
    final p = await ProjectStore.all();
    if (mounted) {
      setState(() {
        files = f;
        projects = p;
      });
    }
  }

  Future<void> _openProject(Project p) async {
    await Navigator.push(context, _route(EditorScreen(project: p)));
    _load();
  }

  Widget _segmented() {
    const labels = ['All', 'Audio', 'Projects'];
    return Glass(
      radius: 18,
      padding: const EdgeInsets.all(4),
      child: SizedBox(
        height: 40,
        child: Stack(children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutBack,
            alignment: Alignment(-1 + filter * 1.0, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / 3,
              child: Container(
                decoration: BoxDecoration(
                  gradient: C.accentGrad,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.45), blurRadius: 14, offset: const Offset(0, 5))],
                ),
              ),
            ),
          ),
          Row(
            children: List.generate(3, (i) {
              final on = i == filter;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => filter = i);
                  },
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? Colors.white : C.muted),
                      child: Text(labels[i]),
                    ),
                  ),
                ),
              );
            }),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = <(DateTime, Widget)>[];
    if (filter != 1) {
      for (final p in projects ?? <Project>[]) {
        items.add((p.updated, _projectTile(p)));
      }
    }
    if (filter != 2) {
      for (final f in files ?? <File>[]) {
        DateTime m;
        try {
          m = f.statSync().modified;
        } catch (_) {
          m = DateTime(2000);
        }
        items.add((m, FileTile(key: ValueKey(f.path), file: f, onChanged: _load)));
      }
    }
    items.sort((a, b) => b.$1.compareTo(a.$1));
    final now = DateTime.now();
    bool isToday(DateTime d) => d.year == now.year && d.month == now.month && d.day == now.day;
    final loading = files == null || projects == null;
    final children = <Widget>[];
    String? lastHeader;
    for (int i = 0; i < items.length; i++) {
      final h = isToday(items[i].$1) ? 'TODAY' : 'EARLIER';
      if (h != lastHeader) {
        lastHeader = h;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
          child: Text(h, style: const TextStyle(color: C.muted, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
        ));
      }
      children.add(TweenAnimationBuilder<double>(
        key: ValueKey('it$i$filter'),
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 300 + (i * 50).clamp(0, 500)),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child)),
        child: items[i].$2,
      ));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 130), children: [
      Row(children: [
        const Expanded(child: Text('Outputs', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6))),
        GlassIconButton(Icons.add_rounded, size: 46, onTap: () async {
          final p = await createProject(context, []);
          if (p != null) _openProject(p);
        }),
      ]),
      const SizedBox(height: 14),
      _segmented(),
      const SizedBox(height: 6),
      if (loading) const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator(color: C.accent))),
      if (!loading && items.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 80),
          child: Column(children: [
            Icon(Icons.library_music_rounded, size: 56, color: C.border),
            SizedBox(height: 12),
            Text('Nothing here yet', style: TextStyle(color: C.muted)),
          ]),
        ),
      ...children,
    ]);
  }

  Widget _projectTile(Project p) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Box(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          onTap: () => _openProject(p),
          child: Row(children: [
            IconBadge(Icons.multitrack_audio_rounded, toolInfo[Tool.multitrack]!.colors, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 2),
                Text('Project · ${p.tracks.length} tracks · ${fmtTime(p.length)}', style: const TextStyle(color: C.muted, fontSize: 12)),
              ]),
            ),
            IconButton(
              icon: const Icon(Icons.more_horiz_rounded, color: C.muted),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete project?'),
                    content: Text(p.name),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: C.amber))),
                    ],
                  ),
                );
                if (ok == true) {
                  await ProjectStore.delete(p);
                  _load();
                }
              },
            ),
          ]),
        ),
      );
}

class FileTile extends StatefulWidget {
  final File file;
  final VoidCallback onChanged;
  const FileTile({super.key, required this.file, required this.onChanged});
  @override
  State<FileTile> createState() => _FileTileState();
}

class _FileTileState extends State<FileTile> {
  static final _player = AudioPlayer();
  static String? _playingPath;
  static final ValueNotifier<String?> _now = ValueNotifier(null);
  static final Map<String, List<double>> _peaks = {};
  StreamSubscription<Duration>? _pos;
  double progress = 0;

  @override
  void initState() {
    super.initState();
    _now.addListener(_rebuild);
  }

  @override
  void dispose() {
    _now.removeListener(_rebuild);
    _pos?.cancel();
    super.dispose();
  }

  bool get _isMine => _playingPath == widget.file.path;

  void _rebuild() {
    if (!mounted) return;
    if (!_isMine) {
      _pos?.cancel();
      _pos = null;
    }
    setState(() {});
  }

  Future<void> _toggle() async {
    final path = widget.file.path;
    HapticFeedback.selectionClick();
    if (_isMine && _player.playing) {
      await _player.pause();
      _playingPath = null;
    } else {
      _playingPath = path;
      try {
        final d = await _player.setFilePath(path);
        final total = (d?.inMilliseconds ?? 1).toDouble();
        _pos?.cancel();
        _pos = _player.positionStream.listen((p) {
          if (mounted && _isMine) setState(() => progress = (p.inMilliseconds / total).clamp(0.0, 1.0));
        });
        _player.play();
      } catch (_) {}
      if (!_peaks.containsKey(path)) {
        FF.peaks(path, buckets: 90).then((pk) {
          _peaks[path] = pk;
          if (mounted) setState(() {});
        });
      }
    }
    _now.value = _playingPath;
    _rebuild();
  }

  Future<void> _menu() async {
    final info = tagFor(widget.file.path);
    final a = await showGlassSheet<String>(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
            child: Text(fileName(widget.file.path),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          SheetItem(icon: Icons.share_rounded, colors: const [Color(0xFF4DA3FF), Color(0xFF2B6DE8)], title: 'Share', onTap: () => Navigator.pop(ctx, 'share')),
          SheetItem(icon: Icons.auto_fix_high_rounded, colors: info.$2, title: 'Edit with a tool', onTap: () => Navigator.pop(ctx, 'tool')),
          SheetItem(
              icon: Icons.delete_outline_rounded,
              colors: const [Color(0xFFFFC24D), Color(0xFFE8743B)],
              title: 'Delete',
              onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!mounted || a == null) return;
    if (a == 'share') {
      shareFiles([widget.file.path]);
    } else if (a == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete file?'),
          content: Text(fileName(widget.file.path)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: C.amber))),
          ],
        ),
      );
      if (ok == true) {
        if (_isMine) await _player.stop();
        try {
          widget.file.deleteSync();
        } catch (_) {}
        widget.onChanged();
      }
    } else {
      await chooseToolFor(context, widget.file.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    FileStat? st;
    try {
      st = widget.file.statSync();
    } catch (_) {}
    final size = st?.size ?? 0;
    final playing = _isMine && _player.playing;
    final ext = widget.file.path.split('.').last.toUpperCase();
    final (tag, cols) = tagFor(widget.file.path);
    final peaks = _peaks[widget.file.path];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressScale(
        onTap: _toggle,
        scale: 0.98,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          decoration: glassDecoration(
            radius: 20,
            tint: playing ? C.accent : null,
            borderColor: playing ? C.accent.withValues(alpha: 0.5) : null,
            glow: playing,
          ),
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Column(children: [
            Row(children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: playing
                    ? IconBadge(Icons.pause_rounded, const [Color(0xFFFF8A5B), Color(0xFFFF4A6E)], size: 46, key: const ValueKey('p'))
                    : IconBadge(Icons.music_note_rounded, cols, size: 46, key: const ValueKey('n')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fileName(widget.file.path),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text('$ext · ${fmtSize(size)}${st == null ? '' : ' · ${_ago(st.modified)}'}',
                      style: const TextStyle(color: C.muted, fontSize: 12)),
                ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: cols.first.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(7)),
                child: Text(tag, style: TextStyle(color: cols.first, fontSize: 10, fontWeight: FontWeight.w800)),
              ),
              IconButton(icon: const Icon(Icons.more_horiz_rounded, color: C.muted), onPressed: _menu),
            ]),
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              child: playing
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(2, 12, 10, 0),
                      child: SizedBox(
                        height: 28,
                        width: double.infinity,
                        child: CustomPaint(painter: _StaticBars(peaks ?? List.filled(60, 0.3), progress, const Color(0xFFFF6F86))),
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ]),
        ),
      ),
    );
  }
}

String _ago(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes} min ago';
  if (diff.inDays < 1) return '${diff.inHours} h ago';
  if (diff.inDays == 1) return 'Yesterday';
  return '${d.day}/${d.month}/${d.year}';
}

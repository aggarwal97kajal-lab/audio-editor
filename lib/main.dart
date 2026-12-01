import 'dart:io';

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
    systemNavigationBarColor: Color(0xFF121735),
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
  final String name;
  final IconData icon;
  final Color color;
  final Color g1, g2;
  const ToolInfo(this.name, this.icon, this.color, this.g1, this.g2);
}

const toolInfo = <Tool, ToolInfo>{
  Tool.trim: ToolInfo('Trim', Icons.content_cut_rounded, C.teal, Color(0xFF0E4B6B), Color(0xFF0B2C66)),
  Tool.multitrack: ToolInfo('Multi-track Edit', Icons.multitrack_audio_rounded, C.amber, Color(0xFF4A3340), Color(0xFF3A2448)),
  Tool.merge: ToolInfo('Merge', Icons.call_merge_rounded, C.green, Color(0xFF0F3A44), Color(0xFF0D2B3A)),
  Tool.mix: ToolInfo('Mix', Icons.tune_rounded, C.magenta, Color(0xFF2B1F5C), Color(0xFF24195A)),
  Tool.split: ToolInfo('Split', Icons.call_split_rounded, C.cyan, Color(0xFF0F2E5E), Color(0xFF0B2350)),
  Tool.insert: ToolInfo('Insert', Icons.move_to_inbox_rounded, C.teal, Color(0xFF0F3150), Color(0xFF0C2546)),
  Tool.volume: ToolInfo('Volume\nBooster', Icons.volume_up_rounded, C.green, Color(0xFF0F3A44), Color(0xFF0B2C3A)),
  Tool.video: ToolInfo('Video\nto MP3', Icons.video_file_rounded, C.magenta, Color(0xFF3B2470), Color(0xFF24195A)),
  Tool.noise: ToolInfo('Noise\nRemover', Icons.graphic_eq_rounded, C.green, Color(0xFF0F3A44), Color(0xFF0D2B3A)),
  Tool.format: ToolInfo('Format', Icons.swap_horiz_rounded, C.green, Color(0xFF0F2E5E), Color(0xFF0B2350)),
  Tool.compress: ToolInfo('Compressor', Icons.compress_rounded, C.magenta, Color(0xFF2B1F5C), Color(0xFF24195A)),
};

Future<String?> _pickOne({bool video = false}) async {
  if (video) {
    final r = await FilePicker.platform.pickFiles(type: FileType.video);
    final p = r?.files.firstOrNull?.path;
    if (p != null) return p;
    return null;
  }
  return (await pickAudio()).firstOrNull;
}

/// Opens a tool. If [path] is given, it is used instead of asking for a file.
Future<void> openTool(BuildContext context, Tool tool, {String? path}) async {
  final nav = Navigator.of(context);
  Future<String?> one({bool video = false}) async => path ?? await _pickOne(video: video);
  void go(Widget w) => nav.push(MaterialPageRoute(builder: (_) => w));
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
      if (p != null) go(EditorScreen(project: p, hint: 'Tap + Add Audio to put audio at the playhead'));
    case Tool.insert:
      final f = await one();
      if (f == null || !context.mounted) return;
      final p = await createProject(context, [f]);
      if (p != null) go(EditorScreen(project: p, hint: 'Slide the timeline to place the playhead, then tap + Add Audio'));
    case Tool.mix:
      final fs = path != null ? [path] : await pickAudio(multi: true);
      if (fs.isEmpty || !context.mounted) return;
      final p = await createProject(context, fs, ownTracks: true);
      if (p != null) go(EditorScreen(project: p, hint: 'Each file is on its own track. Tap a clip, then drag it anywhere'));
  }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      drawer: const _AppDrawer(),
      body: GradientBg(
        child: SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOut,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a),
                child: child,
              ),
            ),
            child: tab == 0
                ? HomePage(key: ValueKey('h$refresh'), onChanged: () => setState(() => refresh++))
                : OutputsPage(key: ValueKey('o$refresh')),
          ),
        ),
      ),
      bottomNavigationBar: _BottomNav(
        index: tab,
        onTap: (i) {
          if (i == tab) return;
          HapticFeedback.selectionClick();
          setState(() {
            tab = i;
            refresh++;
          });
        },
      ),
    );
  }
}

class _BottomNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const _BottomNav({required this.index, required this.onTap});

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, String label) {
      final on = i == index;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(i),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedScale(
              scale: on ? 1.12 : 1,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              child: Icon(icon, size: 30, color: on ? C.accent : C.muted),
            ),
            const SizedBox(height: 4),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? C.accent : C.muted),
              child: Text(label),
            ),
          ]),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF121735),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 20, offset: Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 74,
          child: Row(children: [
            item(0, Icons.home_rounded, 'Create'),
            item(1, Icons.folder_special_rounded, 'Outputs'),
          ]),
        ),
      ),
    );
  }
}

class _AppDrawer extends StatelessWidget {
  const _AppDrawer();
  @override
  Widget build(BuildContext context) => Drawer(
        backgroundColor: C.bg,
        child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 24, 20, 8),
              child: Row(children: [
                LogoMark(size: 52),
                SizedBox(width: 14),
                Text.rich(TextSpan(children: [
                  TextSpan(text: 'Audio ', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                  TextSpan(text: 'Studio', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.accent)),
                ])),
              ]),
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.school_rounded, color: C.accent),
              title: const Text('How to use'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                    context, fadeRoute(IntroScreen(home: () => const Shell(), replay: true)));
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_rounded, color: C.teal),
              title: const Text('Where are my files?'),
              onTap: () async {
                final d = await FF.outDir();
                if (!context.mounted) return;
                Navigator.pop(context);
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: C.surface,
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
              child: Text('Version 2.0 · Works offline · No ads', style: TextStyle(color: C.muted, fontSize: 12)),
            ),
          ]),
        ),
      );
}

// ======================= HOME =======================
class HomePage extends StatefulWidget {
  final VoidCallback onChanged;
  const HomePage({super.key, required this.onChanged});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  late final AnimationController intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();

  @override
  void dispose() {
    intro.dispose();
    super.dispose();
  }

  Widget _tile(Tool t, int order, {double height = 104, double iconBox = 52}) {
    final info = toolInfo[t]!;
    final a = CurvedAnimation(
      parent: intro,
      curve: Interval((order * 0.06).clamp(0.0, 0.6), (order * 0.06 + 0.4).clamp(0.0, 1.0), curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: a,
      builder: (_, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, 24 * (1 - a.value)), child: child),
      ),
      child: PressScale(
        onTap: () async {
          HapticFeedback.lightImpact();
          await openTool(context, t);
          widget.onChanged();
        },
        child: Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [info.g1, info.g2]),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: iconBox,
              height: iconBox,
              decoration: BoxDecoration(
                color: info.color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(info.icon, color: info.color, size: iconBox * 0.56),
            ),
            const SizedBox(height: 8),
            Text(info.name,
                textAlign: TextAlign.center,
                style: TextStyle(color: info.color, fontWeight: FontWeight.w700, fontSize: 15, height: 1.15)),
          ]),
        ),
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Text(t, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Color(0xFFC9CEE6))),
      );

  Widget _grid(List<Tool> tools, int startOrder) => GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.08,
        children: [for (int i = 0; i < tools.length; i++) _tile(tools[i], startOrder + i)],
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 110), children: [
      Row(children: [
        IconButton(
          icon: const Icon(Icons.menu_rounded, size: 28),
          onPressed: () => Scaffold.of(context).openDrawer(),
        ),
        const SizedBox(width: 4),
        const Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: 'Audio ', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            TextSpan(text: 'Studio', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: C.accent)),
          ])),
        ),
        Container(
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
          child: IconButton(
            icon: const Icon(Icons.help_outline_rounded, size: 22),
            onPressed: () => Navigator.push(context, fadeRoute(IntroScreen(home: () => const Shell(), replay: true))),
          ),
        ),
      ]),
      _section('Audio Editing'),
      Row(children: [
        Expanded(child: _tile(Tool.trim, 0, height: 118, iconBox: 58)),
        const SizedBox(width: 10),
        Expanded(child: _tile(Tool.multitrack, 1, height: 118, iconBox: 58)),
      ]),
      const SizedBox(height: 10),
      _grid(const [Tool.merge, Tool.mix, Tool.split, Tool.insert, Tool.volume], 2),
      _section('Audio Processing'),
      _grid(const [Tool.video, Tool.noise, Tool.format, Tool.compress], 7),
    ]);
  }
}

/// Shrinks slightly while pressed.
class PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const PressScale({super.key, required this.child, required this.onTap});
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapDown: (_) => setState(() => down = true),
        onTapCancel: () => setState(() => down = false),
        onTapUp: (_) => setState(() => down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: down ? 0.95 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

// ======================= OUTPUTS =======================
(String, Color) tagFor(String path) {
  final n = baseName(path).toLowerCase();
  if (n.endsWith('_trimmed')) return ('Trim', C.teal);
  if (n.contains('_part')) return ('Split', C.cyan);
  if (n.startsWith('merged')) return ('Merge', C.green);
  if (n.endsWith('_boosted')) return ('Volume', C.green);
  if (n.endsWith('_clean')) return ('Noise', C.green);
  if (n.endsWith('_audio')) return ('Video→MP3', C.magenta);
  if (n.endsWith('_converted')) return ('Format', C.green);
  if (n.endsWith('_compressed')) return ('Compress', C.magenta);
  return ('Mix', C.amber);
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
    await Navigator.push(context, MaterialPageRoute(builder: (_) => EditorScreen(project: p)));
    _load();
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
        items.add((f.statSync().modified, FileTile(key: ValueKey(f.path), file: f, onChanged: _load)));
      }
    }
    items.sort((a, b) => b.$1.compareTo(a.$1));
    final loading = files == null || projects == null;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 110), children: [
      Row(children: [
        const Expanded(child: Text('Outputs', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800))),
        Container(
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
          child: IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'New multi-track project',
            onPressed: () async {
              final p = await createProject(context, []);
              if (p != null) _openProject(p);
            },
          ),
        ),
      ]),
      const SizedBox(height: 12),
      ChoiceRow<int>(
        values: const [0, 1, 2],
        selected: filter,
        label: (v) => const ['All', 'Audio', 'Projects'][v],
        onChanged: (v) => setState(() => filter = v),
      ),
      const SizedBox(height: 14),
      if (loading) const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator(color: C.accent))),
      if (!loading && items.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 80),
          child: Column(children: [
            Icon(Icons.library_music_rounded, size: 52, color: C.border),
            SizedBox(height: 12),
            Text('Nothing here yet', style: TextStyle(color: C.muted)),
          ]),
        ),
      for (int i = 0; i < items.length; i++)
        TweenAnimationBuilder<double>(
          key: ValueKey('it$i$filter'),
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: 250 + (i * 40).clamp(0, 400)),
          curve: Curves.easeOutCubic,
          builder: (_, v, child) =>
              Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: child)),
          child: items[i].$2,
        ),
    ]);
  }

  Widget _projectTile(Project p) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Box(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          onTap: () => _openProject(p),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: C.amber.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.multitrack_audio_rounded, color: C.amber),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('Multi-track · ${p.tracks.length} tracks · ${fmtTime(p.length)}',
                    style: const TextStyle(color: C.muted, fontSize: 12)),
              ]),
            ),
            _Tag('Project', C.amber),
            IconButton(
              icon: const Icon(Icons.more_vert_rounded, color: C.muted),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: C.surface,
                    title: const Text('Delete project?'),
                    content: Text(p.name),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Delete', style: TextStyle(color: C.amber))),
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

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag(this.text, this.color);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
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

  @override
  void initState() {
    super.initState();
    _now.addListener(_rebuild);
  }

  @override
  void dispose() {
    _now.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _toggle() async {
    final path = widget.file.path;
    if (_playingPath == path && _player.playing) {
      await _player.pause();
      _playingPath = null;
    } else {
      _playingPath = path;
      try {
        await _player.setFilePath(path);
        _player.play();
      } catch (_) {}
    }
    _now.value = _playingPath;
    _rebuild();
  }

  Future<void> _menu() async {
    final a = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(leading: const Icon(Icons.share_rounded), title: const Text('Share'), onTap: () => Navigator.pop(ctx, 'share')),
          ListTile(
              leading: const Icon(Icons.auto_fix_high_rounded), title: const Text('Edit with a tool'), onTap: () => Navigator.pop(ctx, 'tool')),
          ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: C.amber),
              title: const Text('Delete'),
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
          backgroundColor: C.surface,
          title: const Text('Delete file?'),
          content: Text(fileName(widget.file.path)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: C.amber))),
          ],
        ),
      );
      if (ok == true) {
        if (_playingPath == widget.file.path) await _player.stop();
        try {
          widget.file.deleteSync();
        } catch (_) {}
        widget.onChanged();
      }
    } else {
      final tool = await showModalBottomSheet<Tool>(
        context: context,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (ctx) => SafeArea(
          child: Wrap(
            children: [Tool.trim, Tool.split, Tool.volume, Tool.noise, Tool.format, Tool.compress, Tool.multitrack]
                .map((t) => ListTile(
                      leading: Icon(toolInfo[t]!.icon, color: toolInfo[t]!.color),
                      title: Text(toolInfo[t]!.name.replaceAll('\n', ' ')),
                      onTap: () => Navigator.pop(ctx, t),
                    ))
                .toList(),
          ),
        ),
      );
      if (tool != null && mounted) await openTool(context, tool, path: widget.file.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    FileStat? st;
    try {
      st = widget.file.statSync();
    } catch (_) {}
    final size = st?.size ?? 0;
    final isPlaying = _playingPath == widget.file.path && _player.playing;
    final ext = widget.file.path.split('.').last.toUpperCase();
    final (tag, col) = tagFor(widget.file.path);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Box(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        onTap: _toggle,
        child: Row(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: isPlaying ? C.accentGrad : null,
              color: isPlaying ? null : col.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(isPlaying ? Icons.pause_rounded : Icons.music_note_rounded, color: isPlaying ? Colors.white : col),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(fileName(widget.file.path),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('$ext · ${fmtSize(size)}${st == null ? '' : ' · ${_ago(st.modified)}'}',
                  style: const TextStyle(color: C.muted, fontSize: 12)),
            ]),
          ),
          _Tag(tag, col),
          IconButton(icon: const Icon(Icons.more_vert_rounded, color: C.muted), onPressed: _menu),
        ]),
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

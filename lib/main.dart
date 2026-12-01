import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'core/ff.dart';
import 'core/theme.dart';
import 'project/editor.dart';
import 'project/model.dart';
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
        home: const Shell(),
      );
}

enum Tool { trim, split, merge, multitrack, insert, mix, volume, noise }

const _toolInfo = {
  Tool.trim: ('Trim', Icons.content_cut_rounded),
  Tool.split: ('Split', Icons.call_split_rounded),
  Tool.merge: ('Merge', Icons.call_merge_rounded),
  Tool.multitrack: ('Multi-track', Icons.view_stream_rounded),
  Tool.insert: ('Insert', Icons.input_rounded),
  Tool.mix: ('Mix', Icons.tune_rounded),
  Tool.volume: ('Volume', Icons.volume_up_rounded),
  Tool.noise: ('Noise', Icons.graphic_eq_rounded),
};

/// Opens a tool. If [path] is given, it is used instead of asking for a file.
Future<void> openTool(BuildContext context, Tool tool, {String? path}) async {
  Future<String?> one() async => path ?? (await pickAudio()).firstOrNull;
  final nav = Navigator.of(context);
  switch (tool) {
    case Tool.trim:
      final f = await one();
      if (f != null) nav.push(MaterialPageRoute(builder: (_) => TrimScreen(path: f)));
    case Tool.split:
      final f = await one();
      if (f != null) nav.push(MaterialPageRoute(builder: (_) => SplitScreen(path: f)));
    case Tool.volume:
      final f = await one();
      if (f != null) nav.push(MaterialPageRoute(builder: (_) => VolumeScreen(path: f)));
    case Tool.noise:
      final f = await one();
      if (f != null) nav.push(MaterialPageRoute(builder: (_) => NoiseScreen(path: f)));
    case Tool.merge:
      final fs = path != null ? [path] : await pickAudio(multi: true);
      if (fs.isNotEmpty) nav.push(MaterialPageRoute(builder: (_) => MergeScreen(paths: fs)));
    case Tool.multitrack:
      if (!context.mounted) return;
      final p = await createProject(context, path != null ? [path] : []);
      if (p != null) {
        nav.push(MaterialPageRoute(
            builder: (_) => EditorScreen(project: p, hint: 'Tap Insert to add audio at the playhead')));
      }
    case Tool.insert:
      final f = await one();
      if (f == null || !context.mounted) return;
      final p = await createProject(context, [f]);
      if (p != null) {
        nav.push(MaterialPageRoute(
            builder: (_) => EditorScreen(
                project: p, hint: 'Tap the ruler to place the playhead, then tap Insert')));
      }
    case Tool.mix:
      final fs = path != null ? [path] : await pickAudio(multi: true);
      if (fs.isEmpty || !context.mounted) return;
      final p = await createProject(context, fs, ownTracks: true);
      if (p != null) {
        nav.push(MaterialPageRoute(
            builder: (_) => EditorScreen(project: p, hint: 'Each file is on its own track. Drag a selected clip to move it')));
      }
  }
}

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
    final pages = [
      HomePage(key: ValueKey('h$refresh'), onChanged: () => setState(() => refresh++)),
      ProjectsPage(key: ValueKey('p$refresh')),
      FilesPage(key: ValueKey('f$refresh')),
    ];
    return Scaffold(
      body: SafeArea(child: pages[tab]),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF12151A),
        indicatorColor: C.accent.withValues(alpha: 0.18),
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() {
          tab = i;
          refresh++;
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.layers_rounded), label: 'Projects'),
          NavigationDestination(icon: Icon(Icons.library_music_rounded), label: 'My Files'),
        ],
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  final VoidCallback onChanged;
  const HomePage({super.key, required this.onChanged});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<File> recent = [];

  @override
  void initState() {
    super.initState();
    FF.outputs().then((f) {
      if (mounted) setState(() => recent = f.take(5).toList());
    });
  }

  Future<void> _openAny() async {
    final f = (await pickAudio()).firstOrNull;
    if (f == null || !mounted) return;
    final tool = await showModalBottomSheet<Tool>(
      context: context,
      backgroundColor: C.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fileName(f), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('What do you want to do?', style: TextStyle(color: C.muted)),
            const SizedBox(height: 14),
            _ToolGrid(onTap: (t) => Navigator.pop(ctx, t)),
          ]),
        ),
      ),
    );
    if (tool != null && mounted) await openTool(context, tool, path: f);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 18), children: [
      const Text.rich(TextSpan(children: [
        TextSpan(text: 'Audio ', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        TextSpan(text: 'Studio', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.accent)),
      ])),
      const SizedBox(height: 16),
      Box(
        onTap: _openAny,
        color: const Color(0xFF2A1416),
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.add_rounded, color: C.onAccent, size: 30),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Open audio or video', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 3),
              Text('MP3, WAV, M4A, AAC, FLAC, MP4…', style: TextStyle(color: C.muted, fontSize: 12)),
            ]),
          ),
        ]),
      ),
      const Label('Tools'),
      _ToolGrid(onTap: (t) async {
        await openTool(context, t);
        widget.onChanged();
      }),
      if (recent.isNotEmpty) ...[
        const Label('Recent saves'),
        ...recent.map((f) => FileTile(file: f, onChanged: widget.onChanged)),
      ],
    ]);
  }
}

class _ToolGrid extends StatelessWidget {
  final ValueChanged<Tool> onTap;
  const _ToolGrid({required this.onTap});
  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.95,
        children: Tool.values.map((t) {
          final (name, icon) = _toolInfo[t]!;
          return Box(
            padding: EdgeInsets.zero,
            onTap: () => onTap(t),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: C.accent, size: 24),
                const SizedBox(height: 8),
                Text(name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ]),
            ),
          );
        }).toList(),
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
    if (mounted) setState(() {});
  }

  Future<void> _menu() async {
    final a = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.share_rounded), title: const Text('Share'), onTap: () => Navigator.pop(ctx, 'share')),
          ListTile(leading: const Icon(Icons.build_rounded), title: const Text('Edit with a tool'), onTap: () => Navigator.pop(ctx, 'tool')),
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
        try {
          widget.file.deleteSync();
        } catch (_) {}
        widget.onChanged();
      }
    } else {
      final tool = await showModalBottomSheet<Tool>(
        context: context,
        backgroundColor: C.surface,
        builder: (ctx) => SafeArea(
          child: Padding(padding: const EdgeInsets.all(18), child: _ToolGrid(onTap: (t) => Navigator.pop(ctx, t))),
        ),
      );
      if (tool != null && mounted) await openTool(context, tool, path: widget.file.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.file.statSync();
    final mb = st.size / (1024 * 1024);
    final isPlaying = _playingPath == widget.file.path;
    final ext = widget.file.path.split('.').last.toUpperCase();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Box(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        onTap: _toggle,
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: const Color(0xFF4A1E20), borderRadius: BorderRadius.circular(12)),
            child: Icon(isPlaying ? Icons.pause_rounded : Icons.music_note_rounded, color: C.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(fileName(widget.file.path),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text('$ext · ${mb.toStringAsFixed(1)} MB · ${_ago(st.modified)}',
                  style: const TextStyle(color: C.muted, fontSize: 12)),
            ]),
          ),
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

class FilesPage extends StatefulWidget {
  const FilesPage({super.key});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  List<File>? files;
  String where = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await FF.outDir();
    final f = await FF.outputs();
    if (mounted) {
      setState(() {
        files = f;
        where = d.path.replaceFirst('/storage/emulated/0/', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 18), children: [
        const Text('My Files', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Saved in $where', style: const TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 16),
        if (files == null) const Center(child: CircularProgressIndicator(color: C.accent)),
        if (files != null && files!.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: Text('Nothing saved yet', style: TextStyle(color: C.muted))),
          ),
        ...?files?.map((f) => FileTile(file: f, onChanged: _load)),
      ]);
}

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key});
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  List<Project>? projects;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await ProjectStore.all();
    if (mounted) setState(() => projects = p);
  }

  Future<void> _open(Project p) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => EditorScreen(project: p)));
    _load();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 18), children: [
        Row(children: [
          const Expanded(child: Text('Projects', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
          FilledButton.icon(
            onPressed: () async {
              final p = await createProject(context, []);
              if (p != null) _open(p);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('New'),
          ),
        ]),
        const SizedBox(height: 4),
        const Text('Multi-track projects save automatically', style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 16),
        if (projects == null) const Center(child: CircularProgressIndicator(color: C.accent)),
        if (projects != null && projects!.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(child: Text('No projects yet', style: TextStyle(color: C.muted))),
          ),
        ...?projects?.map((p) {
          final col = C.trackColors[p.id.hashCode % C.trackColors.length];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Box(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              onTap: () => _open(p),
              child: Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: col.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.view_stream_rounded, color: col),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('${p.tracks.length} tracks · ${fmtTime(p.length)} · ${_ago(p.updated)}',
                        style: const TextStyle(color: C.muted, fontSize: 12)),
                  ]),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: C.muted),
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
        }),
      ]);
}

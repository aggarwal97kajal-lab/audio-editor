import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../widgets/common.dart';
import 'model.dart';

class MixerScreen extends StatefulWidget {
  final Project project;
  const MixerScreen({super.key, required this.project});
  @override
  State<MixerScreen> createState() => _MixerScreenState();
}

class _MixerScreenState extends State<MixerScreen> {
  Project get p => widget.project;

  String _db(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)} dB';
  String _pan(double v) {
    if (v.abs() < 0.05) return 'C';
    return v < 0 ? 'L${(-v * 100).round()}' : 'R${(v * 100).round()}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: topBar(context, 'Mix'),
      body: ListView(padding: const EdgeInsets.symmetric(horizontal: 18), children: [
        Text(p.name, style: const TextStyle(color: C.muted, fontSize: 13)),
        const SizedBox(height: 4),
        const Text('Set each track\'s level and pan. Double-tap a fader to reset.',
            style: TextStyle(color: C.muted, fontSize: 12)),
        const SizedBox(height: 16),
        if (p.tracks.isEmpty)
          const Padding(
            padding: EdgeInsets.all(30),
            child: Center(child: Text('No tracks yet', style: TextStyle(color: C.muted))),
          ),
        SizedBox(
          height: 390,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: p.tracks.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => _strip(p.tracks[i]),
          ),
        ),
        const Label('Master'),
        Box(
          child: Column(children: [
            SliderRow(
              text: 'Master volume',
              valueText: _db(p.masterDb),
              value: p.masterDb,
              min: -20,
              max: 10,
              divisions: 60,
              onChanged: (v) => setState(() => p.masterDb = v),
            ),
            SwitchRow('Prevent clipping (limiter)', p.limiter, (v) => setState(() => p.limiter = v)),
          ]),
        ),
        const SizedBox(height: 20),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Btn('Done', onTap: () => Navigator.pop(context)),
        ),
      ),
    );
  }

  Widget _strip(Track t) {
    final col = C.trackColors[t.colorIndex % C.trackColors.length];
    return SizedBox(
      width: 84,
      child: Box(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Column(children: [
          Text(t.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: col, fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 4),
          Text(_db(t.volDb), style: const TextStyle(fontSize: 11)),
          Expanded(
            child: GestureDetector(
              onDoubleTap: () => setState(() => t.volDb = 0),
              child: RotatedBox(
                quarterTurns: 3,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(activeTrackColor: col, trackHeight: 8),
                  child: Slider(
                    value: t.volDb.clamp(-30.0, 12.0).toDouble(),
                    min: -30,
                    max: 12,
                    onChanged: (v) => setState(() => t.volDb = v),
                  ),
                ),
              ),
            ),
          ),
          Text('Pan ${_pan(t.pan)}', style: const TextStyle(fontSize: 10, color: C.muted)),
          GestureDetector(
            onDoubleTap: () => setState(() => t.pan = 0),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: C.border,
                thumbColor: col,
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(value: t.pan, min: -1, max: 1, onChanged: (v) => setState(() => t.pan = v)),
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _ms('M', t.mute, C.amber, () => setState(() => t.mute = !t.mute)),
            const SizedBox(width: 6),
            _ms('S', t.solo, C.teal, () => setState(() => t.solo = !t.solo)),
          ]),
        ]),
      ),
    );
  }

  Widget _ms(String l, bool on, Color c, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 28,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? c : const Color(0xFF23272F), borderRadius: BorderRadius.circular(6)),
          child: Text(l, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: on ? C.onAccent : C.muted)),
        ),
      );
}

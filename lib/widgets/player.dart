import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/theme.dart';
import 'premium.dart';

/// Big gradient play button. Shows a pulsing glow ring while playing.
class PlayCircle extends StatefulWidget {
  final bool playing;
  final VoidCallback onTap;
  final double size;
  final bool busy;
  const PlayCircle({super.key, required this.playing, required this.onTap, this.size = 64, this.busy = false});
  @override
  State<PlayCircle> createState() => _PlayCircleState();
}

class _PlayCircleState extends State<PlayCircle> with SingleTickerProviderStateMixin {
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void initState() {
    super.initState();
    if (widget.playing) pulse.repeat();
  }

  @override
  void didUpdateWidget(covariant PlayCircle old) {
    super.didUpdateWidget(old);
    if (widget.playing && !pulse.isAnimating) pulse.repeat();
    if (!widget.playing && pulse.isAnimating) {
      pulse.stop();
      pulse.value = 0;
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return PressScale(
      onTap: widget.onTap,
      scale: 0.9,
      child: SizedBox(
        width: s + 24,
        height: s + 24,
        child: Stack(alignment: Alignment.center, children: [
          AnimatedBuilder(
            animation: pulse,
            builder: (_, __) {
              final v = pulse.value;
              return Container(
                width: s + 24 * v,
                height: s + 24 * v,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: C.accent.withValues(alpha: widget.playing ? 0.5 * (1 - v) : 0), width: 2),
                ),
              );
            },
          ),
          Container(
            width: s,
            height: s,
            decoration: BoxDecoration(
              gradient: C.accentGrad,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: C.accent.withValues(alpha: widget.playing ? 0.65 : 0.45), blurRadius: widget.playing ? 30 : 22, offset: const Offset(0, 8)),
              ],
            ),
            foregroundDecoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [Colors.white.withValues(alpha: 0.3), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: widget.busy
                  ? SizedBox(
                      key: const ValueKey('b'),
                      width: s * 0.36,
                      height: s * 0.36,
                      child: const CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                    )
                  : Icon(widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      key: ValueKey(widget.playing), color: Colors.white, size: s * 0.52),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Rewind / play-pause / forward row bound to a just_audio player.
class Transport extends StatelessWidget {
  final AudioPlayer player;
  final VoidCallback? onPlay; // optional custom play (e.g. play selection)
  const Transport({super.key, required this.player, this.onPlay});

  @override
  Widget build(BuildContext context) => StreamBuilder<PlayerState>(
        stream: player.playerStateStream,
        builder: (_, snap) {
          final playing = snap.data?.playing ?? false;
          return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
              iconSize: 30,
              icon: const Icon(Icons.replay_5_rounded),
              onPressed: () => player.seek(player.position - const Duration(seconds: 5)),
            ),
            const SizedBox(width: 18),
            PlayCircle(
              playing: playing,
              onTap: () {
                if (playing) {
                  player.pause();
                } else if (onPlay != null) {
                  onPlay!();
                } else {
                  if (player.processingState == ProcessingState.completed) player.seek(Duration.zero);
                  player.play();
                }
              },
            ),
            const SizedBox(width: 18),
            IconButton(
              iconSize: 30,
              icon: const Icon(Icons.forward_5_rounded),
              onPressed: () => player.seek(player.position + const Duration(seconds: 5)),
            ),
          ]);
        },
      );
}

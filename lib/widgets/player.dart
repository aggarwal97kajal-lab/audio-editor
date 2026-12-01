import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/theme.dart';

class PlayCircle extends StatelessWidget {
  final bool playing;
  final VoidCallback onTap;
  final double size;
  final bool busy;
  const PlayCircle({super.key, required this.playing, required this.onTap, this.size = 58, this.busy = false});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: busy ? null : onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: C.accentGrad,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: C.accent.withValues(alpha: 0.4), blurRadius: 18, offset: const Offset(0, 6))],
          ),
          child: busy
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: C.onAccent))
              : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: C.onAccent, size: size * 0.55),
        ),
      );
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

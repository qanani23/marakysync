import 'package:flutter/material.dart';

import '../../lrc/lrc_exporter.dart';
import '../../services/audio_service.dart';

class TransportBar extends StatefulWidget {
  const TransportBar({
    super.key,
    required this.audioService,
    required this.onPickAudio,
  });

  final AudioService audioService;
  final VoidCallback onPickAudio;

  @override
  State<TransportBar> createState() => _TransportBarState();
}

class _TransportBarState extends State<TransportBar> {
  int? _draggingPositionMs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.audioService,
      builder: (context, _) {
        final audio = widget.audioService;
        final durationMs = audio.durationMs;
        final rawPos = _draggingPositionMs ?? audio.positionMs;
        final displayPosMs = durationMs > 0 ? rawPos.clamp(0, durationMs) : 0;

        return Material(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // File name + Pick Audio button row
                Row(
                  children: [
                    Icon(
                      Icons.audio_file,
                      size: 20,
                      color: audio.isLoaded
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        audio.isLoading
                            ? 'Loading audio...'
                            : (audio.fileName ?? 'No audio loaded'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      child: TextButton.icon(
                        onPressed: audio.isLoading ? null : widget.onPickAudio,
                        icon: const Icon(Icons.folder_open),
                        label: Text(audio.isLoaded ? 'Change' : 'Open Audio'),
                      ),
                    ),
                  ],
                ),

                // Seek bar + timestamps (mm:ss.xx)
                Row(
                  children: [
                    Text(
                      formatTimestamp(displayPosMs),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: durationMs > 0
                            ? displayPosMs.toDouble()
                            : 0.0,
                        min: 0.0,
                        max: durationMs > 0 ? durationMs.toDouble() : 1.0,
                        onChanged: audio.isLoaded && durationMs > 0
                            ? (v) {
                                setState(() {
                                  _draggingPositionMs = v.round();
                                });
                              }
                            : null,
                        onChangeEnd: audio.isLoaded && durationMs > 0
                            ? (v) {
                                final target = v.round();
                                setState(() {
                                  _draggingPositionMs = null;
                                });
                                audio.seekTo(target);
                              }
                            : null,
                      ),
                    ),
                    Text(
                      formatTimestamp(durationMs),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),

                // Transport buttons + speed selector
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _TransportIconButton(
                          tooltip: 'Skip back 3 s',
                          icon: Icons.replay_5,
                          label: '-3s',
                          onPressed: audio.isLoaded
                              ? () => audio.skipBy(-3000)
                              : null,
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 56,
                          height: 48,
                          child: FilledButton(
                            onPressed: audio.isLoaded
                                ? audio.togglePlayPause
                                : null,
                            style: FilledButton.styleFrom(
                              padding: EdgeInsets.zero,
                            ),
                            child: Icon(
                              audio.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow,
                              size: 28,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        _TransportIconButton(
                          tooltip: 'Skip forward 3 s',
                          icon: Icons.forward_5,
                          label: '+3s',
                          onPressed: audio.isLoaded
                              ? () => audio.skipBy(3000)
                              : null,
                        ),
                      ],
                    ),
                    SegmentedButton<double>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 0.5, label: Text('0.5x')),
                        ButtonSegment(value: 0.75, label: Text('0.75x')),
                        ButtonSegment(value: 1.0, label: Text('1.0x')),
                      ],
                      selected: {audio.speed},
                      onSelectionChanged: (selection) {
                        if (selection.isNotEmpty) {
                          audio.setSpeed(selection.first);
                        }
                      },
                      style: ButtonStyle(
                        minimumSize: WidgetStateProperty.all(const Size(48, 48)),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TransportIconButton extends StatelessWidget {
  const _TransportIconButton({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 2),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}

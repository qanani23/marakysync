import 'package:flutter/material.dart';

import '../../lrc/lrc_exporter.dart';
import '../../lrc/lrc_line.dart';
import '../../services/audio_service.dart';
import '../../state/editor_controller.dart';

class PreviewView extends StatefulWidget {
  const PreviewView({
    super.key,
    required this.controller,
    required this.audioService,
    required this.onBackToEditing,
  });

  final EditorController controller;
  final AudioService audioService;
  final VoidCallback onBackToEditing;

  @override
  State<PreviewView> createState() => _PreviewViewState();
}

class _PreviewViewState extends State<PreviewView> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = <int, GlobalKey>{};
  int _lastScrolledPreviewIndex = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToInitialLine();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<_PreviewEntry> _buildSyncedEntries() {
    final entries = <_PreviewEntry>[];
    final lines = widget.controller.lines;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.timeMs != null) {
        entries.add(_PreviewEntry(sourceIndex: i, line: line));
      }
    }
    entries.sort((a, b) {
      final cmp = a.line.timeMs!.compareTo(b.line.timeMs!);
      return cmp != 0 ? cmp : a.sourceIndex.compareTo(b.sourceIndex);
    });
    return entries;
  }

  /// Binary search returning the index in [entries] of the LAST line whose
  /// `timeMs <= positionMs`, or `-1` if before the first synced line.
  static int findActivePreviewIndex(
    List<_PreviewEntry> entries,
    int positionMs,
  ) {
    if (entries.isEmpty) return -1;
    var low = 0;
    var high = entries.length - 1;
    var best = -1;
    while (low <= high) {
      final mid = low + ((high - low) >> 1);
      final t = entries[mid].line.timeMs!;
      if (t <= positionMs) {
        best = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return best;
  }

  void _scrollToInitialLine() {
    final entries = _buildSyncedEntries();
    if (entries.isEmpty) return;

    final activeIdx = findActivePreviewIndex(
      entries,
      widget.audioService.positionMs,
    );
    if (activeIdx >= 0) {
      _lastScrolledPreviewIndex = activeIdx;
      _centerEntry(activeIdx, animate: false);
      return;
    }

    final selectedSourceIdx = widget.controller.selectedIndex;
    if (selectedSourceIdx != null) {
      final entryIdx = entries.indexWhere(
        (e) => e.sourceIndex == selectedSourceIdx,
      );
      if (entryIdx >= 0) {
        _centerEntry(entryIdx, animate: false);
      }
    }
  }

  void _centerEntry(int previewIndex, {bool animate = true}) {
    if (!_scrollController.hasClients || previewIndex < 0) return;
    final ctx = _itemKeys[previewIndex]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: animate ? const Duration(milliseconds: 320) : Duration.zero,
        curve: Curves.easeInOutCubic,
      );
      return;
    }

    const estimatedExtent = 64.0;
    final viewport = _scrollController.position.viewportDimension;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final target = (previewIndex * estimatedExtent - viewport * 0.1)
        .clamp(0.0, maxScroll);
    if (animate) {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  GlobalKey _keyFor(int previewIndex) {
    return _itemKeys.putIfAbsent(previewIndex, () => GlobalKey());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.audioService]),
      builder: (context, _) {
        final entries = _buildSyncedEntries();
        final activeIdx = findActivePreviewIndex(
          entries,
          widget.audioService.positionMs,
        );

        if (activeIdx != _lastScrolledPreviewIndex) {
          _lastScrolledPreviewIndex = activeIdx;
          if (activeIdx >= 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _centerEntry(activeIdx, animate: true);
              }
            });
          }
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Text(
                    'Preview',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    child: FilledButton.tonalIcon(
                      onPressed: widget.onBackToEditing,
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Back to editing'),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Text(
                        'No synced lines yet. Sync some lines to preview.',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final verticalPadding =
                            (constraints.maxHeight * 0.4).clamp(40.0, 260.0);
                        return ListView.builder(
                          controller: _scrollController,
                          padding: EdgeInsets.symmetric(
                            vertical: verticalPadding,
                            horizontal: 16,
                          ),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            final isActive = index == activeIdx;
                            final isGap = entry.line.text.isEmpty;
                            final displayText =
                                isGap ? '• • •' : entry.line.text;

                            return KeyedSubtree(
                              key: _keyFor(index),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => widget.audioService
                                    .seekTo(entry.line.timeMs!),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 12,
                                  ),
                                  child: AnimatedOpacity(
                                    duration:
                                        const Duration(milliseconds: 220),
                                    curve: Curves.easeOut,
                                    opacity: isActive ? 1.0 : 0.42,
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Text(
                                          formatTimestamp(entry.line.timeMs!),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                            color: isActive
                                                ? colors.primary
                                                : colors.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: AnimatedDefaultTextStyle(
                                            duration: const Duration(
                                              milliseconds: 220,
                                            ),
                                            curve: Curves.easeOut,
                                            style: (isActive
                                                    ? theme
                                                        .textTheme.headlineSmall
                                                    : theme
                                                        .textTheme.titleMedium)!
                                                .copyWith(
                                              fontWeight: isActive
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                              fontStyle: isGap
                                                  ? FontStyle.italic
                                                  : FontStyle.normal,
                                              color: isActive
                                                  ? colors.onSurface
                                                  : colors.onSurfaceVariant,
                                            ),
                                            child: Text(displayText),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _PreviewEntry {
  const _PreviewEntry({
    required this.sourceIndex,
    required this.line,
  });

  final int sourceIndex;
  final LrcLine line;
}

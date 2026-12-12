import 'package:flutter/material.dart';

import '../../lrc/lrc_exporter.dart';
import '../../lrc/lrc_line.dart';

enum RowAction { edit, insertBelow, insertGap, delete }

class LyricRowTile extends StatelessWidget {
  const LyricRowTile({
    super.key,
    required this.index,
    required this.line,
    required this.isSelected,
    required this.isNextToSync,
    required this.isOutOfOrder,
    required this.onTap,
    this.onEditText,
    this.onRowAction,
  });

  final int index;
  final LrcLine line;
  final bool isSelected;
  final bool isNextToSync;
  final bool isOutOfOrder;
  final VoidCallback onTap;
  final VoidCallback? onEditText;
  final void Function(RowAction action)? onRowAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSynced = line.isSynced;
    final isGap = line.text.isEmpty;

    Color backgroundColor;
    BorderSide borderSide;

    if (isNextToSync && isSelected) {
      backgroundColor = colors.primaryContainer.withValues(alpha: 0.7);
      borderSide = BorderSide(color: colors.primary, width: 2);
    } else if (isNextToSync) {
      backgroundColor = colors.primaryContainer.withValues(alpha: 0.35);
      borderSide = BorderSide(color: colors.primary, width: 1.5);
    } else if (isSelected) {
      backgroundColor = colors.secondaryContainer.withValues(alpha: 0.6);
      borderSide = BorderSide(color: colors.secondary, width: 1.5);
    } else if (isSynced) {
      backgroundColor = colors.surfaceContainerLow;
      borderSide = BorderSide(color: colors.outlineVariant.withValues(alpha: 0.4));
    } else {
      backgroundColor = colors.surface;
      borderSide = BorderSide(color: colors.outlineVariant.withValues(alpha: 0.25));
    }

    final timeLabel = isSynced ? formatTimestamp(line.timeMs!) : '--:--.--';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: borderSide,
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.only(left: 10, right: 4, top: 6, bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: isNextToSync
                        ? Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: colors.primary,
                          )
                        : Icon(
                            isSynced
                                ? Icons.check_circle_outline
                                : Icons.radio_button_unchecked,
                            size: 16,
                            color: isSynced
                                ? colors.tertiary
                                : colors.onSurfaceVariant.withValues(alpha: 0.5),
                          ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isSynced
                          ? colors.surfaceContainerHighest
                          : colors.surfaceContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      timeLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                        fontWeight:
                            isSynced ? FontWeight.w600 : FontWeight.normal,
                        color: isSynced
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: isSelected && onEditText != null
                          ? onEditText
                          : onTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          isGap ? '(instrumental / gap)' : line.text,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontStyle:
                                isGap ? FontStyle.italic : FontStyle.normal,
                            color: isGap
                                ? colors.onSurfaceVariant
                                : (isSynced || isNextToSync
                                    ? colors.onSurface
                                    : colors.onSurface.withValues(alpha: 0.78)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isOutOfOrder)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Tooltip(
                        message:
                            'Timestamp is earlier than the previous synced line',
                        child: Icon(
                          Icons.warning_amber_rounded,
                          color: colors.error,
                          size: 20,
                        ),
                      ),
                    ),
                  if (onEditText != null)
                    IconButton(
                      onPressed: onEditText,
                      tooltip: 'Edit line text',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                    ),
                  if (onRowAction != null)
                    PopupMenuButton<RowAction>(
                      tooltip: 'Row actions',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onSelected: onRowAction,
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: RowAction.edit,
                          child: ListTile(
                            leading: Icon(Icons.edit_outlined),
                            title: Text('Edit text'),
                            dense: true,
                          ),
                        ),
                        PopupMenuItem(
                          value: RowAction.insertBelow,
                          child: ListTile(
                            leading: Icon(Icons.add),
                            title: Text('Insert row below'),
                            dense: true,
                          ),
                        ),
                        PopupMenuItem(
                          value: RowAction.insertGap,
                          child: ListTile(
                            leading: Icon(Icons.space_bar),
                            title: Text('Insert gap row below'),
                            dense: true,
                          ),
                        ),
                        PopupMenuItem(
                          value: RowAction.delete,
                          child: ListTile(
                            leading: Icon(Icons.delete_outline),
                            title: Text('Delete row'),
                            dense: true,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

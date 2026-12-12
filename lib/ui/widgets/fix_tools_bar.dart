import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/editor_controller.dart';

class FixToolsBar extends StatefulWidget {
  const FixToolsBar({
    super.key,
    required this.controller,
    required this.audioLoaded,
    required this.compact,
    required this.onJump,
    required this.onRemark,
    required this.onEditSelectedText,
  });

  final EditorController controller;
  final bool audioLoaded;
  final bool compact;
  final void Function(int timeMs) onJump;
  final VoidCallback onRemark;
  final VoidCallback onEditSelectedText;

  @override
  State<FixToolsBar> createState() => _FixToolsBarState();
}

class _FixToolsBarState extends State<FixToolsBar> {
  final TextEditingController _offsetController = TextEditingController();

  @override
  void dispose() {
    _offsetController.dispose();
    super.dispose();
  }

  void _applyOffsetFromField() {
    final value = int.tryParse(_offsetController.text.trim());
    if (value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid integer offset in ms.')),
      );
      return;
    }
    widget.controller.applyGlobalOffset(value);
    FocusScope.of(context).unfocus();
  }

  Future<void> _openGlobalOffsetDialog() async {
    final result = await showDialog<int>(
      context: context,
      builder: (context) => const _GlobalOffsetDialog(),
    );
    if (result != null) {
      widget.controller.applyGlobalOffset(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final selected = ctrl.selectedLine;
        final selectedIdx = ctrl.selectedIndex;
        final hasSelection = selected != null && selectedIdx != null;
        final hasSelectedTime = selected?.timeMs != null;
        final hasAnySynced = ctrl.syncedCount > 0;

        final buttons = <Widget>[
          _ToolButton(
            label: '-100 ms',
            onPressed: hasSelectedTime ? () => ctrl.nudgeSelected(-100) : null,
          ),
          _ToolButton(
            label: '-10 ms',
            onPressed: hasSelectedTime ? () => ctrl.nudgeSelected(-10) : null,
          ),
          _ToolButton(
            label: '+10 ms',
            onPressed: hasSelectedTime ? () => ctrl.nudgeSelected(10) : null,
          ),
          _ToolButton(
            label: '+100 ms',
            onPressed: hasSelectedTime ? () => ctrl.nudgeSelected(100) : null,
          ),
          _ToolButton(
            label: 'Re-mark',
            icon: Icons.gps_fixed,
            onPressed: hasSelection ? widget.onRemark : null,
          ),
          _ToolButton(
            label: 'Jump',
            icon: Icons.play_circle_outline,
            onPressed: hasSelectedTime && widget.audioLoaded
                ? () => widget.onJump(selected!.timeMs!)
                : null,
          ),
          _ToolButton(
            label: 'Clear time',
            icon: Icons.clear,
            onPressed: hasSelectedTime ? ctrl.clearSelectedTime : null,
          ),
          _ToolButton(
            label: 'Set next-to-sync here',
            icon: Icons.arrow_right_alt,
            onPressed: hasSelection ? ctrl.setNextToSyncSelected : null,
          ),
          _ToolButton(
            label: 'Edit',
            icon: Icons.edit_outlined,
            onPressed: hasSelection ? widget.onEditSelectedText : null,
          ),
          _ToolButton(
            label: '+ Row',
            icon: Icons.add,
            onPressed: hasSelection
                ? () => ctrl.insertRowBelow(selectedIdx, text: '')
                : null,
          ),
          _ToolButton(
            label: '+ Gap',
            icon: Icons.space_bar,
            onPressed: hasSelection
                ? () => ctrl.insertGapRowBelow(selectedIdx)
                : null,
          ),
          _ToolButton(
            label: 'Delete',
            icon: Icons.delete_outline,
            onPressed: hasSelection ? () => ctrl.deleteRow(selectedIdx) : null,
          ),
          if (widget.compact)
            _ToolButton(
              label: 'Global offset',
              icon: Icons.tune,
              onPressed: hasAnySynced ? _openGlobalOffsetDialog : null,
            ),
        ];

        return Material(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: widget.compact
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < buttons.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          buttons[i],
                        ],
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: buttons,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _offsetController,
                              enabled: hasAnySynced,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                signed: true,
                              ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^[+-]?\d*$'),
                                ),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Global offset (ms)',
                                hintText: 'e.g. +150 or -200',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              onSubmitted: (_) => _applyOffsetFromField(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: FilledButton.tonal(
                              onPressed:
                                  hasAnySynced ? _applyOffsetFromField : null,
                              child: const Text('Apply'),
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

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: icon != null
          ? OutlinedButton.icon(
              onPressed: onPressed,
              icon: Icon(icon, size: 16),
              label: Text(label),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            )
          : OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(label),
            ),
    );
  }
}

class _GlobalOffsetDialog extends StatefulWidget {
  const _GlobalOffsetDialog();

  @override
  State<_GlobalOffsetDialog> createState() => _GlobalOffsetDialogState();
}

class _GlobalOffsetDialogState extends State<_GlobalOffsetDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null) {
      setState(() {
        _error = 'Enter an integer number of milliseconds (e.g. 150 or -200).';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Global Offset (ms)'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(signed: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'^[+-]?\d*$')),
        ],
        decoration: InputDecoration(
          labelText: 'Offset in ms (+/-)',
          hintText: 'e.g. +150 or -200',
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../lrc/lrc_exporter.dart';
import '../lrc/lrc_parser.dart';
import '../services/audio_service.dart';
import '../services/autosave_service.dart';
import '../services/settings_service.dart';
import '../state/editor_controller.dart';
import 'widgets/fix_tools_bar.dart';
import 'widgets/lyric_row_tile.dart';
import 'widgets/mark_button.dart';
import 'widgets/preview_view.dart';
import 'widgets/transport_bar.dart';

enum _TopMenuAction { pasteLyrics, loadLrc, exportLrc, settings }

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    this.audioService,
    this.controller,
    this.settingsService,
    this.autosaveService,
  });

  final AudioService? audioService;
  final EditorController? controller;
  final SettingsService? settingsService;
  final AutosaveService? autosaveService;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with WidgetsBindingObserver {
  late final AudioService _audioService;
  late final bool _ownsAudioService;
  late final EditorController _controller;
  late final bool _ownsController;
  late final SettingsService _settingsService;
  late final bool _ownsSettingsService;
  late final AutosaveService _autosaveService;
  late final bool _ownsAutosaveService;

  final ScrollController _syncScrollController = ScrollController();
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};

  String? _lastShownError;
  int? _lastAutoScrolledIndex;
  bool _isPreviewMode = false;
  bool _suppressAutosave = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _ownsAudioService = widget.audioService == null;
    _audioService = widget.audioService ?? AudioService();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? EditorController();
    _ownsSettingsService = widget.settingsService == null;
    _settingsService = widget.settingsService ?? SettingsService();
    _ownsAutosaveService = widget.autosaveService == null;
    _autosaveService = widget.autosaveService ?? AutosaveService();

    _audioService.addListener(_onAudioChanged);
    _controller.addListener(_onControllerChanged);
    _settingsService.addListener(_onSettingsChanged);
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);

    unawaited(_initServices());
  }

  Future<void> _initServices() async {
    await _settingsService.load();
    if (!mounted) return;
    _controller.setLatencyCompensationMs(_settingsService.latencyCompensationMs);

    // Check if there is a previous session to restore on startup when editor is empty.
    if (!_controller.hasLines && !_audioService.isLoaded) {
      final last = await _autosaveService.loadLastSession();
      if (!mounted || last == null) return;
      if (last.rows.isEmpty && last.audioPath == null) return;
      await _promptRestoreSession(last, loadAudioFromSession: true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(_saveSessionImmediately());
    }
  }

  AutosaveSession _buildCurrentSession() {
    return AutosaveSession(
      audioPath: _audioService.filePath,
      audioName: _audioService.fileName,
      audioSize: _audioService.fileSize,
      rows: List.of(_controller.lines),
      metadata: Map.of(_controller.metadata),
      nextToSyncIndex: _controller.nextToSyncIndex,
    );
  }

  void _scheduleAutosave() {
    if (_suppressAutosave) return;
    if (!_controller.hasLines && !_audioService.isLoaded) return;
    _autosaveService.scheduleSave(_buildCurrentSession());
  }

  Future<void> _saveSessionImmediately() async {
    if (_suppressAutosave) return;
    if (!_controller.hasLines && !_audioService.isLoaded) return;
    await _autosaveService.saveNow(_buildCurrentSession());
  }

  void _onSettingsChanged() {
    _controller.setLatencyCompensationMs(_settingsService.latencyCompensationMs);
  }

  bool get _isTextFieldFocused {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (_isTextFieldFocused) return false;
    if (event is! KeyDownEvent) return false;

    final keyboard = HardwareKeyboard.instance;
    final isCtrl = keyboard.isControlPressed || keyboard.isMetaPressed;
    final isShift = keyboard.isShiftPressed;
    final isAlt = keyboard.isAltPressed;
    final key = event.logicalKey;

    if (isCtrl && !isAlt) {
      if (key == LogicalKeyboardKey.keyZ) {
        if (isShift) {
          _controller.redo();
        } else {
          _controller.undo();
        }
        return true;
      }
      if (key == LogicalKeyboardKey.keyY) {
        _controller.redo();
        return true;
      }
      return false;
    }

    if (isAlt) return false;

    if (key == LogicalKeyboardKey.space) {
      if (!_isPreviewMode && _controller.canMark) {
        _triggerMark();
        return true;
      }
      return false;
    }
    if (key == LogicalKeyboardKey.keyP) {
      _audioService.togglePlayPause();
      return true;
    }
    if (key == LogicalKeyboardKey.bracketLeft) {
      _controller.nudgeSelected(isShift ? -10 : -100);
      return true;
    }
    if (key == LogicalKeyboardKey.bracketRight) {
      _controller.nudgeSelected(isShift ? 10 : 100);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _controller.moveSelection(-1);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _controller.moveSelection(1);
      return true;
    }
    if (key == LogicalKeyboardKey.keyJ) {
      _audioService.skipBy(-3000);
      return true;
    }

    return false;
  }

  void _onAudioChanged() {
    final err = _audioService.errorMessage;
    if (err != null && err != _lastShownError && mounted) {
      _lastShownError = err;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } else if (err == null) {
      _lastShownError = null;
    }
  }

  void _onControllerChanged() {
    _scheduleAutosave();
    final target = _controller.nextToSyncIndex;
    if (target != null && target != _lastAutoScrolledIndex) {
      _lastAutoScrolledIndex = target;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToRow(target);
      });
    } else if (target == null) {
      _lastAutoScrolledIndex = null;
    }
  }

  void _scrollToRow(int index) {
    if (!_syncScrollController.hasClients) return;
    final keyContext = _rowKeys[index]?.currentContext;
    if (keyContext != null) {
      Scrollable.ensureVisible(
        keyContext,
        alignment: 0.35,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
      return;
    }

    const estimatedExtent = 62.0;
    final maxScroll = _syncScrollController.position.maxScrollExtent;
    final targetOffset = (index * estimatedExtent - 100).clamp(0.0, maxScroll);
    _syncScrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  GlobalKey _keyForRow(int index) {
    return _rowKeys.putIfAbsent(index, () => GlobalKey());
  }

  void _triggerMark() {
    _controller.mark(_audioService.livePositionMs);
  }

  void _triggerRemark() {
    _controller.remarkSelected(_audioService.livePositionMs);
  }

  Future<void> _jumpToRowTime(int timeMs) async {
    final target = timeMs - 2000;
    await _audioService.seekTo(target < 0 ? 0 : target);
    await _audioService.play();
  }

  Future<void> _pickAudio() async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Select Audio File',
        type: FileType.custom,
        allowedExtensions: const ['mp3', 'm4a', 'wav', 'ogg', 'flac'],
      );
      if (picked == null) return;
      final path = picked.path;
      if (path == null || path.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Selected file has no readable local path.'),
            ),
          );
        }
        return;
      }
      final size = picked.lengthSync() ?? await picked.length();
      final loaded = await _audioService.loadFile(
        path,
        fileName: picked.name,
        fileSize: size,
      );
      if (!loaded || !mounted) return;

      final saved = await _autosaveService.loadSessionForAudio(picked.name, size);
      if (saved != null && saved.rows.isNotEmpty && mounted) {
        await _promptRestoreSession(saved, loadAudioFromSession: false);
      } else {
        _scheduleAutosave();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to pick audio file: $e')),
        );
      }
    }
  }

  Future<void> _promptRestoreSession(
    AutosaveSession session, {
    required bool loadAudioFromSession,
  }) async {
    final syncedCount = session.rows.where((r) => r.timeMs != null).length;
    final audioLabel = session.audioName ?? 'previous session';
    final shouldRestore = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore previous work?'),
        content: Text(
          'Found saved work for "$audioLabel" '
          '($syncedCount / ${session.rows.length} synced). '
          'Do you want to restore it?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Start fresh'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );

    if (shouldRestore != true || !mounted) return;

    _suppressAutosave = true;
    try {
      _rowKeys.clear();
      _controller.restoreSession(
        lines: session.rows,
        metadata: session.metadata,
        nextToSyncIndex: session.nextToSyncIndex,
      );
      if (loadAudioFromSession &&
          session.audioPath != null &&
          await File(session.audioPath!).exists()) {
        await _audioService.loadFile(
          session.audioPath!,
          fileName: session.audioName,
          fileSize: session.audioSize,
        );
      }
    } finally {
      _suppressAutosave = false;
    }
  }

  Future<bool> _confirmReplaceExistingRows() async {
    if (!_controller.hasLines) return true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace existing lyrics?'),
        content: Text(
          'You already have ${_controller.totalCount} lyric row(s). '
          'Loading new lyrics will replace them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _openPasteLyricsDialog() async {
    if (!await _confirmReplaceExistingRows() || !mounted) return;

    final pasted = await showDialog<String>(
      context: context,
      builder: (context) => const _TextInputDialog(
        title: 'Paste Lyrics',
        hintText: 'Paste plain lyrics here (one line per row)...',
        confirmLabel: 'Confirm',
        maxLines: 12,
        minLines: 6,
      ),
    );

    if (pasted != null) {
      _rowKeys.clear();
      _controller.loadPlainLyrics(pasted);
    }
  }

  Future<void> _loadLrcFile() async {
    if (!await _confirmReplaceExistingRows() || !mounted) return;

    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Load .lrc File',
        type: FileType.custom,
        allowedExtensions: const ['lrc', 'txt'],
      );
      if (picked == null) return;

      final Uint8List bytes;
      if (picked.path != null && picked.path!.isNotEmpty) {
        bytes = await File(picked.path!).readAsBytes();
      } else {
        bytes = await picked.readAsBytes();
      }

      final rawContent = utf8.decode(bytes, allowMalformed: true);
      final parsed = parseLrc(rawContent);
      _rowKeys.clear();
      _controller.loadLrcResult(parsed);

      if (parsed.warnings.isNotEmpty && mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('LRC Import Warnings'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: parsed.warnings
                      .map((w) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text('• $w'),
                          ))
                      .toList(),
                ),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load .lrc file: $e')),
        );
      }
    }
  }

  String _defaultExportFileName() {
    final audioName = _audioService.fileName;
    if (audioName == null || audioName.trim().isEmpty) {
      return 'lyrics.lrc';
    }
    final dot = audioName.lastIndexOf('.');
    if (dot > 0) {
      return '${audioName.substring(0, dot)}.lrc';
    }
    return '$audioName.lrc';
  }

  Future<void> _openExportDialog() async {
    if (!_controller.hasLines) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No lyric rows to export.')),
      );
      return;
    }

    final result = exportLrc(
      _controller.lines,
      metadata: _controller.metadata,
    );

    final fileName = await showDialog<_ExportDialogAction>(
      context: context,
      builder: (context) => _ExportDialog(
        result: result,
        defaultFileName: _defaultExportFileName(),
      ),
    );

    if (fileName == null || !mounted) return;

    if (fileName.copyToClipboard) {
      await Clipboard.setData(ClipboardData(text: result.content));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('LRC copied to clipboard.')),
        );
      }
      return;
    }

    try {
      final bytes = Uint8List.fromList(utf8.encode(result.content));
      final targetName = fileName.fileName.endsWith('.lrc')
          ? fileName.fileName
          : '${fileName.fileName}.lrc';
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Save .lrc File',
        fileName: targetName,
        bytes: bytes,
        mimeType: 'text/plain',
        windowsOptions: const WindowsOptions(
          saveExtensions: ['lrc'],
          enforceSaveExtension: true,
        ),
      );

      if (savedUri == null || !mounted) return;
      final savedLabel =
          savedUri.scheme == 'file' ? savedUri.toFilePath() : savedUri.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Exported to $savedLabel')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _openSettingsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _SettingsDialog(settingsService: _settingsService),
    );
  }

  Future<void> _editRowText(int index) async {
    if (index < 0 || index >= _controller.totalCount) return;
    _controller.selectRow(index);
    final currentText = _controller.lines[index].text;

    final updated = await showDialog<String>(
      context: context,
      builder: (context) => _TextInputDialog(
        title: 'Edit Line #${index + 1}',
        hintText: 'Enter lyric text (leave empty for gap row)',
        confirmLabel: 'Save',
        initialText: currentText,
      ),
    );

    if (updated != null) {
      _controller.editRowText(index, updated);
    }
  }

  void _handleRowAction(int index, RowAction action) {
    _controller.selectRow(index);
    switch (action) {
      case RowAction.edit:
        _editRowText(index);
      case RowAction.insertBelow:
        _rowKeys.clear();
        _controller.insertRowBelow(index, text: '');
      case RowAction.insertGap:
        _rowKeys.clear();
        _controller.insertGapRowBelow(index);
      case RowAction.delete:
        _rowKeys.clear();
        _controller.deleteRow(index);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_saveSessionImmediately());
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _audioService.removeListener(_onAudioChanged);
    _controller.removeListener(_onControllerChanged);
    _settingsService.removeListener(_onSettingsChanged);
    _syncScrollController.dispose();
    if (_ownsAutosaveService) {
      _autosaveService.dispose();
    }
    if (_ownsSettingsService) {
      _settingsService.dispose();
    }
    if (_ownsAudioService) {
      _audioService.dispose();
    }
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Maraky Sync Editor',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Undo (Ctrl+Z)',
                  onPressed: _controller.canUndo ? _controller.undo : null,
                  icon: const Icon(Icons.undo),
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                ),
                IconButton(
                  tooltip: 'Redo (Ctrl+Shift+Z)',
                  onPressed: _controller.canRedo ? _controller.redo : null,
                  icon: const Icon(Icons.redo),
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: TextButton.icon(
              onPressed: () {
                setState(() {
                  _isPreviewMode = !_isPreviewMode;
                });
              },
              icon: Icon(_isPreviewMode ? Icons.edit_note : Icons.visibility),
              label: Text(_isPreviewMode ? 'Sync' : 'Preview'),
            ),
          ),
          PopupMenuButton<_TopMenuAction>(
            tooltip: 'Menu',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onSelected: (action) {
              switch (action) {
                case _TopMenuAction.pasteLyrics:
                  _openPasteLyricsDialog();
                case _TopMenuAction.loadLrc:
                  _loadLrcFile();
                case _TopMenuAction.exportLrc:
                  _openExportDialog();
                case _TopMenuAction.settings:
                  _openSettingsDialog();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _TopMenuAction.pasteLyrics,
                child: ListTile(
                  leading: Icon(Icons.paste),
                  title: Text('Paste lyrics'),
                  dense: true,
                ),
              ),
              PopupMenuItem(
                value: _TopMenuAction.loadLrc,
                child: ListTile(
                  leading: Icon(Icons.file_open),
                  title: Text('Load .lrc'),
                  dense: true,
                ),
              ),
              PopupMenuItem(
                value: _TopMenuAction.exportLrc,
                child: ListTile(
                  leading: Icon(Icons.ios_share),
                  title: Text('Export'),
                  dense: true,
                ),
              ),
              PopupMenuItem(
                value: _TopMenuAction.settings,
                child: ListTile(
                  leading: Icon(Icons.settings),
                  title: Text('Settings'),
                  dense: true,
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: _isPreviewMode
              ? Column(
                  children: [
                    Expanded(
                      child: PreviewView(
                        controller: _controller,
                        audioService: _audioService,
                        onBackToEditing: () {
                          setState(() {
                            _isPreviewMode = false;
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    TransportBar(
                      audioService: _audioService,
                      onPickAudio: _pickAudio,
                    ),
                  ],
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 800;
                    if (isWide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 3,
                            child: _buildLyricsPane(),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  _buildFixTools(compact: false),
                                  const SizedBox(height: 12),
                                  TransportBar(
                                    audioService: _audioService,
                                    onPickAudio: _pickAudio,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildMarkSection(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    return Column(
                      children: [
                        Expanded(child: _buildLyricsPane()),
                        const SizedBox(height: 6),
                        _buildFixTools(compact: true),
                        const SizedBox(height: 6),
                        TransportBar(
                          audioService: _audioService,
                          onPickAudio: _pickAudio,
                        ),
                        const SizedBox(height: 8),
                        _buildMarkSection(),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildFixTools({required bool compact}) {
    return ListenableBuilder(
      listenable: _audioService,
      builder: (context, _) {
        return FixToolsBar(
          controller: _controller,
          audioLoaded: _audioService.isLoaded,
          compact: compact,
          onJump: _jumpToRowTime,
          onRemark: _triggerRemark,
          onEditSelectedText: () {
            final idx = _controller.selectedIndex;
            if (idx != null) _editRowText(idx);
          },
        );
      },
    );
  }

  Widget _buildLyricsPane() {
    return ListenableBuilder(
      listenable: Listenable.merge([_audioService, _controller]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;

        if (!_controller.hasLines) {
          return Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _audioService.isLoaded
                        ? Icons.lyrics_outlined
                        : Icons.music_note,
                    size: 48,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  if (!_audioService.isLoaded) ...[
                    Text(
                      'Pick a song to begin',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    'Paste lyrics or load an .lrc',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (!_audioService.isLoaded)
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: FilledButton.icon(
                            onPressed:
                                _audioService.isLoading ? null : _pickAudio,
                            icon: const Icon(Icons.folder_open),
                            label: const Text('Pick Audio'),
                          ),
                        ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: FilledButton.tonalIcon(
                          onPressed: _openPasteLyricsDialog,
                          icon: const Icon(Icons.paste),
                          label: const Text('Paste lyrics'),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: OutlinedButton.icon(
                          onPressed: _loadLrcFile,
                          icon: const Icon(Icons.file_open),
                          label: const Text('Load .lrc'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }

        final lines = _controller.lines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Text(
                    '${_controller.syncedCount} / ${_controller.totalCount} synced',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  if (_controller.nextToSyncIndex != null)
                    Text(
                      'Next: #${_controller.nextToSyncIndex! + 1}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: _syncScrollController,
                itemCount: lines.length,
                itemBuilder: (context, index) {
                  return KeyedSubtree(
                    key: _keyForRow(index),
                    child: LyricRowTile(
                      index: index,
                      line: lines[index],
                      isSelected: _controller.selectedIndex == index,
                      isNextToSync: _controller.nextToSyncIndex == index,
                      isOutOfOrder: _controller.isRowOutOfOrder(index),
                      onTap: () => _controller.selectRow(index),
                      onEditText: () => _editRowText(index),
                      onRowAction: (action) => _handleRowAction(index, action),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMarkSection() {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MarkButton(
          enabled: _controller.canMark,
          allSynced: _controller.allSynced,
          onMark: _triggerMark,
        );
      },
    );
  }
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.hintText,
    required this.confirmLabel,
    this.initialText = '',
    this.maxLines = 1,
    this.minLines = 1,
  });

  final String title;
  final String hintText;
  final String confirmLabel;
  final String initialText;
  final int maxLines;
  final int minLines;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: _textController,
          autofocus: true,
          maxLines: widget.maxLines,
          minLines: widget.minLines,
          decoration: InputDecoration(
            hintText: widget.hintText,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_textController.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _ExportDialogAction {
  const _ExportDialogAction({
    required this.fileName,
    required this.copyToClipboard,
  });

  final String fileName;
  final bool copyToClipboard;
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({
    required this.result,
    required this.defaultFileName,
  });

  final LrcExportResult result;
  final String defaultFileName;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  late final TextEditingController _fileNameController;

  @override
  void initState() {
    super.initState();
    _fileNameController = TextEditingController(text: widget.defaultFileName);
  }

  @override
  void dispose() {
    _fileNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return AlertDialog(
      title: const Text('Export .lrc'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Rows to export: ${result.exportedCount}'),
            Text('Unsynced rows skipped: ${result.skippedUnsyncedCount}'),
            if (result.wasOutOfOrder) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: colors.error, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Rows were out of time order and will be sorted on export.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (result.exportedCount == 0) ...[
              const SizedBox(height: 8),
              Text(
                'No synced rows to export.',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _fileNameController,
              decoration: const InputDecoration(
                labelText: 'File name',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton.icon(
          onPressed: result.content.isEmpty
              ? null
              : () => Navigator.of(context).pop(
                    _ExportDialogAction(
                      fileName: _fileNameController.text.trim(),
                      copyToClipboard: true,
                    ),
                  ),
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('Copy to clipboard'),
        ),
        FilledButton.icon(
          onPressed: result.content.isEmpty
              ? null
              : () {
                  final name = _fileNameController.text.trim();
                  Navigator.of(context).pop(
                    _ExportDialogAction(
                      fileName: name.isEmpty ? widget.defaultFileName : name,
                      copyToClipboard: false,
                    ),
                  );
                },
          icon: const Icon(Icons.save, size: 18),
          label: const Text('Save .lrc'),
        ),
      ],
    );
  }
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({required this.settingsService});

  final SettingsService settingsService;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late int _latencyMs;

  @override
  void initState() {
    super.initState();
    _latencyMs = widget.settingsService.latencyCompensationMs;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Settings'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tap latency compensation: $_latencyMs ms'),
            const SizedBox(height: 8),
            Slider(
              value: _latencyMs.toDouble(),
              min: SettingsService.minLatencyCompensationMs.toDouble(),
              max: SettingsService.maxLatencyCompensationMs.toDouble(),
              divisions: 50,
              label: '$_latencyMs ms',
              onChanged: (value) {
                final rounded = value.round();
                setState(() {
                  _latencyMs = rounded;
                });
                widget.settingsService.setLatencyCompensationMs(rounded);
              },
            ),
            Text(
              'Subtracted from playback position when you tap MARK (0–500 ms, default 120 ms).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

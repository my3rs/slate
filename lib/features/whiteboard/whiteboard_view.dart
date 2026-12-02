import 'package:flutter/services.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../core/models/tab_document.dart';
import '../../core/theme/slate_motion.dart';
import '../../core/theme/slate_tokens.dart';
import '../../core/widgets/canvas_floating_bar.dart';
import '../workspace/workspace_controller.dart';
import 'widgets/whiteboard_floating_toolbar.dart';
import 'widgets/whiteboard_property_panel.dart';

/// Whiteboard editor pane powered by `markdraw` with `.excalidraw` serialization,
/// PNG / SVG export, `.excalidrawlib` library management, Spacebar hold-to-pan,
/// live controller-synced tool highlight, and a unified M3E bottom floating toolbar.
class WhiteboardView extends StatefulWidget {
  const WhiteboardView({
    super.key,
    required this.document,
    required this.workspace,
    required this.onSave,
    required this.onSaveAs,
    required this.onOpen,
    required this.onExportPng,
    required this.onExportSvg,
    required this.onImportLibrary,
    required this.onExportLibrary,
  });

  final TabDocument document;
  final WorkspaceController workspace;
  final VoidCallback onSave;
  final VoidCallback onSaveAs;
  final VoidCallback onOpen;
  final VoidCallback onExportPng;
  final VoidCallback onExportSvg;
  final VoidCallback onImportLibrary;
  final VoidCallback onExportLibrary;

  @override
  State<WhiteboardView> createState() => _WhiteboardViewState();
}

class _WhiteboardViewState extends State<WhiteboardView> {
  late final MarkdrawController _controller;
  final ValueNotifier<bool> _isSpacePanning = ValueNotifier<bool>(false);
  final FocusNode _spacePanFocusNode = FocusNode(debugLabel: 'WhiteboardSpacePan');
  Size _canvasSize = Size.zero;
  ToolType? _toolBeforeSpace;
  Brightness? _syncedBrightness;

  @override
  void initState() {
    super.initState();
    _controller = MarkdrawController();

    final initial = widget.document.initialContent;
    if (initial != null && initial.trim().isNotEmpty) {
      _controller.loadFromContent(initial, widget.document.suggestedFileName);
    }

    HardwareKeyboard.instance.addHandler(_handleHardwareKey);

    widget.workspace.registerSerializer(
      widget.document.id,
      () => _controller.serializeScene(format: DocumentFormat.excalidraw),
    );
    widget.workspace.registerExportHandlers(
      widget.document.id,
      TabExportHandlers(
        exportPng: ({double pixelRatio = 2.0}) async =>
            await _controller.exportPng(),
        exportSvg: () => _controller.exportSvg(),
      ),
    );
    widget.workspace.registerViewActions(
      widget.document.id,
      TabViewActions(
        resetZoom: _controller.resetZoom,
        zoomToFit: _zoomToFit,
        importLibrary: (content, fileName) =>
            _controller.importLibraryFromContent(content, fileName),
        exportLibrary: () => _controller.exportLibraryContent(
          format: DocumentFormat.excalidrawLibrary,
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (_syncedBrightness == brightness) return;
    final isInitialSync = _syncedBrightness == null;
    _syncedBrightness = brightness;
    final isDark = brightness == Brightness.dark;

    if (isInitialSync &&
        (widget.document.initialContent?.trim().isNotEmpty ?? false)) {
      return;
    }

    final currentBg = _controller.canvasBackgroundColor.trim().toLowerCase();
    final isDefaultBg = currentBg == '#ffffff' ||
        currentBg == SlateDesignTokens.light.canvasBackgroundHex ||
        currentBg == SlateDesignTokens.dark.canvasBackgroundHex;
    if (isDefaultBg) {
      _controller.canvasBackgroundColor = isDark
          ? SlateDesignTokens.dark.canvasBackgroundHex
          : SlateDesignTokens.light.canvasBackgroundHex;
    }

    final currentStroke =
        _controller.defaultStyle.strokeColor?.trim().toLowerCase();
    if (isDark && (currentStroke == null || currentStroke == '#1e1e1e')) {
      _controller.applyStyleChange(const ElementStyle(strokeColor: '#f1f5f9'));
    } else if (!isDark && currentStroke == '#f1f5f9') {
      _controller.applyStyleChange(const ElementStyle(strokeColor: '#1e1e1e'));
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _isSpacePanning.dispose();
    _spacePanFocusNode.dispose();
    widget.workspace.unregisterSerializer(widget.document.id);
    widget.workspace.unregisterExportHandlers(widget.document.id);
    widget.workspace.unregisterViewActions(widget.document.id);
    _controller.dispose();
    super.dispose();
  }

  bool _isActiveWhiteboard() {
    if (!mounted) return false;
    if (widget.workspace.activeTab?.id != widget.document.id) return false;
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  bool _isEditingText() {
    if (_controller.editingTextElementId != null) return true;
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorStateOfType<EditableTextState>() != null;
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.space) {
      return false;
    }

    if (!_isActiveWhiteboard()) {
      if (_isSpacePanning.value) {
        _restoreToolAfterSpace();
      }
      return false;
    }

    if (event is KeyUpEvent) {
      if (_isSpacePanning.value) {
        _restoreToolAfterSpace();
        return true;
      }
      return false;
    }

    if (_isEditingText()) return false;

    if (event is KeyDownEvent) {
      if (!_isSpacePanning.value) {
        final currentTool = _controller.editorState.activeToolType;
        _toolBeforeSpace = currentTool;
        _isSpacePanning.value = true;
        _spacePanFocusNode.requestFocus();
        if (currentTool != ToolType.hand) {
          _controller.switchTool(ToolType.hand);
        }
      }
      return true;
    }

    if (event is KeyRepeatEvent && _isSpacePanning.value) {
      // Never call switchTool again on key repeat (it would reset HandTool._isPanning).
      return true;
    }

    return false;
  }

  void _restoreToolAfterSpace() {
    final previous = _toolBeforeSpace ?? ToolType.select;
    _isSpacePanning.value = false;
    _toolBeforeSpace = null;
    if (_controller.editorState.activeToolType != previous) {
      _controller.switchTool(previous);
    }
  }

  void _zoomToFit() {
    if (_canvasSize.width > 0 && _canvasSize.height > 0) {
      _controller.zoomToFit(_canvasSize);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.slateTokens;
    final colorScheme = Theme.of(context).colorScheme;
    final isPresentation = widget.workspace.isPresentationMode;

    return Focus(
      focusNode: _spacePanFocusNode,
      onKeyEvent: (_, event) {
        if (_isSpacePanning.value &&
            event.logicalKey == LogicalKeyboardKey.space) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              if (_isSpacePanning.value) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _isSpacePanning.value) {
                    _spacePanFocusNode.requestFocus();
                  }
                });
              }
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                _canvasSize = constraints.biggest;
                return MarkdrawEditor(
                  controller: _controller,
                  config: MarkdrawEditorConfig(
                    initialBackground: tokens.canvasBackgroundHex,
                    showToolbar: false,
                    showPropertyPanel: false,
                    showZoomControls: false,
                    showHelpButton: false,
                    showLibraryPanel: !isPresentation,
                    showMarkdownButton: false,
                    showMenu: false,
                  ),
                  onSave: widget.onSave,
                  onSaveAs: widget.onSaveAs,
                  onOpen: widget.onOpen,
                  onExportPng: widget.onExportPng,
                  onExportSvg: widget.onExportSvg,
                  onImportLibrary: widget.onImportLibrary,
                  onExportLibrary: widget.onExportLibrary,
                  onSceneChanged: (_) =>
                      widget.workspace.markDirty(widget.document.id),
                );
              },
            ),
          ),
        ),

        // Subtle Spacebar hold-to-pan indicator (isolated via ValueListenableBuilder
        // so MarkdrawEditor never rebuilds mid-pan)
        Positioned(
          top: 14,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: ValueListenableBuilder<bool>(
              valueListenable: _isSpacePanning,
              builder: (context, panning, _) {
                return AnimatedOpacity(
                  opacity: panning ? 1.0 : 0.0,
                  duration: SlateMotion.resolveDuration(
                    context,
                    duration: SlateMotion.fastDuration,
                  ),
                  curve: SlateMotion.effectsCurve,
                  child: Center(
                    child: Material(
                      color: colorScheme.primaryContainer,
                      elevation: 1,
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.pan_tool_outlined,
                              size: 15,
                              color: colorScheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '拖动画布平移（松开空格恢复）',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    color: colorScheme.onPrimaryContainer,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),

        // Native Chinese M3E floating property panel (top-right) with spring entrance
        Positioned(
          top: 14,
          right: 14,
          bottom: 88,
          child: Align(
            alignment: Alignment.topRight,
            child: Focus(
              canRequestFocus: false,
              descendantsAreFocusable: false,
              child: ListenableBuilder(
                listenable: _controller,
                builder: (context, _) {
                  final showPanel = !isPresentation &&
                      (_controller.selectedElements.isNotEmpty ||
                          _controller.isCreationTool);
                  return AnimatedSwitcher(
                    duration: SlateMotion.resolveDuration(
                      context,
                      duration: SlateMotion.standardDuration,
                    ),
                    reverseDuration: SlateMotion.resolveDuration(
                      context,
                      duration: SlateMotion.fastDuration,
                    ),
                    transitionBuilder: (child, anim) {
                      return FadeTransition(
                        opacity: CurvedAnimation(
                          parent: anim,
                          curve: SlateMotion.effectsCurve,
                        ),
                        child: ScaleTransition(
                          alignment: Alignment.topRight,
                          scale: Tween<double>(begin: 0.94, end: 1.0).animate(
                            CurvedAnimation(
                              parent: anim,
                              curve: SlateMotion.spatialCurve,
                            ),
                          ),
                          child: child,
                        ),
                      );
                    },
                    child: showPanel
                        ? WhiteboardPropertyPanel(
                            key: const ValueKey<String>('wb_property_panel'),
                            controller: _controller,
                          )
                        : const SizedBox.shrink(),
                  );
                },
              ),
            ),
          ),
        ),

        // Three-zone M3E bottom dock:
        // left = history, center = drawing tools, right = view controls
        Positioned(
          left: 16,
          right: 16,
          bottom: 20,
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              return CanvasBottomBarDock(
                leading: CanvasHistoryBar(
                  onUndo: _controller.historyManager.canUndo
                      ? _controller.undo
                      : null,
                  onRedo: _controller.historyManager.canRedo
                      ? _controller.redo
                      : null,
                ),
                center: WhiteboardFloatingToolbar(
                  activeTool: _controller.editorState.activeToolType,
                  onSelectTool: _controller.switchTool,
                ),
                trailing: WhiteboardViewToolbar(
                  onResetZoom: _controller.resetZoom,
                  onZoomToFit: _zoomToFit,
                ),
              );
            },
          ),
        ),
      ],
      ),
    );
  }
}

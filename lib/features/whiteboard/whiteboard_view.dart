import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;

import '../../core/models/tab_document.dart';
import '../../core/theme/slate_motion.dart';
import '../../core/theme/slate_tokens.dart';
import '../../core/utils/clipboard_image_service.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/canvas_floating_bar.dart';
import '../../core/widgets/canvas_laser_overlay.dart';
import '../../core/widgets/canvas_minimap.dart';
import '../../core/widgets/slate_menu.dart';
import '../../core/widgets/slate_text_prompt_dialog.dart';
import '../../core/widgets/slate_toast.dart';
import '../../core/widgets/window_chrome.dart';
import '../workspace/workspace_controller.dart';
import 'slate_markdraw_controller.dart';
import 'widgets/whiteboard_floating_toolbar.dart';
import 'widgets/whiteboard_group_icons.dart';
import 'widgets/whiteboard_library_panel.dart';
import 'widgets/whiteboard_minimap.dart';
import 'widgets/whiteboard_property_panel.dart';

enum _WhiteboardContextAction {
  insertImage,
  paste,
  duplicate,
  addToLibrary,
  group,
  ungroup,
  bringToFront,
  bringForward,
  sendBackward,
  sendToBack,
  toggleLock,
  editLink,
  delete,
}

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
    this.onExportLibraryItems,
    this.onPickImages,
    this.onReadClipboardImages,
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
  final Future<void> Function(Set<String> itemIds, {String? suggestedName})?
      onExportLibraryItems;
  final Future<List<SlateImagePayload>> Function()? onPickImages;
  final Future<List<SlateImagePayload>> Function()? onReadClipboardImages;

  @override
  State<WhiteboardView> createState() => _WhiteboardViewState();
}

class _WhiteboardViewState extends State<WhiteboardView> {
  late final SlateMarkdrawController _controller;
  late final String Function() _serializer;
  final ValueNotifier<bool> _isSpacePanning = ValueNotifier<bool>(false);
  final ValueNotifier<Size> _canvasSizeNotifier =
      ValueNotifier<Size>(Size.zero);
  final FocusNode _spacePanFocusNode = FocusNode(debugLabel: 'WhiteboardSpacePan');
  Size _canvasSize = Size.zero;
  bool _didInitialCenter = false;
  bool _isCanvasRevealed = false;
  ToolType? _toolBeforeSpace;
  Brightness? _syncedBrightness;
  bool _isMinimapVisible = false;
  bool _isPickingImages = false;
  bool _isPasting = false;
  Offset? _lastSecondaryLocalPosition;

  @override
  void initState() {
    super.initState();
    _controller = SlateMarkdrawController();
    _serializer = () =>
        _controller.serializeScene(format: DocumentFormat.excalidraw);

    _registerWorkspaceHooks(widget.workspace, widget.document.id);

    final initial = widget.document.initialContent;
    if (initial != null && initial.trim().isNotEmpty) {
      try {
        _controller.loadFromContent(initial, widget.document.suggestedFileName);
      } catch (e) {
        debugPrint('WhiteboardView: failed to load initial content: $e');
      }
    }

    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  void _registerWorkspaceHooks(WorkspaceController workspace, String tabId) {
    workspace.registerSerializer(tabId, _serializer);
    workspace.registerExportHandlers(
      tabId,
      TabExportHandlers(
        exportPng: ({double pixelRatio = 2.0}) async =>
            await _controller.exportPng(scale: pixelRatio.round().clamp(1, 4)),
        exportSvg: () => _controller.exportSvg(),
      ),
    );
    workspace.registerViewActions(
      tabId,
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
  void didUpdateWidget(covariant WhiteboardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document.id != widget.document.id ||
        oldWidget.workspace != widget.workspace) {
      oldWidget.workspace.unregisterSerializer(
        oldWidget.document.id,
        expected: _serializer,
      );
      oldWidget.workspace.unregisterExportHandlers(oldWidget.document.id);
      oldWidget.workspace.unregisterViewActions(oldWidget.document.id);
      _registerWorkspaceHooks(widget.workspace, widget.document.id);
    }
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
    _canvasSizeNotifier.dispose();
    _spacePanFocusNode.dispose();
    widget.workspace.unregisterSerializer(
      widget.document.id,
      expected: _serializer,
    );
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
    if (event.logicalKey == LogicalKeyboardKey.keyV) {
      if (event is! KeyDownEvent) return false;
      if (!_isActiveWhiteboard() ||
          widget.workspace.isPresentationMode ||
          _isEditingText()) {
        return false;
      }
      final hw = HardwareKeyboard.instance;
      final hasPrimaryModifier = PlatformUtils.isMacOS
          ? (hw.isMetaPressed && !hw.isControlPressed)
          : (hw.isControlPressed && !hw.isMetaPressed);
      if (hasPrimaryModifier && !hw.isShiftPressed && !hw.isAltPressed) {
        unawaited(_pasteFromClipboard());
        return true;
      }
      return false;
    }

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

  void _zoomIn() {
    if (_canvasSize.width > 0 && _canvasSize.height > 0) {
      _controller.zoomIn(_canvasSize);
    }
  }

  void _zoomOut() {
    if (_canvasSize.width > 0 && _canvasSize.height > 0) {
      _controller.zoomOut(_canvasSize);
    }
  }

  void _zoomToFit() {
    if (_canvasSize.width > 0 && _canvasSize.height > 0) {
      _controller.zoomToFit(_canvasSize);
    }
  }

  void _scheduleInitialCenterAndReveal(Size canvasSize) {
    if (_didInitialCenter) return;
    _didInitialCenter = true;
    // Center loaded scene elements while the canvas is still hidden
    // (opacity = 0, scale = 0.96), then reveal smoothly in place to match
    // MindMapView's opening transition.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final didCenter = _controller.centerContent(_canvasSize);
      if (!didCenter) {
        if (!_isCanvasRevealed) {
          setState(() => _isCanvasRevealed = true);
        }
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isCanvasRevealed) return;
        setState(() => _isCanvasRevealed = true);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  void _toggleMinimap() {
    setState(() => _isMinimapVisible = !_isMinimapVisible);
  }

  Future<List<SlateImagePayload>> _pickImagesFromDisk() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: '插入图片',
      type: FileType.image,
      allowMultiple: true,
      withData: false,
    );
    if (result == null || result.files.isEmpty) {
      return const <SlateImagePayload>[];
    }

    final payloads = <SlateImagePayload>[];
    for (final picked in result.files) {
      Uint8List? bytes = picked.bytes;
      if (bytes == null) {
        final path = picked.path;
        if (path != null && path.isNotEmpty) {
          bytes = await File(path).readAsBytes();
        }
      }
      if (bytes != null && bytes.isNotEmpty) {
        payloads.add(SlateImagePayload(bytes: bytes, filename: picked.name));
      }
    }
    return payloads;
  }

  Future<void> _insertImage({Offset? sceneCenter}) async {
    if (!mounted ||
        _isPickingImages ||
        widget.workspace.isPresentationMode) {
      return;
    }
    _isPickingImages = true;
    try {
      final payloads = widget.onPickImages != null
          ? await widget.onPickImages!()
          : await _pickImagesFromDisk();
      if (!mounted || payloads.isEmpty) return;

      final inserted = await _controller.insertImages(
        payloads,
        _canvasSize,
        sceneCenter: sceneCenter,
      );
      if (!mounted || inserted.isEmpty) return;
      widget.workspace.markDirty(widget.document.id);
      if (inserted.length > 1) {
        SlateToast.show(context, '已插入 ${inserted.length} 张图片');
      }
    } catch (e) {
      if (mounted) {
        SlateToast.show(context, '插入图片失败：$e', isError: true);
      }
    } finally {
      _isPickingImages = false;
    }
  }

  Future<List<SlateImagePayload>> _readImagesFromClipboard() async {
    if (widget.onReadClipboardImages != null) {
      return widget.onReadClipboardImages!();
    }
    final images = await ClipboardImageService.readImages();
    return images
        .map(
          (img) => SlateImagePayload(bytes: img.bytes, filename: img.filename),
        )
        .toList(growable: false);
  }

  Future<void> _pasteFromClipboard({Offset? sceneCenter}) async {
    if (!mounted || _isPasting || widget.workspace.isPresentationMode) {
      return;
    }
    _isPasting = true;
    try {
      final payloads = await _readImagesFromClipboard();
      if (!mounted) return;
      if (payloads.isNotEmpty) {
        final inserted = await _controller.insertImages(
          payloads,
          _canvasSize,
          sceneCenter: sceneCenter,
        );
        if (!mounted || inserted.isEmpty) return;
        widget.workspace.markDirty(widget.document.id);
        if (inserted.length > 1) {
          SlateToast.show(context, '已粘贴 ${inserted.length} 张图片');
        }
        return;
      }

      // No image in system clipboard — fall back to pasting copied whiteboard elements.
      if (_controller.pasteElements()) {
        widget.workspace.markDirty(widget.document.id);
      }
    } catch (e) {
      if (mounted) {
        SlateToast.show(context, '粘贴图片失败：$e', isError: true);
      }
    } finally {
      _isPasting = false;
    }
  }

  void _placeLibraryItem(LibraryItem item) {
    final effectiveSize = (_canvasSize.width > 0 && _canvasSize.height > 0)
        ? _canvasSize
        : const Size(800, 600);
    _controller.placeLibraryItem(item, effectiveSize);
    widget.workspace.markDirty(widget.document.id);
  }

  Future<void> _addSelectionToLibrary() async {
    final selected = _controller.selectedElements;
    if (selected.isEmpty) return;

    final store = widget.workspace.whiteboardLibrary;
    final defaultName = '素材 ${store.length + 1}';
    final chosenName = await SlateTextPromptDialog.show(
      context,
      title: '保存到素材库',
      subtitle: '将选中的 ${selected.length} 个元素保存为可复用素材',
      confirmLabel: '保存',
      labelText: '素材名称',
      initialValue: defaultName,
      selectAllOnOpen: true,
    );
    if (!mounted || chosenName == null) return;

    final item = await store.addFromElements(
      elements: selected,
      name: chosenName,
      allSceneElements: _controller.editorState.scene.activeElements,
      sceneFiles: _controller.editorState.scene.files,
    );
    if (!mounted || item == null) return;
    widget.workspace.setWhiteboardLibraryOpen(true);
    SlateToast.show(context, '已保存「${item.name}」到素材库');
  }

  Future<void> _exportLibraryItems(
    Set<String> itemIds, {
    String? suggestedName,
  }) async {
    if (widget.onExportLibraryItems != null) {
      await widget.onExportLibraryItems!(
        itemIds,
        suggestedName: suggestedName,
      );
      return;
    }
    try {
      final msg = await widget.workspace.exportWhiteboardLibrary(
        itemIds: itemIds,
        suggestedName: suggestedName,
      );
      if (msg != null && mounted) {
        SlateToast.show(context, msg);
      }
    } catch (e) {
      if (mounted) {
        SlateToast.show(context, '导出素材失败：$e', isError: true);
      }
    }
  }

  Future<void> _showCanvasContextMenu(Offset globalPosition) async {
    if (!mounted ||
        widget.workspace.isPresentationMode ||
        _controller.editingTextElementId != null) {
      return;
    }

    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final colorScheme = Theme.of(context).colorScheme;
    final mod = PlatformUtils.primaryModifierLabel;
    final hasSelection = _controller.hasSelection;
    final isSingle = _controller.isSingleSelected;
    final canGroup = _controller.canGroupSelected;
    final canUngroup = _controller.canUngroupSelected;
    final isLocked = _controller.isSelectionLocked;

    final action = await showMenu<_WhiteboardContextAction>(
      context: context,
      constraints: const BoxConstraints(minWidth: 184, maxWidth: 248),
      menuPadding: kSlateMenuPadding,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<_WhiteboardContextAction>>[
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.insertImage,
          icon: Icons.add_photo_alternate_outlined,
          label: '插入图片',
          shortcut: '9',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.paste,
          icon: Icons.content_paste_rounded,
          label: '粘贴',
          shortcut: '$mod+V',
        ),
        kSlateMenuDivider,
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.duplicate,
          enabled: hasSelection,
          icon: Icons.copy_rounded,
          label: '复制副本',
          shortcut: '$mod+D',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.addToLibrary,
          enabled: hasSelection,
          icon: Icons.library_add_outlined,
          label: '添加到素材库',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.group,
          enabled: canGroup,
          iconWidget: const WhiteboardGroupIcon(),
          label: '编组',
          shortcut: '$mod+G',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.ungroup,
          enabled: canUngroup,
          iconWidget: const WhiteboardUngroupIcon(),
          label: '取消编组',
          shortcut: '$mod+⇧+G',
        ),
        kSlateMenuDivider,
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.bringToFront,
          enabled: hasSelection,
          icon: Icons.vertical_align_top_rounded,
          label: '置于顶层',
          shortcut: '$mod+⇧+]',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.bringForward,
          enabled: hasSelection,
          icon: Icons.arrow_upward_rounded,
          label: '上移一层',
          shortcut: '$mod+]',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.sendBackward,
          enabled: hasSelection,
          icon: Icons.arrow_downward_rounded,
          label: '下移一层',
          shortcut: '$mod+[',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.sendToBack,
          enabled: hasSelection,
          icon: Icons.vertical_align_bottom_rounded,
          label: '置于底层',
          shortcut: '$mod+⇧+[',
        ),
        kSlateMenuDivider,
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.toggleLock,
          enabled: hasSelection,
          icon: isLocked ? Icons.lock_open_rounded : Icons.lock_rounded,
          label: isLocked ? '解锁' : '锁定',
          shortcut: '$mod+⇧+L',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.editLink,
          enabled: isSingle,
          icon: Icons.link_rounded,
          label: '编辑超链接',
          shortcut: '$mod+K',
        ),
        slatePopupMenuItem<_WhiteboardContextAction>(
          value: _WhiteboardContextAction.delete,
          enabled: hasSelection,
          icon: Icons.delete_outline_rounded,
          label: '删除',
          shortcut: 'Delete',
          foregroundColor: colorScheme.error,
        ),
      ],
    );

    if (!mounted || action == null) return;
    switch (action) {
      case _WhiteboardContextAction.insertImage:
        final localPos = _lastSecondaryLocalPosition;
        final sceneCenter = localPos != null
            ? _controller.editorState.viewport.screenToScene(localPos)
            : null;
        unawaited(_insertImage(sceneCenter: sceneCenter));
      case _WhiteboardContextAction.paste:
        final localPos = _lastSecondaryLocalPosition;
        final sceneCenter = localPos != null
            ? _controller.editorState.viewport.screenToScene(localPos)
            : null;
        unawaited(_pasteFromClipboard(sceneCenter: sceneCenter));
      case _WhiteboardContextAction.duplicate:
        _controller.duplicateSelected();
      case _WhiteboardContextAction.addToLibrary:
        unawaited(_addSelectionToLibrary());
      case _WhiteboardContextAction.group:
        _controller.groupSelected();
      case _WhiteboardContextAction.ungroup:
        _controller.ungroupSelected();
      case _WhiteboardContextAction.bringToFront:
        _controller.bringToFrontSelected();
      case _WhiteboardContextAction.bringForward:
        _controller.bringForwardSelected();
      case _WhiteboardContextAction.sendBackward:
        _controller.sendBackwardSelected();
      case _WhiteboardContextAction.sendToBack:
        _controller.sendToBackSelected();
      case _WhiteboardContextAction.toggleLock:
        _controller.toggleLockSelected();
      case _WhiteboardContextAction.editLink:
        _controller.openLinkEditor();
      case _WhiteboardContextAction.delete:
        _controller.deleteSelected();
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
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, child) {
                return ColoredBox(
                  color: parseColor(_controller.canvasBackgroundColor),
                  child: child,
                );
              },
              child: _SecondaryPointerGuard(
                onSecondaryPointerDown: (localPosition) {
                  _lastSecondaryLocalPosition = localPosition;
                  _controller.beginSecondaryPointerSuppression();
                  if (!isPresentation) {
                    _controller.selectElementAtIfUnselected(localPosition);
                  }
                },
                onSecondaryPointerEnd: _controller.endSecondaryPointerSuppression,
                onSecondaryTapUp: (globalPosition) {
                  unawaited(_showCanvasContextMenu(globalPosition));
                },
                onPointerPrimaryChanged: _controller.setPointerPrimary,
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
                      final nextSize = constraints.biggest;
                      if (nextSize.width > 0 &&
                          nextSize.height > 0 &&
                          nextSize != _canvasSize) {
                        _canvasSize = nextSize;
                        _scheduleInitialCenterAndReveal(nextSize);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted &&
                              _canvasSizeNotifier.value != nextSize) {
                            _canvasSizeNotifier.value = nextSize;
                          }
                        });
                      }
                      return AnimatedOpacity(
                        opacity: _isCanvasRevealed ? 1.0 : 0.0,
                        duration: SlateMotion.resolveDuration(
                          context,
                          duration: const Duration(milliseconds: 420),
                        ),
                        curve: SlateMotion.effectsCurve,
                        child: AnimatedScale(
                          scale: _isCanvasRevealed ? 1.0 : 0.96,
                          duration: SlateMotion.resolveDuration(
                            context,
                            duration: const Duration(milliseconds: 480),
                          ),
                          curve: SlateMotion.spatialCurve,
                          child: MarkdrawEditor(
                            controller: _controller,
                            config: MarkdrawEditorConfig(
                              initialBackground: tokens.canvasBackgroundHex,
                              showToolbar: false,
                              showPropertyPanel: false,
                              showZoomControls: false,
                              showHelpButton: false,
                              showLibraryPanel: false,
                              showMarkdownButton: false,
                              showMenu: false,
                            ),
                            onSave: widget.onSave,
                            onSaveAs: widget.onSaveAs,
                            onOpen: widget.onOpen,
                            onExportPng: widget.onExportPng,
                            onExportSvg: widget.onExportSvg,
                            onImportImage: !isPresentation
                                ? () => unawaited(_insertImage())
                                : null,
                            onImportLibrary: widget.onImportLibrary,
                            onExportLibrary: widget.onExportLibrary,
                            onSceneChanged: (_) =>
                                widget.workspace.markDirty(widget.document.id),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),

        // Glowing optical laser pointer overlay (replaces markdraw's plain red line)
        Positioned.fill(
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              return CanvasLaserOverlay(
                key: const ValueKey<String>('whiteboard_laser_overlay'),
                enabled: _controller.editorState.activeToolType == ToolType.laser,
                consumePointerEvents: false,
              );
            },
          ),
        ),

        // Subtle Spacebar hold-to-pan indicator (isolated via ValueListenableBuilder
        // so MarkdrawEditor never rebuilds mid-pan)
        Positioned(
          top: isPresentation ? 14 : kSlateTopBarHeight + 8,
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

        // Native Chinese M3E floating library manager (top-left)
        Positioned(
          top: isPresentation ? 14 : kSlateTopBarHeight + 8,
          left: 14,
          bottom: 88,
          child: Align(
            alignment: Alignment.topLeft,
            child: ListenableBuilder(
              listenable: widget.workspace,
              builder: (context, _) {
                final showLibrary = !isPresentation &&
                    widget.workspace.isWhiteboardLibraryOpen;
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
                        alignment: Alignment.topLeft,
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
                  child: showLibrary
                      ? WhiteboardLibraryPanel(
                          key: const ValueKey<String>('wb_library_panel'),
                          store: widget.workspace.whiteboardLibrary,
                          controller: _controller,
                          canvasSize: _canvasSize,
                          onImportLibrary: widget.onImportLibrary,
                          onExportLibrary: widget.onExportLibrary,
                          onExportSelectedItems: _exportLibraryItems,
                          onPlaceItem: _placeLibraryItem,
                          onAddSelectionToLibrary: _addSelectionToLibrary,
                          onClose: () =>
                              widget.workspace.setWhiteboardLibraryOpen(false),
                        )
                      : const SizedBox.shrink(),
                );
              },
            ),
          ),
        ),

        // Native Chinese M3E floating property panel (top-right) with spring entrance
        Positioned(
          top: isPresentation ? 14 : kSlateTopBarHeight + 8,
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
                            canvasSize: _canvasSize,
                          )
                        : const SizedBox.shrink(),
                  );
                },
              ),
            ),
          ),
        ),

        // Floating M3E Minimap (bottom-right, above view toolbar)
        Positioned(
          right: 16,
          bottom: 84,
          child: CanvasMinimapOverlay(
            visible: _isMinimapVisible,
            child: ValueListenableBuilder<Size>(
              key: const ValueKey<String>('whiteboard_minimap'),
              valueListenable: _canvasSizeNotifier,
              builder: (context, size, _) {
                return WhiteboardMinimap(
                  controller: _controller,
                  canvasSize: size,
                );
              },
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
                  onInsertImage: !isPresentation
                      ? () => unawaited(_insertImage())
                      : null,
                ),
                trailing: ListenableBuilder(
                  listenable: Listenable.merge(<Listenable>[
                    widget.workspace,
                    widget.workspace.whiteboardLibrary,
                  ]),
                  builder: (context, _) {
                    final zoom = _controller.editorState.viewport.zoom;
                    final config = _controller.config;
                    return WhiteboardViewToolbar(
                      zoom: zoom,
                      onZoomOut: zoom > config.minZoom + 1e-6 ? _zoomOut : null,
                      onZoomIn: zoom < config.maxZoom - 1e-6 ? _zoomIn : null,
                      onResetZoom: _controller.resetZoom,
                      onZoomToFit: _zoomToFit,
                      isMinimapVisible: _isMinimapVisible,
                      onToggleMinimap: _toggleMinimap,
                      isLibraryVisible:
                          !isPresentation &&
                          widget.workspace.isWhiteboardLibraryOpen,
                      onToggleLibrary: !isPresentation
                          ? widget.workspace.toggleWhiteboardLibrary
                          : null,
                      libraryItemCount:
                          widget.workspace.whiteboardLibrary.length,
                      onGroup: !isPresentation && _controller.canGroupSelected
                          ? _controller.groupSelected
                          : null,
                      onUngroup:
                          !isPresentation && _controller.canUngroupSelected
                              ? _controller.ungroupSelected
                              : null,
                    );
                  },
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

/// Intercepts secondary mouse button events *before* child [Listener] widgets
/// run so `markdraw`'s canvas never treats right-clicks as primary pointer
/// down/up actions.
class _SecondaryPointerGuard extends SingleChildRenderObjectWidget {
  const _SecondaryPointerGuard({
    required this.onSecondaryPointerDown,
    required this.onSecondaryPointerEnd,
    required this.onSecondaryTapUp,
    required this.onPointerPrimaryChanged,
    required super.child,
  });

  final ValueChanged<Offset> onSecondaryPointerDown;
  final VoidCallback onSecondaryPointerEnd;
  final ValueChanged<Offset> onSecondaryTapUp;
  final ValueChanged<bool> onPointerPrimaryChanged;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSecondaryPointerGuard(
      onSecondaryPointerDown: onSecondaryPointerDown,
      onSecondaryPointerEnd: onSecondaryPointerEnd,
      onSecondaryTapUp: onSecondaryTapUp,
      onPointerPrimaryChanged: onPointerPrimaryChanged,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSecondaryPointerGuard renderObject,
  ) {
    renderObject
      ..onSecondaryPointerDown = onSecondaryPointerDown
      ..onSecondaryPointerEnd = onSecondaryPointerEnd
      ..onSecondaryTapUp = onSecondaryTapUp
      ..onPointerPrimaryChanged = onPointerPrimaryChanged;
  }
}

class _RenderSecondaryPointerGuard extends RenderProxyBox {
  _RenderSecondaryPointerGuard({
    required this.onSecondaryPointerDown,
    required this.onSecondaryPointerEnd,
    required this.onSecondaryTapUp,
    required this.onPointerPrimaryChanged,
  });

  ValueChanged<Offset> onSecondaryPointerDown;
  VoidCallback onSecondaryPointerEnd;
  ValueChanged<Offset> onSecondaryTapUp;
  ValueChanged<bool> onPointerPrimaryChanged;

  int? _activeSecondaryPointer;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    // Register self *before* children so handleEvent runs prior to EditorCanvas.
    result.add(BoxHitTestEntry(this, position));
    hitTestChildren(result, position: position);
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      if ((event.buttons & kSecondaryMouseButton) != 0) {
        _activeSecondaryPointer = event.pointer;
        onSecondaryPointerDown(event.localPosition);
      } else {
        final isPrimary = event.kind != PointerDeviceKind.mouse ||
            (event.buttons & kPrimaryMouseButton) != 0;
        onPointerPrimaryChanged(isPrimary);
      }
    } else if (event is PointerUpEvent &&
        event.pointer == _activeSecondaryPointer) {
      _activeSecondaryPointer = null;
      final globalPos = event.position;
      scheduleMicrotask(() {
        onSecondaryPointerEnd();
        onSecondaryTapUp(globalPos);
      });
    } else if (event is PointerCancelEvent &&
        event.pointer == _activeSecondaryPointer) {
      _activeSecondaryPointer = null;
      scheduleMicrotask(onSecondaryPointerEnd);
    }
  }
}

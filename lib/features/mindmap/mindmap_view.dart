import 'dart:async';

import 'package:flutter/gestures.dart';
// Legacy SDK Material surface required by mind_map_flutter's inline TextField.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as legacy_material;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mind_map_flutter/mind_map_flutter.dart';

import '../../core/models/tab_document.dart';
import '../../core/theme/slate_motion.dart';
import '../../core/theme/slate_tokens.dart';
import '../../core/utils/platform_utils.dart';
import '../../core/widgets/canvas_floating_bar.dart';
import '../../core/widgets/canvas_laser_overlay.dart';
import '../../core/widgets/canvas_minimap.dart';
import '../../core/widgets/m3e_connected_button_group.dart';
import '../../core/widgets/slate_text_prompt_dialog.dart';
import '../../core/widgets/slate_toast.dart';
import '../../core/widgets/window_chrome.dart';
import '../../data/storage/local_file_repository.dart';
import '../workspace/workspace_controller.dart';
import 'widgets/mindmap_canvas_style_panel.dart';
import 'widgets/mindmap_floating_toolbar.dart';
import 'widgets/mindmap_icon_picker_dialog.dart';
import 'widgets/mindmap_minimap.dart';

/// Mind map editor pane powered by `mind_map_flutter` with full M3E toolbar,
/// 100% initial centering, lossless attribute hydration, theme sync, Chinese UI,
/// interactive summary selection feedback, animated arrow source badge, and PNG export.
class MindMapView extends StatefulWidget {
  const MindMapView({
    super.key,
    required this.document,
    required this.workspace,
  });

  final TabDocument document;
  final WorkspaceController workspace;

  @override
  State<MindMapView> createState() => _MindMapViewState();
}

class _MindMapViewState extends State<MindMapView> {
  static const LocalFileRepository _fileRepo = LocalFileRepository();


  static const List<Color> _nodeBgPalette = <Color>[
    Color(0xFFDBEAFE), // Tech Blue soft
    Color(0xFFDCFCE7), // Mint
    Color(0xFFFEF3C7), // Amber
    Color(0xFFFCE7F3), // Rose
    Color(0xFFEDE9FE), // Violet
    Color(0xFFF1F5F9), // Neutral Slate
  ];

  static const List<Color> _nodeTextPalette = <Color>[
    Color(0xFF0F172A),
    Color(0xFF1D4ED8),
    Color(0xFF047857),
    Color(0xFFB45309),
    Color(0xFFBE123C),
    Color(0xFFFFFFFF),
  ];

  late final MindMapData _initialData;
  late final MindMapController _controller;
  late final DocumentSerializer _serializer;
  StreamSubscription<MindMapEvent>? _eventSub;
  Map<String, dynamic>? _loadedRootJson;

  final ValueNotifier<Size> _viewportSizeNotifier =
      ValueNotifier<Size>(Size.zero);
  Size _viewportSize = Size.zero;
  bool _didInitialCenter = false;
  bool _isCanvasRevealed = false;
  bool _isFocusMode = false;
  bool _isReadOnly = false;
  bool _isStylePanelOpen = false;
  bool _isMinimapVisible = false;
  bool _hasCustomTheme = false;
  Brightness? _syncedBrightness;
  MindMapInteractionMode _interactionMode = MindMapInteractionMode.normal;

  @override
  void initState() {
    super.initState();
    final initialTheme = widget.workspace.themeMode == ThemeMode.dark
        ? MindMapStylePresets.techBlueDark
        : MindMapStylePresets.techBlue;

    _initialData = _buildInitialData(
      widget.document.initialContent,
      initialTheme,
    );

    _controller = MindMapController(
      initialData: _initialData,
      config: _buildConfig(readOnly: false),
    );
    _serializer = _controller.exportToJson;

    // Register workspace hooks immediately so hydration anomalies can never
    // leave a mounted tab unable to save or export.
    _registerWorkspaceHooks(widget.workspace, widget.document.id);

    // Hydrate icons, hyperlinks, styles, and collapsed state for loaded files.
    if (_loadedRootJson != null) {
      try {
        _hydrateNodeAttributes(_loadedRootJson!, _controller.getData().nodeData);
      } catch (e) {
        debugPrint('MindMapView: failed to hydrate node attributes: $e');
      }
    }

    _eventSub = _controller.eventStream.listen((event) {
      if (event is FinishEditEvent ||
          event is NodeOperationEvent ||
          event is MoveNodeEvent ||
          event is ArrowCreatedEvent ||
          event is SummaryCreatedEvent) {
        widget.workspace.markDirty(widget.document.id);
      }
      if (event is ArrowCreatedEvent &&
          _interactionMode == MindMapInteractionMode.creatingArrow) {
        setState(() => _interactionMode = MindMapInteractionMode.normal);
      }
      if (event is SummaryCreatedEvent &&
          _interactionMode == MindMapInteractionMode.creatingSummary) {
        setState(() => _interactionMode = MindMapInteractionMode.normal);
      }
    });

    _controller.addListener(_handleControllerChanged);

    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    final MindMapInteractionMode nextMode;
    if (_controller.isSummaryCreationMode) {
      nextMode = MindMapInteractionMode.creatingSummary;
    } else if (_controller.isArrowCreationMode) {
      nextMode = MindMapInteractionMode.creatingArrow;
    } else if (_interactionMode == MindMapInteractionMode.laser) {
      nextMode = MindMapInteractionMode.laser;
    } else {
      nextMode = MindMapInteractionMode.normal;
    }
    if (nextMode != _interactionMode) {
      setState(() => _interactionMode = nextMode);
    }
  }

  void _registerWorkspaceHooks(WorkspaceController workspace, String tabId) {
    workspace.registerSerializer(tabId, _serializer);
    workspace.registerExportHandlers(
      tabId,
      TabExportHandlers(
        exportPng: ({double pixelRatio = 2.0}) =>
            _controller.exportToPng(pixelRatio: pixelRatio),
      ),
    );
    workspace.registerViewActions(
      tabId,
      TabViewActions(
        toggleFocusMode: _toggleFocusMode,
        resetZoom: _resetZoomAndCenter,
        zoomToFit: _controller.fitToView,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant MindMapView oldWidget) {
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
    _syncedBrightness = brightness;
    if (!_hasCustomTheme) {
      _controller.setTheme(
        brightness == Brightness.dark
            ? MindMapStylePresets.techBlueDark
            : MindMapStylePresets.techBlue,
      );
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _controller.removeListener(_handleControllerChanged);
    _eventSub?.cancel();
    _viewportSizeNotifier.dispose();
    widget.workspace.unregisterSerializer(
      widget.document.id,
      expected: _serializer,
    );
    widget.workspace.unregisterExportHandlers(widget.document.id);
    widget.workspace.unregisterViewActions(widget.document.id);
    _controller.dispose();
    super.dispose();
  }

  MindMapConfig _buildConfig({required bool readOnly}) {
    return MindMapConfig(
      allowUndo: true,
      enableKeyboardShortcuts: !readOnly,
      enableContextMenu: !readOnly,
      enableDragDrop: !readOnly,
      readOnly: readOnly,
      minScale: 0.1,
      maxScale: 5.0,
      maxHistorySize: 50,
      locale: MindMapLocale.zh,
    );
  }

  MindMapData _buildInitialData(String? rawContent, MindMapTheme theme) {
    final defaultTheme = theme;
    if (rawContent != null && rawContent.trim().isNotEmpty) {
      final payload = _fileRepo.unwrapMindMapPayload(rawContent);
      final rootMap = payload?['nodeData'];
      if (rootMap is Map<String, dynamic>) {
        _loadedRootJson = rootMap;
        MindMapTheme resolvedTheme = defaultTheme;
        final rawTheme = payload?['theme'];
        if (rawTheme is Map<String, dynamic>) {
          try {
            resolvedTheme = MindMapTheme.fromJson(rawTheme);
            _hasCustomTheme = true;
          } catch (e) {
            debugPrint('MindMapView: failed to parse saved theme: $e');
          }
        }
        final rawDir = payload?['direction'];
        final direction = rawDir is String
            ? LayoutDirectionExtension.fromJson(rawDir)
            : LayoutDirection.side;
        return MindMapData(
          nodeData: _parseNode(rootMap),
          theme: resolvedTheme,
          direction: direction,
        );
      }
    }

    return MindMapData(
      nodeData: NodeData.create(
        topic: '中心主题',
        children: <NodeData>[
          NodeData.create(topic: '分支 1'),
          NodeData.create(topic: '分支 2'),
          NodeData.create(topic: '分支 3'),
        ],
      ),
      theme: defaultTheme,
    );
  }

  NodeData _parseNode(Map<String, dynamic> map) {
    final topic = map['topic']?.toString() ?? '节点';
    final rawChildren = map['children'];
    final children = <NodeData>[];
    if (rawChildren is List) {
      for (final item in rawChildren) {
        if (item is Map<String, dynamic>) {
          children.add(_parseNode(item));
        }
      }
    }
    return NodeData.create(topic: topic, children: children);
  }

  /// Restores icons, hyperlinks, styles, and collapsed state onto the created tree.
  void _hydrateNodeAttributes(Map<String, dynamic> jsonNode, NodeData node) {
    final nodeId = node.id;

    final rawIcons = jsonNode['icons'];
    if (rawIcons is List) {
      for (final icon in rawIcons) {
        final iconStr = icon.toString();
        if (iconStr.isNotEmpty) {
          _controller.addNodeIcon(nodeId, iconStr);
        }
      }
    }

    final hyperLink = jsonNode['hyperLink'];
    if (hyperLink is String && hyperLink.trim().isNotEmpty) {
      _controller.setNodeHyperLink(nodeId, hyperLink.trim());
    }

    final style = jsonNode['style'];
    if (style is Map<String, dynamic>) {
      final bg = _parseColor(style['background']);
      if (bg != null) _controller.setNodeBackground(nodeId, bg);

      final fg = _parseColor(style['color']);
      if (fg != null) _controller.setNodeColor(nodeId, fg);

      final fontSize = style['fontSize'];
      if (fontSize is num && fontSize > 0) {
        _controller.setNodeFontSize(nodeId, fontSize.toDouble());
      }

      final fontWeight = style['fontWeight'];
      if (fontWeight == 'bold' || fontWeight == 'w700' || fontWeight == 700) {
        _controller.setNodeFontWeight(nodeId, FontWeight.bold);
      }
    }

    if (jsonNode['expanded'] == false && node.children.isNotEmpty) {
      _controller.collapseNode(nodeId);
    }

    final rawChildren = jsonNode['children'];
    if (rawChildren is List) {
      final count = rawChildren.length < node.children.length
          ? rawChildren.length
          : node.children.length;
      for (int i = 0; i < count; i++) {
        final childJson = rawChildren[i];
        if (childJson is Map<String, dynamic>) {
          _hydrateNodeAttributes(childJson, node.children[i]);
        }
      }
    }
  }

  Color? _parseColor(Object? raw) {
    if (raw is int) return Color(raw);
    if (raw is! String) return null;
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      return value != null ? Color(value) : null;
    }
    if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      return value != null ? Color(value) : null;
    }
    return null;
  }

  String? _findNodeTopic(NodeData node, String targetId) {
    if (node.id == targetId) return node.topic;
    for (final child in node.children) {
      final found = _findNodeTopic(child, targetId);
      if (found != null) return found;
    }
    return null;
  }

  String _activeNodeId() {
    final selected = _controller.getSelectedNodeIds();
    return selected.isNotEmpty
        ? selected.first
        : _controller.getData().nodeData.id;
  }

  bool _isRootSelected() {
    final selected = _controller.getSelectedNodeIds();
    final rootId = _controller.getData().nodeData.id;
    return selected.isEmpty || selected.first == rootId;
  }

  void _showNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    SlateToast.show(context, message, isError: isError);
  }

  void _addChildNode() {
    _controller.addChildNode(_activeNodeId(), topic: '新子节点');
    widget.workspace.markDirty(widget.document.id);
  }

  void _addSiblingNode() {
    final rootId = _controller.getData().nodeData.id;
    final activeId = _activeNodeId();
    if (activeId == rootId) {
      _controller.addChildNode(rootId, topic: '新分支');
    } else {
      _controller.addSiblingNode(activeId, topic: '同级节点');
    }
    widget.workspace.markDirty(widget.document.id);
  }

  void _addParentNode() {
    if (_isRootSelected()) return;
    _controller.addParentNode(_activeNodeId(), topic: '父级主题');
    widget.workspace.markDirty(widget.document.id);
  }

  void _deleteSelectedNode() {
    if (_isRootSelected()) return;
    _controller.removeNode(_activeNodeId());
    widget.workspace.markDirty(widget.document.id);
  }

  void _toggleSummaryMode() {
    if (_interactionMode == MindMapInteractionMode.creatingSummary) {
      _controller.exitSummaryCreationMode();
      setState(() => _interactionMode = MindMapInteractionMode.normal);
      return;
    }
    if (_interactionMode == MindMapInteractionMode.creatingArrow) {
      _controller.exitArrowCreationMode();
    }

    // Preserve any non-root nodes the user already selected before clicking Summary.
    final rootId = _controller.getData().nodeData.id;
    final preselected = _controller
        .getSelectedNodeIds()
        .where((id) => id != rootId)
        .toList(growable: false);

    _controller.startSummaryCreationMode();
    for (final id in preselected) {
      _controller.toggleSummaryNodeSelection(id);
    }
    setState(() => _interactionMode = MindMapInteractionMode.creatingSummary);
  }

  void _confirmSummary() {
    if (_controller.summarySelectedNodeIds.isEmpty) {
      _showNotice('请先在画布中点击至少 1 个非根节点');
      return;
    }
    try {
      _controller.createSummaryFromSelection(label: '概要');
      _controller.exitSummaryCreationMode();
      widget.workspace.markDirty(widget.document.id);
      setState(() => _interactionMode = MindMapInteractionMode.normal);
    } catch (e) {
      _showNotice('无法创建概要：请仅选择非根节点（不含中心主题）', isError: true);
    }
  }

  void _toggleArrowMode() {
    if (_interactionMode == MindMapInteractionMode.creatingArrow) {
      _controller.exitArrowCreationMode();
      setState(() => _interactionMode = MindMapInteractionMode.normal);
      return;
    }
    if (_interactionMode == MindMapInteractionMode.creatingSummary) {
      _controller.exitSummaryCreationMode();
    }
    _controller.startArrowCreationMode();
    setState(() => _interactionMode = MindMapInteractionMode.creatingArrow);
  }

  void _restartArrowSource() {
    _controller.exitArrowCreationMode();
    _controller.startArrowCreationMode();
  }

  bool _isActiveMindMap() {
    if (!mounted) return false;
    if (widget.workspace.activeTab?.id != widget.document.id) return false;
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!_isActiveMindMap()) return false;

    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _interactionMode == MindMapInteractionMode.laser) {
      setState(() => _interactionMode = MindMapInteractionMode.normal);
      return true;
    }

    if (event.logicalKey == LogicalKeyboardKey.keyL) {
      final keyboard = HardwareKeyboard.instance;
      final hasPrimaryModifier = PlatformUtils.isMacOS
          ? keyboard.isMetaPressed && !keyboard.isControlPressed
          : keyboard.isControlPressed && !keyboard.isMetaPressed;
      if (hasPrimaryModifier && !keyboard.isShiftPressed && !keyboard.isAltPressed) {
        _toggleLaserMode();
        return true;
      }
    }

    return false;
  }

  void _toggleLaserMode() {
    if (_interactionMode == MindMapInteractionMode.laser) {
      setState(() => _interactionMode = MindMapInteractionMode.normal);
      return;
    }
    if (_interactionMode == MindMapInteractionMode.creatingArrow) {
      _controller.exitArrowCreationMode();
    } else if (_interactionMode == MindMapInteractionMode.creatingSummary) {
      _controller.exitSummaryCreationMode();
    }
    setState(() => _interactionMode = MindMapInteractionMode.laser);
  }

  void _cancelInteractionMode() {
    if (_interactionMode == MindMapInteractionMode.creatingArrow) {
      _controller.exitArrowCreationMode();
    } else if (_interactionMode == MindMapInteractionMode.creatingSummary) {
      _controller.exitSummaryCreationMode();
    }
    setState(() => _interactionMode = MindMapInteractionMode.normal);
  }

  void _toggleFocusMode() {
    if (_isFocusMode) {
      _controller.exitFocusMode();
      setState(() => _isFocusMode = false);
      _controller.centerView();
      return;
    }
    _controller.focusNode(_activeNodeId());
    setState(() => _isFocusMode = true);
    _controller.centerView();
  }

  void _toggleReadOnly() {
    if (_interactionMode == MindMapInteractionMode.creatingArrow ||
        _interactionMode == MindMapInteractionMode.creatingSummary) {
      _cancelInteractionMode();
    }
    final next = !_isReadOnly;
    _controller.updateConfig(_buildConfig(readOnly: next));
    setState(() {
      _isReadOnly = next;
      if (next) _isStylePanelOpen = false;
    });
  }

  void _toggleStylePanel() {
    setState(() => _isStylePanelOpen = !_isStylePanelOpen);
  }

  void _toggleMinimap() {
    setState(() => _isMinimapVisible = !_isMinimapVisible);
  }

  void _applyLayoutDirection(LayoutDirection direction) {
    _controller.setLayoutDirection(direction);
    _controller.centerView();
    widget.workspace.markDirty(widget.document.id);
  }

  void _applyThemePreset(MindMapTheme theme) {
    _hasCustomTheme = true;
    _controller.setTheme(theme);
    widget.workspace.markDirty(widget.document.id);
  }

  void _applyCanvasBackground(Color bgColor) {
    _hasCustomTheme = true;
    final current = _controller.getData().theme;
    _controller.setTheme(
      current.copyWith(
        variables: MindMapStylePresets.cloneVariables(
          current.variables,
          bgColor: bgColor,
        ),
      ),
    );
    widget.workspace.markDirty(widget.document.id);
  }

  void _applyNodeRadius(double radius) {
    _hasCustomTheme = true;
    final current = _controller.getData().theme;
    _controller.setTheme(
      current.copyWith(
        variables: MindMapStylePresets.cloneVariables(
          current.variables,
          rootRadius: radius,
          mainRadius: radius,
        ),
      ),
    );
    widget.workspace.markDirty(widget.document.id);
  }

  void _applySpacing({
    required double nodeGapX,
    required double nodeGapY,
    required double mainGapX,
    required double mainGapY,
  }) {
    _hasCustomTheme = true;
    final current = _controller.getData().theme;
    _controller.setTheme(
      current.copyWith(
        variables: MindMapStylePresets.cloneVariables(
          current.variables,
          nodeGapX: nodeGapX,
          nodeGapY: nodeGapY,
          mainGapX: mainGapX,
          mainGapY: mainGapY,
        ),
      ),
    );
    widget.workspace.markDirty(widget.document.id);
  }

  Future<void> _showIconPickerDialog() => _showIconPickerForNode(_activeNodeId());

  Future<void> _showIconPickerForNode(String nodeId) async {
    await MindMapIconPickerDialog.show(
      context,
      controller: _controller,
      nodeId: nodeId,
      onChanged: () => widget.workspace.markDirty(widget.document.id),
    );
  }

  NodeData? _findNode(NodeData root, String id) {
    if (root.id == id) return root;
    for (final child in root.children) {
      final found = _findNode(child, id);
      if (found != null) return found;
    }
    return null;
  }

  Future<void> _showStyleDialog() async {
    final nodeId = _activeNodeId();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final colorScheme = Theme.of(context).colorScheme;
            final nodeStyle =
                _findNode(_controller.getData().nodeData, nodeId)?.style;
            final currentBg = nodeStyle?.background;
            final currentTextColor = nodeStyle?.color;
            final currentFontSize = nodeStyle?.fontSize;
            final currentFontWeight = nodeStyle?.fontWeight;

            return AlertDialog(
              title: const Text('节点样式与配色'),
              content: SizedBox(
                width: 340,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '背景配色',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _nodeBgPalette.map((color) {
                        final isActive = currentBg != null &&
                            currentBg.toARGB32() == color.toARGB32();
                        return InkWell(
                          onTap: () {
                            _controller.setNodeBackground(nodeId, color);
                            widget.workspace.markDirty(widget.document.id);
                          },
                          borderRadius: BorderRadius.circular(99),
                          child: AnimatedContainer(
                            duration: SlateMotion.resolveDuration(context),
                            curve: SlateMotion.effectsCurve,
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isActive
                                    ? colorScheme.primary
                                    : colorScheme.outlineVariant,
                                width: isActive ? 2.4 : 1.0,
                              ),
                            ),
                            child: isActive
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 15,
                                    color: colorScheme.primary,
                                  )
                                : null,
                          ),
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '文字配色',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _nodeTextPalette.map((color) {
                        final isActive = currentTextColor != null &&
                            currentTextColor.toARGB32() == color.toARGB32();
                        final checkColor = color.computeLuminance() > 0.6
                            ? colorScheme.primary
                            : Colors.white;
                        return InkWell(
                          onTap: () {
                            _controller.setNodeColor(nodeId, color);
                            widget.workspace.markDirty(widget.document.id);
                          },
                          borderRadius: BorderRadius.circular(99),
                          child: AnimatedContainer(
                            duration: SlateMotion.resolveDuration(context),
                            curve: SlateMotion.effectsCurve,
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isActive
                                    ? colorScheme.primary
                                    : colorScheme.outlineVariant,
                                width: isActive ? 2.4 : 1.0,
                              ),
                            ),
                            child: isActive
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 15,
                                    color: checkColor,
                                  )
                                : null,
                          ),
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '字号',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 8),
                    M3EConnectedButtonGroup<double>(
                      unselectedColor: colorScheme.surfaceContainer,
                      items: const <M3EConnectedButtonItem<double>>[
                        M3EConnectedButtonItem<double>(
                          value: 13,
                          label: '13pt',
                        ),
                        M3EConnectedButtonItem<double>(
                          value: 15,
                          label: '15pt',
                        ),
                        M3EConnectedButtonItem<double>(
                          value: 18,
                          label: '18pt',
                        ),
                        M3EConnectedButtonItem<double>(
                          value: 22,
                          label: '22pt',
                        ),
                      ],
                      selectedValue: currentFontSize,
                      onSelected: (size) {
                        _controller.setNodeFontSize(nodeId, size);
                        widget.workspace.markDirty(widget.document.id);
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '字重',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 8),
                    M3EConnectedButtonGroup<FontWeight>(
                      unselectedColor: colorScheme.surfaceContainer,
                      items: const <M3EConnectedButtonItem<FontWeight>>[
                        M3EConnectedButtonItem<FontWeight>(
                          value: FontWeight.normal,
                          label: '常规',
                        ),
                        M3EConnectedButtonItem<FontWeight>(
                          value: FontWeight.bold,
                          label: '加粗',
                        ),
                      ],
                      selectedValue: currentFontWeight,
                      onSelected: (weight) {
                        _controller.setNodeFontWeight(nodeId, weight);
                        widget.workspace.markDirty(widget.document.id);
                      },
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () {
                    _controller.clearNodeImages(nodeId);
                    widget.workspace.markDirty(widget.document.id);
                  },
                  child: const Text('清除图片'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('完成'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showHyperlinkDialog() async {
    final nodeId = _activeNodeId();
    final submitted = await SlateTextPromptDialog.show(
      context,
      title: '设置节点超链接',
      hintText: 'https://example.com（留空则清除链接）',
      confirmLabel: '确定',
    );

    if (submitted == null) return;
    final trimmed = submitted.trim();
    _controller.setNodeHyperLink(nodeId, trimmed.isEmpty ? null : trimmed);
    widget.workspace.markDirty(widget.document.id);
  }

  void _scheduleInitialCenter(Size viewportSize) {
    if (_didInitialCenter) return;
    _didInitialCenter = true;
    // Wait until MindMapWidget's internal first-frame layout & initial transform
    // finish completely while still invisible (opacity = 0), snap to the exact
    // centered position with Duration.zero, then reveal smoothly in place.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        _controller.setViewportSize(_viewportSize);
        _controller.centerView(scale: 1.0, duration: Duration.zero);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _isCanvasRevealed) return;
          setState(() => _isCanvasRevealed = true);
        });
      }));
    });
  }

  static const double _zoomStep = 0.1;

  void _zoomTo(double targetScale) {
    final zm = _controller.zoomPanManager;
    final clamped = targetScale.clamp(zm.minScale, zm.maxScale).toDouble();
    if ((clamped - zm.scale).abs() < 1e-6) return;
    final hasViewport = _viewportSize.width > 0 && _viewportSize.height > 0;
    if (hasViewport) {
      _controller.setViewportSize(_viewportSize);
    }
    final focalPoint = hasViewport
        ? Offset(_viewportSize.width / 2, _viewportSize.height / 2)
        : null;
    _controller.setZoom(
      clamped,
      focalPoint: focalPoint,
      duration: SlateMotion.resolveDuration(
        context,
        duration: const Duration(milliseconds: 180),
      ),
    );
  }

  void _zoomIn() => _zoomTo(_controller.zoomPanManager.scale + _zoomStep);

  void _zoomOut() => _zoomTo(_controller.zoomPanManager.scale - _zoomStep);

  void _resetZoom() => _zoomTo(1.0);

  void _resetZoomAndCenter() {
    if (_viewportSize.width > 0 && _viewportSize.height > 0) {
      _controller.setViewportSize(_viewportSize);
    }
    _controller.centerView(
      scale: 1.0,
      duration: SlateMotion.resolveDuration(
        context,
        duration: const Duration(milliseconds: 420),
      ),
    );
  }

  Widget _buildGuidancePill(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        if (_interactionMode == MindMapInteractionMode.laser) {
          return Material(
            color: colorScheme.errorContainer,
            elevation: 2,
            shadowColor: colorScheme.shadow.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const _PulsingDot(color: Color(0xFFFF1744)),
                  const SizedBox(width: 8),
                  Text(
                    '激光笔模式 · 拖动演示，右键平移，滚轮缩放',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colorScheme.onErrorContainer,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.tonal(
                    onPressed: _cancelInteractionMode,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Text('退出'),
                  ),
                ],
              ),
            ),
          );
        }

        if (_interactionMode == MindMapInteractionMode.creatingSummary) {
          final selectedIds = _controller.summarySelectedNodeIds;
          final rootNode = _controller.getData().nodeData;
          final topics = selectedIds
              .map((id) => _findNodeTopic(rootNode, id) ?? '节点')
              .take(3)
              .toList(growable: false);
          final preview = topics.isEmpty
              ? '点击画布中的节点以加入概要（可多选）'
              : '已选 ${selectedIds.length} 个：${topics.join('、')}${selectedIds.length > 3 ? '…' : ''}';

          return Material(
            color: colorScheme.primaryContainer,
            elevation: 2,
            shadowColor: colorScheme.shadow.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.data_object_rounded,
                    size: 17,
                    color: colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: Text(
                      preview,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: selectedIds.isNotEmpty ? _confirmSummary : null,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: const Text('确定'),
                  ),
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: _cancelInteractionMode,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
          );
        }

        // Arrow creation mode with animated source-selected state
        final sourceId = _controller.arrowSourceNodeId;
        final sourceTopic = sourceId == null
            ? null
            : (_findNodeTopic(_controller.getData().nodeData, sourceId) ??
                '节点');

        return AnimatedContainer(
          duration: SlateMotion.resolveDuration(context),
          curve: SlateMotion.effectsCurve,
          decoration: BoxDecoration(
            color: sourceId == null
                ? colorScheme.primaryContainer
                : colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(tokens.pillRadius),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: colorScheme.shadow.withValues(alpha: 0.12),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedSwitcher(
                duration: SlateMotion.resolveDuration(
                  context,
                  duration: SlateMotion.standardDuration,
                ),
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: CurvedAnimation(
                    parent: anim,
                    curve: SlateMotion.spatialCurve,
                  ),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: sourceId == null
                    ? Row(
                        key: const ValueKey<String>('arrow_step_1'),
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _PulsingDot(color: colorScheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            '步骤 1/2 · 请点击关联线起点节点',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                        ],
                      )
                    : Row(
                        key: ValueKey<String>('arrow_step_2_$sourceId'),
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.check_circle_rounded,
                            size: 17,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.surface,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 140),
                              child: Text(
                                '起点：$sourceTopic',
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _PulsingDot(color: colorScheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            '请点击终点节点',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: colorScheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
              ),
              if (sourceId != null) ...<Widget>[
                const SizedBox(width: 6),
                TextButton(
                  onPressed: _restartArrowSource,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('重选起点'),
                ),
              ],
              const SizedBox(width: 2),
              TextButton(
                onPressed: _cancelInteractionMode,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('取消'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;

    final isPresentation = widget.workspace.isPresentationMode;

    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, child) {
              return ColoredBox(
                color: _controller.getData().theme.variables.bgColor,
                child: child,
              );
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                if (size.width > 0 &&
                    size.height > 0 &&
                    size != _viewportSize) {
                  _viewportSize = size;
                  _controller.setViewportSize(size);
                  _scheduleInitialCenter(size);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _viewportSizeNotifier.value != size) {
                      _viewportSizeNotifier.value = size;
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
                    child: legacy_material.Material(
                      type: legacy_material.MaterialType.transparency,
                      child: MindMapWidget(
                        initialData: _initialData,
                        controller: _controller,
                        config: _buildConfig(readOnly: _isReadOnly),
                        onRequestAddIcon: _showIconPickerForNode,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),

        // Glowing optical laser pointer overlay (blocks node drags while
        // forwarding wheel zoom and right-click panning to the mind map).
        Positioned.fill(
          child: CanvasLaserOverlay(
            key: const ValueKey<String>('mindmap_laser_overlay'),
            enabled: _interactionMode == MindMapInteractionMode.laser,
            consumePointerEvents: true,
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                if (_viewportSize.width > 0 && _viewportSize.height > 0) {
                  _controller.setViewportSize(_viewportSize);
                }
                _controller.zoomPanManager.handleMouseWheel(
                  event,
                  event.localPosition,
                );
              }
            },
            onSecondaryPanStart: (pos) =>
                _controller.zoomPanManager.handlePanStart(pos),
            onSecondaryPanUpdate: (delta) =>
                _controller.zoomPanManager.handlePanUpdate(delta),
            onSecondaryPanEnd: () => _controller.zoomPanManager.handlePanEnd(),
          ),
        ),

        // Focus mode / interactive guidance pill (top-center) with M3E spring entrance
        Positioned(
          top: isPresentation ? 14 : kSlateTopBarHeight + 8,
          left: 0,
          right: 0,
          child: Center(
            child: AnimatedSwitcher(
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
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, -0.22),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(
                        parent: anim,
                        curve: SlateMotion.spatialCurve,
                      ),
                    ),
                    child: child,
                  ),
                );
              },
              child: _interactionMode != MindMapInteractionMode.normal
                  ? KeyedSubtree(
                      key: ValueKey<MindMapInteractionMode>(_interactionMode),
                      child: _buildGuidancePill(context),
                    )
                  : _isFocusMode
                      ? Material(
                          key: const ValueKey<String>('mindmap_focus_pill'),
                          color: colorScheme.primaryContainer,
                          elevation: 1,
                          borderRadius:
                              BorderRadius.circular(tokens.pillRadius),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.filter_center_focus_rounded,
                                  size: 16,
                                  color: colorScheme.onPrimaryContainer,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '聚焦模式',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: colorScheme.onPrimaryContainer,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                                const SizedBox(width: 10),
                                FilledButton.tonal(
                                  onPressed: _toggleFocusMode,
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  child: const Text('退出'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
            ),
          ),
        ),

        // Floating M3E Canvas Style Panel (top-right) with spring scale+fade
        Positioned(
          top: isPresentation ? 14 : kSlateTopBarHeight + 8,
          right: 14,
          bottom: 88,
          child: Align(
            alignment: Alignment.topRight,
            child: AnimatedSwitcher(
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
              child: (_isStylePanelOpen && !isPresentation && !_isReadOnly)
                  ? ListenableBuilder(
                      key: const ValueKey<String>('mindmap_style_panel'),
                      listenable: _controller,
                      builder: (context, _) {
                        return MindMapCanvasStylePanel(
                          currentDirection: _controller.getLayoutDirection(),
                          currentTheme: _controller.getData().theme,
                          onSelectDirection: _applyLayoutDirection,
                          onSelectTheme: _applyThemePreset,
                          onSelectBackground: _applyCanvasBackground,
                          onSelectRadius: _applyNodeRadius,
                          onSelectSpacing: _applySpacing,
                          onClose: _toggleStylePanel,
                        );
                      },
                    )
                  : const SizedBox.shrink(),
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
              key: const ValueKey<String>('mindmap_minimap'),
              valueListenable: _viewportSizeNotifier,
              builder: (context, size, _) {
                return MindMapMinimap(
                  controller: _controller,
                  viewportSize: size,
                );
              },
            ),
          ),
        ),

        // Three-zone M3E bottom dock:
        // left = history, center = node creation/annotation, right = view & state
        Positioned(
          left: 16,
          right: 16,
          bottom: 20,
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              final rootSelected = _isRootSelected();
              return CanvasBottomBarDock(
                leading: _isReadOnly
                    ? null
                    : CanvasHistoryBar(
                        onUndo: _controller.canUndo()
                            ? () {
                                _controller.undo();
                                widget.workspace.markDirty(widget.document.id);
                              }
                            : null,
                        onRedo: _controller.canRedo()
                            ? () {
                                _controller.redo();
                                widget.workspace.markDirty(widget.document.id);
                              }
                            : null,
                      ),
                center: _isReadOnly
                    ? CanvasFloatingBar(
                        children: <Widget>[
                          CanvasToolIconButton(
                            iconWidget: const LaserToolIcon(),
                            tooltip:
                                '激光笔 (${PlatformUtils.primaryModifierLabel}+L)',
                            isActive:
                                _interactionMode == MindMapInteractionMode.laser,
                            onPressed: _toggleLaserMode,
                          ),
                        ],
                      )
                    : MindMapFloatingToolbar(
                        canDelete: !rootSelected,
                        canInsertParent: !rootSelected,
                        isReadOnly: _isReadOnly,
                        interactionMode: _interactionMode,
                        onAddChild: _addChildNode,
                        onAddSibling: _addSiblingNode,
                        onAddParent: _addParentNode,
                        onDeleteNode: _deleteSelectedNode,
                        onPickIcon: _showIconPickerDialog,
                        onEditStyle: _showStyleDialog,
                        onEditLink: _showHyperlinkDialog,
                        onToggleSummaryMode: _toggleSummaryMode,
                        onToggleArrowMode: _toggleArrowMode,
                        onToggleLaserMode: _toggleLaserMode,
                      ),
                trailing: Builder(
                  builder: (context) {
                    final zm = _controller.zoomPanManager;
                    return MindMapViewToolbar(
                      isFocusMode: _isFocusMode,
                      isReadOnly: _isReadOnly,
                      isStylePanelOpen: _isStylePanelOpen,
                      zoom: zm.scale,
                      onToggleStylePanel: _toggleStylePanel,
                      onToggleFocusMode: _toggleFocusMode,
                      onToggleReadOnly: _toggleReadOnly,
                      onZoomOut: zm.scale > zm.minScale + 1e-6 ? _zoomOut : null,
                      onZoomIn: zm.scale < zm.maxScale - 1e-6 ? _zoomIn : null,
                      onResetZoom: _resetZoom,
                      onCenterView: _resetZoomAndCenter,
                      onFitToView: _controller.fitToView,
                      isMinimapVisible: _isMinimapVisible,
                      onToggleMinimap: _toggleMinimap,
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Subtle pulsing dot indicator for active interactive selection steps.
class _PulsingDot extends StatefulWidget {
  const _PulsingDot({required this.color});

  final Color color;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _anim.stop();
      _anim.value = 1.0;
    } else if (!_anim.isAnimating) {
      _anim.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        final scale = 0.75 + (_anim.value * 0.45);
        final alpha = 0.45 + (_anim.value * 0.55);
        return Transform.scale(
          scale: scale,
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: widget.color.withValues(alpha: alpha),
              shape: BoxShape.circle,
            ),
          ),
        );
      },
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:mind_map_flutter/mind_map_flutter.dart';

import '../../../core/theme/slate_motion.dart';
import '../../../core/theme/slate_tokens.dart';

/// Categorized M3E dedicated vector icon picker for MindMap nodes.
/// Uses the exact same Canvas vector renderer as the mind-map canvas and
/// supports instant toggle, mutually-exclusive replacement (priority/progress/flag),
/// and one-click clear.
class MindMapIconPickerDialog extends StatelessWidget {
  const MindMapIconPickerDialog({
    super.key,
    required this.controller,
    required this.nodeId,
    required this.onChanged,
  });

  final MindMapController controller;
  final String nodeId;
  final VoidCallback onChanged;

  static Future<void> show(
    BuildContext context, {
    required MindMapController controller,
    required String nodeId,
    required VoidCallback onChanged,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => MindMapIconPickerDialog(
        controller: controller,
        nodeId: nodeId,
        onChanged: onChanged,
      ),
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

  void _toggleIcon(NodeVectorIconDef def, List<String> currentIcons) {
    if (currentIcons.contains(def.id)) {
      controller.removeNodeIcon(nodeId, def.id);
      onChanged();
      return;
    }

    // Replace existing badge in the same mutually-exclusive group (e.g. Priority / Progress / Flag).
    if (def.exclusiveGroup != null) {
      for (final existing in List<String>.of(currentIcons)) {
        final existingDef = NodeVectorIcons.byId[existing];
        if (existingDef?.exclusiveGroup == def.exclusiveGroup) {
          controller.removeNodeIcon(nodeId, existing);
        }
      }
    }

    controller.addNodeIcon(nodeId, def.id);
    onChanged();
  }

  void _clearAllIcons(List<String> currentIcons) {
    for (final icon in List<String>.of(currentIcons)) {
      controller.removeNodeIcon(nodeId, icon);
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.slateTokens;

    // Group catalog preserving insertion order.
    final grouped = <String, List<NodeVectorIconDef>>{};
    for (final def in NodeVectorIcons.catalog) {
      grouped.putIfAbsent(def.category, () => <NodeVectorIconDef>[]).add(def);
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final node = _findNode(controller.getData().nodeData, nodeId);
        final currentIcons = node?.icons ?? const <String>[];

        return AlertDialog(
          title: const Text('节点图标'),
          content: SizedBox(
            width: 392,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final entry in grouped.entries) ...<Widget>[
                    Text(
                      entry.key,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: entry.value.map((def) {
                          final active = currentIcons.contains(def.id);
                          final radius = active
                              ? tokens.selectedMorphRadius
                              : tokens.pillRadius;
                          return Tooltip(
                            message: def.label,
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _toggleIcon(def, currentIcons),
                                borderRadius: BorderRadius.circular(radius),
                                child: AnimatedContainer(
                                  duration:
                                      SlateMotion.resolveDuration(context),
                                  curve: SlateMotion.effectsCurve,
                                  width: 38,
                                  height: 38,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? colorScheme.primaryContainer
                                        : colorScheme.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(radius),
                                  ),
                                  child: SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CustomPaint(
                                      painter: _VectorIconPreviewPainter(
                                        def.id,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(growable: false),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
          actions: <Widget>[
            if (currentIcons.isNotEmpty)
              TextButton(
                onPressed: () => _clearAllIcons(currentIcons),
                child: const Text('清空图标'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('完成'),
            ),
          ],
        );
      },
    );
  }
}

class _VectorIconPreviewPainter extends CustomPainter {
  const _VectorIconPreviewPainter(this.iconId);

  final String iconId;

  @override
  void paint(Canvas canvas, Size size) {
    NodeVectorIcons.paintVectorIcon(canvas, iconId, Offset.zero & size);
  }

  @override
  bool shouldRepaint(covariant _VectorIconPreviewPainter oldDelegate) =>
      oldDelegate.iconId != iconId;
}

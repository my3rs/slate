import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mind_map_flutter/mind_map_flutter.dart';
import 'package:mind_map_flutter/src/layout/layout_engine.dart';
import 'package:mind_map_flutter/src/rendering/mind_map_painter.dart';
import 'package:mind_map_flutter/src/rendering/node_renderer.dart';

class _ParagraphCountingCanvas implements Canvas {
  int paragraphCount = 0;

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    paragraphCount++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('Edit mode canvas text suppression (anti-ghosting)', () {
    test('NodeRenderer skips topic text when hideTopicText is true', () {
      final child = NodeData.create(id: 'child-1', topic: 'Child Topic');
      final theme = MindMapTheme.light;
      final size = NodeRenderer.measureNodeSize(child, theme, false, 2);
      final layout = NodeLayout(position: Offset.zero, size: size);

      final visibleCanvas = _ParagraphCountingCanvas();
      NodeRenderer.drawNode(
        visibleCanvas,
        child,
        layout,
        theme,
        true,
        false,
        depth: 2,
      );
      expect(visibleCanvas.paragraphCount, equals(1));

      final hiddenCanvas = _ParagraphCountingCanvas();
      NodeRenderer.drawNode(
        hiddenCanvas,
        child,
        layout,
        theme,
        true,
        false,
        depth: 2,
        hideTopicText: true,
      );
      expect(hiddenCanvas.paragraphCount, equals(0));
    });

    test('MindMapPainter hides only the editing node topic text', () {
      final child1 = NodeData.create(id: 'child-1', topic: 'Child 1');
      final child2 = NodeData.create(id: 'child-2', topic: 'Child 2');
      final root = NodeData.create(
        id: 'root',
        topic: 'Root',
        children: [child1, child2],
      );
      final data = MindMapData(nodeData: root, theme: MindMapTheme.light);
      final layouts = LayoutEngine().calculateLayout(
        root,
        data.theme,
        data.direction,
      );

      final normalCanvas = _ParagraphCountingCanvas();
      MindMapPainter(data: data, nodeLayouts: layouts).paint(
        normalCanvas,
        const Size(800, 600),
      );
      expect(normalCanvas.paragraphCount, equals(3));

      final editingCanvas = _ParagraphCountingCanvas();
      MindMapPainter(
        data: data,
        nodeLayouts: layouts,
        editingNodeId: child1.id,
      ).paint(editingCanvas, const Size(800, 600));
      expect(editingCanvas.paragraphCount, equals(2));
    });

    test('MindMapPainter.shouldRepaint reacts to editing IDs', () {
      final root = NodeData.create(id: 'root', topic: 'Root');
      final data = MindMapData(nodeData: root, theme: MindMapTheme.light);
      final layouts = LayoutEngine().calculateLayout(
        root,
        data.theme,
        data.direction,
      );

      final base = MindMapPainter(data: data, nodeLayouts: layouts);
      expect(
        MindMapPainter(
          data: data,
          nodeLayouts: layouts,
          editingNodeId: 'root',
        ).shouldRepaint(base),
        isTrue,
      );
      expect(
        MindMapPainter(
          data: data,
          nodeLayouts: layouts,
          editingSummaryId: 'summary-1',
        ).shouldRepaint(base),
        isTrue,
      );
      expect(
        MindMapPainter(
          data: data,
          nodeLayouts: layouts,
          editingArrowId: 'arrow-1',
        ).shouldRepaint(base),
        isTrue,
      );
    });
  });
}

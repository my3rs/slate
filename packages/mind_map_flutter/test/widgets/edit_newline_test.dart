import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mind_map_flutter/mind_map_flutter.dart';

void main() {
  group('Node editing Shift+Enter newline', () {
    Future<MindMapController> pumpMindMap(
      WidgetTester tester, {
      String rootTopic = 'First Line',
    }) async {
      final data = MindMapData(
        nodeData: NodeData.create(id: 'root', topic: rootTopic),
        theme: MindMapTheme.light,
      );
      final controller = MindMapController(initialData: data);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 600,
              child: MindMapWidget(
                initialData: data,
                controller: controller,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      controller.selectionManager.selectNode('root');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();

      return controller;
    }

    testWidgets(
      'Shift+Enter inserts newline on single-line node and Enter commits multiline text',
      (tester) async {
        final controller = await pumpMindMap(tester, rootTopic: 'Line 1');

        final textFieldFinder = find.byType(TextField);
        expect(textFieldFinder, findsOneWidget);

        final textFieldBefore = tester.widget<TextField>(textFieldFinder);
        expect(textFieldBefore.maxLines, isNull);
        expect(textFieldBefore.keyboardType, TextInputType.multiline);
        expect(textFieldBefore.textInputAction, TextInputAction.newline);

        // Move caret to end of text
        final editController = textFieldBefore.controller!;
        editController.selection = TextSelection.collapsed(
          offset: editController.text.length,
        );
        await tester.pump();

        // Press Shift+Enter to insert newline
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        // Simulate platform TextInputAction.newline arriving from Windows TextInputPlugin
        await tester.testTextInput.receiveAction(TextInputAction.newline);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();

        expect(editController.text, 'Line 1\n');
        expect(editController.selection, const TextSelection.collapsed(offset: 7));

        // Append second line and commit with Enter
        await tester.enterText(textFieldFinder, 'Line 1\nLine 2');
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(controller.getData().nodeData.topic, 'Line 1\nLine 2');
      },
    );

    testWidgets(
      'Shift+Enter splits text at caret and replaces selection',
      (tester) async {
        final controller = await pumpMindMap(tester, rootTopic: 'HelloWorld');

        final textFieldFinder = find.byType(TextField);
        final editController = tester.widget<TextField>(textFieldFinder).controller!;

        // Place caret between Hello and World
        editController.selection = const TextSelection.collapsed(offset: 5);
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();

        expect(editController.text, 'Hello\nWorld');
        expect(editController.selection, const TextSelection.collapsed(offset: 6));

        // Select "Wor" and press Shift+NumpadEnter
        editController.selection = const TextSelection(
          baseOffset: 6,
          extentOffset: 9,
        );
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftRight);
        await tester.pumpAndSettle();

        expect(editController.text, 'Hello\n\nld');
        expect(editController.selection, const TextSelection.collapsed(offset: 7));

        // Commit with Enter
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(controller.getData().nodeData.topic, 'Hello\n\nld');
      },
    );
  });
}

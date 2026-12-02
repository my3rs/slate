import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slate/core/models/document_type.dart';
import 'package:slate/features/workspace/widgets/slate_export_dialog.dart';

void main() {
  testWidgets('whiteboard export dialog supports PNG quality and SVG switch',
      (WidgetTester tester) async {
    SlateExportRequest? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await SlateExportDialog.show(
                  context,
                  documentType: DocumentType.whiteboard,
                  documentTitle: '架构草图',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('导出文档'), findsOneWidget);
    expect(find.text('PNG 图片'), findsOneWidget);
    expect(find.text('SVG 矢量图'), findsOneWidget);
    expect(find.text('SimpleMindMap (.smm)'), findsNothing);
    expect(find.text('清晰度'), findsOneWidget);
    expect(find.text('标准'), findsOneWidget);
    expect(find.text('高清'), findsOneWidget);
    expect(find.text('超清'), findsOneWidget);

    await tester.tap(find.text('超清'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.format, SlateExportFormat.png);
    expect(result!.quality, SlatePngQuality.ultraHd);
    expect(result!.quality.pixelRatio, 3.0);

    // Reopen and switch to SVG: quality selector should disappear.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SVG 矢量图'));
    await tester.pumpAndSettle();

    expect(find.text('清晰度'), findsNothing);

    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();

    expect(result!.format, SlateExportFormat.svg);
  });

  testWidgets('mindmap export dialog supports PNG quality and SMM switch',
      (WidgetTester tester) async {
    SlateExportRequest? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await SlateExportDialog.show(
                  context,
                  documentType: DocumentType.mindmap,
                  documentTitle: '课程大纲',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('PNG 图片'), findsOneWidget);
    expect(find.text('SimpleMindMap (.smm)'), findsOneWidget);
    expect(find.text('SVG 矢量图'), findsNothing);

    await tester.tap(find.text('标准'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();

    expect(result!.format, SlateExportFormat.png);
    expect(result!.quality, SlatePngQuality.standard);
    expect(result!.quality.pixelRatio, 1.0);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SimpleMindMap (.smm)'));
    await tester.pumpAndSettle();

    expect(find.text('清晰度'), findsNothing);

    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();

    expect(result!.format, SlateExportFormat.simpleMindMap);
  });
}

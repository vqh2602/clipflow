import 'dart:async';
import 'dart:typed_data';

import 'package:clipflow/core/ui/image_annotation_editor.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  Uint8List sourceImage() {
    final image = img.Image(width: 120, height: 80);
    img.fill(image, color: img.ColorRgb8(245, 245, 245));
    return Uint8List.fromList(img.encodePng(image));
  }

  testWidgets('image editor exposes all requested editing tools', (
    tester,
  ) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 800,
          height: 500,
          child: ImageAnnotationEditor(
            imageBytes: sourceImage(),
            pixelWidth: 120,
            pixelHeight: 80,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('image-editor-toolbar')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-tool-select')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-tool-pen')), findsOneWidget);
    expect(
      find.byKey(const Key('image-editor-tool-highlight')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('image-editor-tool-number')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-tool-text')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-tool-blur')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-shapes')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-color')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-zoom-in')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-zoom-out')), findsOneWidget);
    expect(find.byKey(const Key('image-editor-delete')), findsOneWidget);
  });

  testWidgets('drawing can be undone, redone, and exported', (tester) async {
    final key = GlobalKey<ImageAnnotationEditorState>();
    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 800,
          height: 500,
          child: ImageAnnotationEditor(
            key: key,
            imageBytes: sourceImage(),
            pixelWidth: 120,
            pixelHeight: 80,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('image-editor-tool-pen')));
    await tester.pump();
    final canvas = find.byKey(const Key('image-editor-canvas'));
    final rect = tester.getRect(canvas);
    await tester.dragFrom(
      rect.topLeft + const Offset(30, 30),
      const Offset(80, 30),
    );
    await tester.pump();

    expect(key.currentState!.hasAnnotations, isTrue);
    await tester.tap(find.byKey(const Key('image-editor-undo')));
    await tester.pump();
    expect(key.currentState!.hasAnnotations, isFalse);
    await tester.tap(find.byKey(const Key('image-editor-redo')));
    await tester.pump();
    expect(key.currentState!.hasAnnotations, isTrue);

    final bytes = await tester.runAsync(key.currentState!.exportPng);
    expect(bytes, isNotNull);
    final exported = img.decodePng(bytes!);
    expect(exported, isNotNull);
    expect(exported!.width, 120);
    expect(exported.height, 80);
  });

  testWidgets(
    'highlight stays on the image after rotation and is baked into PNG',
    (tester) async {
      final key = GlobalKey<ImageAnnotationEditorState>();
      final bytes = sourceImage();
      Future<void> showEditor(int turns) async {
        await tester.pumpWidget(
          CupertinoApp(
            home: ImageAnnotationEditor(
              key: key,
              imageBytes: bytes,
              pixelWidth: 120,
              pixelHeight: 80,
              quarterTurns: turns,
            ),
          ),
        );
        final image = tester.widget<Image>(find.byType(Image));
        await tester.runAsync(() async {
          final stream = image.image.resolve(ImageConfiguration.empty);
          final loaded = Completer<void>();
          final listener = ImageStreamListener((_, _) => loaded.complete());
          stream.addListener(listener);
          await loaded.future;
          stream.removeListener(listener);
        });
        await tester.pumpAndSettle();
      }

      await showEditor(0);
      await tester.tap(find.byKey(const Key('image-editor-tool-highlight')));
      await tester.pump();
      final bounds = tester.getRect(
        find.byKey(const Key('image-editor-canvas')),
      );
      await tester.dragFrom(
        bounds.topLeft + Offset(bounds.width * 0.2, bounds.height * 0.25),
        Offset(bounds.width * 0.35, 0),
      );
      await tester.pump();

      await showEditor(1);
      expect(key.currentState!.hasAnnotations, isTrue);
      final png = await tester.runAsync(key.currentState!.exportPng);
      final exported = img.decodePng(png!)!;
      expect((exported.width, exported.height), (80, 120));
      final marked = exported.getPixel(60, 40);
      final untouched = exported.getPixel(15, 40);
      expect(marked.r, greaterThan(marked.g + 35));
      expect(marked.g, greaterThan(90));
      expect(marked.a, 255);
      expect(untouched.r, untouched.g);
      expect(untouched.r, greaterThan(230));
    },
  );

  testWidgets('text annotations can be added and undone', (tester) async {
    final key = GlobalKey<ImageAnnotationEditorState>();
    await tester.pumpWidget(
      CupertinoApp(
        home: ImageAnnotationEditor(
          key: key,
          imageBytes: sourceImage(),
          pixelWidth: 120,
          pixelHeight: 80,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('image-editor-tool-text')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('image-editor-canvas')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('image-editor-text-field')),
      'Ghi chú',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(key.currentState!.hasAnnotations, isTrue);
    await tester.tap(find.byKey(const Key('image-editor-undo')));
    await tester.pumpAndSettle();
    expect(key.currentState!.hasAnnotations, isFalse);
  });

  testWidgets('added annotations can be selected, moved, and deleted', (
    tester,
  ) async {
    final key = GlobalKey<ImageAnnotationEditorState>();
    await tester.pumpWidget(
      CupertinoApp(
        home: SizedBox(
          width: 800,
          height: 500,
          child: ImageAnnotationEditor(
            key: key,
            imageBytes: sourceImage(),
            pixelWidth: 120,
            pixelHeight: 80,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('image-editor-tool-number')));
    await tester.pump();
    final canvas = find.byKey(const Key('image-editor-canvas'));
    final canvasRect = tester.getRect(canvas);
    final start = canvasRect.center;
    await tester.tapAt(start);
    await tester.pump();
    expect(key.currentState!.hasAnnotations, isTrue);

    await tester.tap(find.byKey(const Key('image-editor-tool-select')));
    await tester.tapAt(start);
    await tester.pump();
    final selection = find.byKey(const Key('image-editor-selection'));
    expect(selection, findsOneWidget);
    final before = tester.getCenter(selection);

    await tester.dragFrom(start, const Offset(70, 35));
    await tester.pump();
    final after = tester.getCenter(selection);
    expect(after.dx, greaterThan(before.dx + 50));
    expect(after.dy, greaterThan(before.dy + 20));

    await tester.tap(find.byKey(const Key('image-editor-delete')));
    await tester.pump();
    expect(key.currentState!.hasAnnotations, isFalse);
    expect(selection, findsNothing);
  });
}

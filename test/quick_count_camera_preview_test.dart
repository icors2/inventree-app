import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:inventree/inventree/quick_count_camera_preview.dart";

void main() {
  group("quickCountCameraPreviewDisplayAspectRatio", () {
    test("matches camera package portrait vs landscape", () {
      const double sensorAspect = 4 / 3;

      expect(
        quickCountCameraPreviewDisplayAspectRatio(
          controllerAspectRatio: sensorAspect,
          isLandscapeOrientation: true,
        ),
        sensorAspect,
      );
      expect(
        quickCountCameraPreviewDisplayAspectRatio(
          controllerAspectRatio: sensorAspect,
          isLandscapeOrientation: false,
        ),
        3 / 4,
      );
    });
  });

  group("live preview layout (no double AspectRatio)", () {
    testWidgets("portrait display ratio sizes height from width", (
      WidgetTester tester,
    ) async {
      const double sensorAspect = 4 / 3;
      final double portraitDisplayAspect =
          quickCountCameraPreviewDisplayAspectRatio(
            controllerAspectRatio: sensorAspect,
            isLandscapeOrientation: false,
          );

      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                AspectRatio(
                  aspectRatio: portraitDisplayAspect,
                  child: const ColoredBox(color: Color(0xff112233)),
                ),
              ],
            ),
          ),
        ),
      );

      final Size box = tester.getSize(find.byType(AspectRatio));
      expect(box.width, 400);
      expect(box.height, closeTo(400 / portraitDisplayAspect, 0.01));
      expect(box.height, greaterThan(box.width));
    });

    testWidgets("max height constraint scales down without changing ratio", (
      WidgetTester tester,
    ) async {
      const double sensorAspect = 4 / 3;
      final double portraitDisplayAspect =
          quickCountCameraPreviewDisplayAspectRatio(
            controllerAspectRatio: sensorAspect,
            isLandscapeOrientation: false,
          );

      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const double maxPreviewHeight = 280;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 360,
                  maxHeight: maxPreviewHeight,
                ),
                child: AspectRatio(
                  aspectRatio: portraitDisplayAspect,
                  child: const ColoredBox(color: Color(0xff445566)),
                ),
              ),
            ),
          ),
        ),
      );

      final Size box = tester.getSize(find.byType(AspectRatio));
      expect(box.height, lessThanOrEqualTo(maxPreviewHeight + 0.01));
      expect(box.width / box.height, closeTo(portraitDisplayAspect, 0.02));
    });
  });
}

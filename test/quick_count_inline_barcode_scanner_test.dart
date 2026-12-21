import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:inventree/inventree/app_route_observer.dart";
import "package:inventree/widget/stock/quick_count_inline_barcode_scanner.dart";
import "package:mobile_scanner/mobile_scanner.dart";

void main() {
  setUp(() {
    quickCountInlineBarcodeScannerSkipHardwareInit = false;
    quickCountInlineScannerControllerFactory = null;
  });

  tearDown(() {
    quickCountInlineBarcodeScannerSkipHardwareInit = true;
    quickCountInlineScannerControllerFactory = null;
  });

  testWidgets(
    "mounts scanner preview without calling start before attachment",
    (WidgetTester tester) async {
      final List<String> lifecycle = <String>[];
      late MobileScannerController injected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuickCountInlineBarcodeScannerPanel(
              active: true,
              busy: false,
              onScanResult: (_) async {},
              onOpenFullScreen: () {},
              mobileScannerBuilder:
                  (
                    context, {
                    required controller,
                    required scanWindow,
                    required onDetect,
                    required errorBuilder,
                    placeholderBuilder,
                  }) {
                    injected = controller;
                    lifecycle.add("builder");
                    if (controller.value.isRunning) {
                      lifecycle.add("running_before_build");
                    }
                    return const SizedBox(key: Key("inline_scanner_preview"));
                  },
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.byKey(const Key("inline_scanner_preview")), findsOneWidget);
      expect(lifecycle, contains("builder"));
      expect(lifecycle, isNot(contains("running_before_build")));
      expect(injected.value.isRunning, isFalse);

      await injected.dispose();
    },
  );

  testWidgets("pauses detection on route overlay and resumes after pop", (
    WidgetTester tester,
  ) async {
    final List<String> events = <String>[];

    quickCountInlineScannerControllerFactory = () {
      return _EventLoggingMobileScannerController(eventLog: events);
    };

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [inventreeRouteObserver],
        home: Scaffold(
          body: Column(
            children: [
              QuickCountInlineBarcodeScannerPanel(
                active: true,
                busy: false,
                onScanResult: (_) async {},
                onOpenFullScreen: () {},
                mobileScannerBuilder:
                    (
                      context, {
                      required controller,
                      required scanWindow,
                      required onDetect,
                      required errorBuilder,
                      placeholderBuilder,
                    }) => const SizedBox(height: 120),
              ),
              Builder(
                builder: (context) => FilledButton(
                  onPressed: () => Navigator.of(context).pushNamed("/overlay"),
                  child: const Text("OPEN_OVERLAY"),
                ),
              ),
            ],
          ),
        ),
        routes: {"/overlay": (context) => const _OverlayPage()},
      ),
    );

    await tester.pumpAndSettle();

    await tester.tap(find.text("OPEN_OVERLAY"));
    await tester.pumpAndSettle();
    expect(events, contains("stop"));

    await tester.tap(find.text("CLOSE"));
    await tester.pumpAndSettle();
    expect(events, contains("start"));
  });

  testWidgets("error builder retry recreates scanner controller", (
    WidgetTester tester,
  ) async {
    int buildCount = 0;
    final List<MobileScannerController> controllers =
        <MobileScannerController>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuickCountInlineBarcodeScannerPanel(
            active: true,
            busy: false,
            onScanResult: (_) async {},
            onOpenFullScreen: () {},
            mobileScannerBuilder:
                (
                  context, {
                  required controller,
                  required scanWindow,
                  required onDetect,
                  required errorBuilder,
                  placeholderBuilder,
                }) {
                  buildCount++;
                  controllers.add(controller);
                  return errorBuilder(
                    context,
                    const MobileScannerException(
                      errorCode: MobileScannerErrorCode.genericError,
                      errorDetails: MobileScannerErrorDetails(
                        message: "test error",
                      ),
                    ),
                  );
                },
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(buildCount, 1);
    expect(controllers.length, 1);

    await tester.tap(find.text("Refresh"));
    await tester.pumpAndSettle();

    expect(buildCount, greaterThan(1));
    expect(controllers.length, greaterThan(1));
    expect(controllers.first, isNot(same(controllers.last)));

    for (final MobileScannerController c in controllers) {
      await c.dispose();
    }
  });
}

class _EventLoggingMobileScannerController extends MobileScannerController {
  _EventLoggingMobileScannerController({required this.eventLog})
    : super(
        autoZoom: false,
        detectionSpeed: DetectionSpeed.normal,
        detectionTimeoutMs: 500,
        returnImage: true,
      );

  final List<String> eventLog;

  @override
  Future<void> stop() async {
    eventLog.add("stop");
  }

  @override
  Future<void> start({
    CameraFacing? cameraDirection,
    CameraLensType? cameraLensType,
  }) async {
    eventLog.add("start");
  }
}

class _OverlayPage extends StatelessWidget {
  const _OverlayPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text("CLOSE"),
        ),
      ),
    );
  }
}

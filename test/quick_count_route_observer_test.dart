import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:inventree/inventree/app_route_observer.dart";

class _RecordingRouteAware extends RouteAware {
  _RecordingRouteAware(this.events);

  final List<String> events;

  @override
  void didPushNext() {
    events.add("didPushNext");
  }

  @override
  void didPopNext() {
    events.add("didPopNext");
  }
}

void main() {
  testWidgets("RouteObserver delivers didPushNext and didPopNext", (
    WidgetTester tester,
  ) async {
    final List<String> events = <String>[];
    final RouteObserver<ModalRoute<void>> observer = inventreeRouteObserver;
    late _RecordingRouteAware aware;

    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: const _RouteAwareHost(),
        routes: {"/overlay": (context) => const _OverlayPage()},
      ),
    );

    final BuildContext hostContext = tester.element(
      find.byType(_RouteAwareHost),
    );
    aware = _RecordingRouteAware(events);
    final PageRoute<void> homeRoute =
        ModalRoute.of(hostContext)! as PageRoute<void>;
    observer.subscribe(aware, homeRoute);

    await tester.tap(find.text("OPEN_OVERLAY"));
    await tester.pumpAndSettle();
    expect(events, ["didPushNext"]);

    await tester.tap(find.text("CLOSE"));
    await tester.pumpAndSettle();
    expect(events, ["didPushNext", "didPopNext"]);

    observer.unsubscribe(aware);
  });

  testWidgets(
    "PageRouteBuilder overlay triggers the same RouteObserver events",
    (WidgetTester tester) async {
      final List<String> events = <String>[];
      final RouteObserver<ModalRoute<void>> observer = inventreeRouteObserver;
      late _RecordingRouteAware aware;

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: const _RouteAwareHost(usePageRouteBuilder: true),
        ),
      );

      final BuildContext hostContext = tester.element(
        find.byType(_RouteAwareHost),
      );
      aware = _RecordingRouteAware(events);
      final PageRoute<void> homeRoute =
          ModalRoute.of(hostContext)! as PageRoute<void>;
      observer.subscribe(aware, homeRoute);

      await tester.tap(find.text("OPEN_OVERLAY"));
      await tester.pumpAndSettle();
      expect(events, ["didPushNext"]);

      await tester.tap(find.text("CLOSE"));
      await tester.pumpAndSettle();
      expect(events, ["didPushNext", "didPopNext"]);

      observer.unsubscribe(aware);
    },
  );
}

class _RouteAwareHost extends StatelessWidget {
  const _RouteAwareHost({this.usePageRouteBuilder = false});

  final bool usePageRouteBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () {
            if (usePageRouteBuilder) {
              Navigator.of(context).push(
                PageRouteBuilder(
                  opaque: false,
                  pageBuilder: (context, _, _) => const _OverlayPage(),
                ),
              );
            } else {
              Navigator.of(context).pushNamed("/overlay");
            }
          },
          child: const Text("OPEN_OVERLAY"),
        ),
      ),
    );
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

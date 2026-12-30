// Frame timings for a fixed amount of scrolling, so two builds can be compared
// even when one is much faster than the other:
//   flutter drive --driver=test_driver/perf_driver.dart \
//     --target=integration_test/bench_test.dart -d linux --profile
//
// The gallery's own perf_test flings the list and settles, so a faster build
// scrolls further in the same time and does more work per frame. This walks
// the list a fixed distance a frame for a fixed number of frames instead:
// every frame of every run moves the content the same distance.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glisse_example/main.dart' as app;
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('fixed scrolling', (tester) async {
    // A fixed view, so the size of the window the app happens to open in (a
    // tiling compositor resizes it freely) doesn't change what is drawn.
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.main();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final list = find.byWidgetPredicate((w) => w is ListView && w.controller != null).first;
    final controller = (tester.widget(list) as ListView).controller!;
    final max = controller.position.maxScrollExtent;
    const frames = 300;

    await binding.watchPerformance(() async {
      // Down the page and back up again, the same distance every run.
      for (var i = 0; i < frames ~/ 2; i++) {
        controller.jumpTo((i * 24.0).clamp(0.0, max));
        await tester.pump(const Duration(milliseconds: 16));
      }
      for (var i = frames ~/ 2; i >= 0; i--) {
        controller.jumpTo((i * 24.0).clamp(0.0, max));
        await tester.pump(const Duration(milliseconds: 16));
      }
    }, reportKey: 'scrolling');
    // ignore: avoid_print
    print('PERF ${binding.reportData}');
  });
}

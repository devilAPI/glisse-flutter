// Covers the web fallback branches: with the shader unusable and picture
// recording unavailable — as on a browser without WebGL, or one that blocks
// reading canvases back — every widget must still build, lay out, paint and
// take a press without throwing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glisse_flutter/glisse_flutter.dart';

import 'helpers.dart';

List<Widget> gallery() => [
  const Glass(width: 120, height: 60, child: Text('Glass')),
  GlassButton(onPressed: () {}, child: const Text('Button')),
  GlassSwitch(value: true, onChanged: (_) {}, semanticLabel: 'Wi-Fi'),
  SizedBox(width: 200, child: GlassSlider(value: 0.4, onChanged: (_) {}, semanticLabel: 'Volume')),
  GlassSegmentedControl<int>(
    segments: const [GlassSegment(value: 0, label: 'A'), GlassSegment(value: 1, label: 'B')],
    value: 0,
    onChanged: (_) {},
  ),
  const SizedBox(width: 220, child: GlassSearchField()),
  GlassCheckbox(value: null, tristate: true, onChanged: (_) {}, semanticLabel: 'All'),
  GlassChip(label: const Text('Chip'), selected: true, onSelected: (_) {}, onDeleted: () {}),
  const SizedBox(width: 160, child: GlassProgressBar(value: 0.3)),
  const GlassActivityIndicator(),
  const GlassBadge(label: '3', child: Icon(Icons.mail)),
  SizedBox(
    width: 240,
    child: GlassRangeSlider(values: const GlassRange(0.2, 0.7), onChanged: (_) {}, semanticLabel: 'Price'),
  ),
  GlassKnob(value: 0.6, onChanged: (_) {}, semanticLabel: 'Gain'),
  GlassRating(value: 3.5, allowHalf: true, onChanged: (_) {}),
  const GlassPinField(length: 4),
  const GlassAvatar(initials: 'Ada'),
  GlassDock(
    items: [GlassDockItem(icon: const Icon(Icons.public), label: 'Web', onPressed: () {})],
  ),
  const GlassTooltip(message: 'Tip', child: Text('Hover me')),
];

void main() {
  tearDown(() {
    GlassShaders.debugUsableOverride = null;
    GlassShaders.debugCanRecordImagesOverride = null;
  });

  for (final dark in [false, true]) {
    testWidgets('frosts without the shader or image recording (${dark ? 'dark' : 'light'})', (tester) async {
      await setUpGlass(tester, size: const Size(900, 1400), ratio: 1);
      GlassShaders.debugUsableOverride = false;
      GlassShaders.debugCanRecordImagesOverride = false;
      final widgets = gallery();
      await tester.pumpWidget(
        scene(
          dark: dark,
          GlassTheme(
            data: dark ? GlassThemeData.dark() : GlassThemeData.light(),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: SingleChildScrollView(child: Wrap(spacing: 12, runSpacing: 12, children: widgets)),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(tester.takeException(), isNull);
      // Press and release in the middle of each, as a finger would.
      for (var i = 0; i < widgets.length; i++) {
        final finder = find.byWidget(widgets[i]);
        if (finder.evaluate().isEmpty) continue;
        final gesture = await tester.startGesture(tester.getCenter(finder));
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.moveBy(const Offset(6, 0));
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 50));
      }
      await settle(tester);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  }
}

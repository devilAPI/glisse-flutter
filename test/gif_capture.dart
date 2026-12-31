// Captures animation frames for README GIFs.
//
// Usage:
//   flutter test test/gif_capture.dart
//   ffmpeg -y -i gif_frames/<name>/%03d.png -vf "fps=20,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse" doc/<name>.gif
//
// Then add the GIFs to README.md as described below.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glisse_flutter/glisse_flutter.dart';

import 'helpers.dart';

// Capture the closest RepaintBoundary of an element as PNG bytes.
Future<Uint8List?> _capturePng(WidgetTester tester, Element element) async {
  return tester.binding.runAsync(() async {
    RenderObject renderObject = element.renderObject!;
    while (!renderObject.isRepaintBoundary) {
      renderObject = renderObject.parent!;
    }
    final OffsetLayer layer = renderObject.debugLayer! as OffsetLayer;
    final image = await layer.toImage(renderObject.paintBounds);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
}

Future<void> _save(WidgetTester tester, Finder finder, String dir, int i) async {
  final d = Directory(dir);
  await d.create(recursive: true);
  final elements = finder.evaluate();
  if (elements.isEmpty) return;
  final bytes = await _capturePng(tester, elements.single);
  if (bytes != null) {
    await File('$dir/${i.toString().padLeft(3, '0')}.png').writeAsBytes(bytes);
  }
}

Future<void> _pumpAndSave(WidgetTester tester, Finder finder, String dir, int i) async {
  await tester.pump(const Duration(milliseconds: 16));
  await _save(tester, finder, dir, i);
}

/// A button whose pressed state can be toggled externally.
class _PressableButton extends StatefulWidget {
  const _PressableButton({required this.pressed});
  final bool pressed;
  @override
  State<_PressableButton> createState() => _PressableButtonState();
}

class _PressableButtonState extends State<_PressableButton> {
  @override
  Widget build(BuildContext context) {
    return GlassButton(onPressed: widget.pressed ? null : () {}, child: const Text('Press'));
  }
}

/// A switch whose value can be set externally.
class _ExternalSwitch extends StatefulWidget {
  const _ExternalSwitch({required this.value});
  final bool value;
  @override
  State<_ExternalSwitch> createState() => _ExternalSwitchState();
}

class _ExternalSwitchState extends State<_ExternalSwitch> {
  @override
  Widget build(BuildContext context) => GlassSwitch(value: widget.value, onChanged: (_) {});
}

/// A slider whose value can be set externally.
class _ExternalSlider extends StatefulWidget {
  const _ExternalSlider({required this.value});
  final double value;
  @override
  State<_ExternalSlider> createState() => _ExternalSliderState();
}

class _ExternalSliderState extends State<_ExternalSlider> {
  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 300, child: GlassSlider(value: widget.value, onChanged: (_) {}));
}

/// A tab bar whose value can be set externally.
class _ExternalTabBar extends StatefulWidget {
  const _ExternalTabBar({required this.value});
  final int value;
  @override
  State<_ExternalTabBar> createState() => _ExternalTabBarState();
}

class _ExternalTabBarState extends State<_ExternalTabBar> {
  @override
  Widget build(BuildContext context) => GlassTabBar<int>(
    items: const [
      GlassSegment(value: 0, label: 'One'),
      GlassSegment(value: 1, label: 'Two'),
      GlassSegment(value: 2, label: 'Three'),
    ],
    value: widget.value,
    onChanged: (_) {},
  );
}

/// A glass pane with a magnifier at an offset.
class _MagnifierAt extends StatelessWidget {
  const _MagnifierAt({required this.dx, required this.dy});
  final double dx, dy;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Glass(width: 400, height: 300, child: Center(child: Text('Magnify me'))),
      Positioned(left: dx, top: dy, child: const GlassMagnifier(size: 120, magnification: 2)),
    ],
  );
}

void main() {
  testWidgets('glass button press & spring-back', (tester) async {
    await setUpGlass(tester, size: const Size(400, 300), ratio: 2);
    bool pressed = false;
    await tester.pumpWidget(scene(_PressableButton(pressed: pressed), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    await _save(tester, find.byType(GlassButton), 'gif_frames/button_press', 0);
    // Press down
    pressed = true;
    await tester.pumpWidget(scene(_PressableButton(pressed: pressed), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    await _save(tester, find.byType(GlassButton), 'gif_frames/button_press', 1);
    await _pumpAndSave(tester, find.byType(GlassButton), 'gif_frames/button_press', 2);
    await _pumpAndSave(tester, find.byType(GlassButton), 'gif_frames/button_press', 3);
    await _pumpAndSave(tester, find.byType(GlassButton), 'gif_frames/button_press', 4);
    // Release and spring back
    pressed = false;
    await tester.pumpWidget(scene(_PressableButton(pressed: pressed), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    await _save(tester, find.byType(GlassButton), 'gif_frames/button_press', 5);
    for (var i = 6; i < 30; i++) {
      await _pumpAndSave(tester, find.byType(GlassButton), 'gif_frames/button_press', i);
    }
  });

  testWidgets('glass switch toggle off->on', (tester) async {
    await setUpGlass(tester, size: const Size(400, 300), ratio: 2);
    bool value = false;
    await tester.pumpWidget(scene(_ExternalSwitch(value: value), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 8; i++) {
      await _pumpAndSave(tester, find.byType(GlassSwitch), 'gif_frames/switch_toggle', i);
    }
    value = true;
    await tester.pumpWidget(scene(_ExternalSwitch(value: value), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 8; i < 32; i++) {
      await _pumpAndSave(tester, find.byType(GlassSwitch), 'gif_frames/switch_toggle', i);
    }
  });

  testWidgets('glass slider drag with lens', (tester) async {
    await setUpGlass(tester, size: const Size(500, 300), ratio: 2);
    double value = 0.3;
    await tester.pumpWidget(scene(_ExternalSlider(value: value), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 6; i++) {
      await _pumpAndSave(tester, find.byType(GlassSlider), 'gif_frames/slider_drag', i);
    }
    // Drag from 0.3 to 0.9
    for (var i = 0; i < 18; i++) {
      value = 0.3 + (0.6 * (i + 1) / 18);
      await tester.pumpWidget(scene(_ExternalSlider(value: value), dark: true));
      await tester.pump(const Duration(milliseconds: 16));
      await _save(tester, find.byType(GlassSlider), 'gif_frames/slider_drag', i + 6);
    }
    // Spring back
    value = 0.9;
    await tester.pumpWidget(scene(_ExternalSlider(value: value), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 12; i++) {
      value = 0.9 * (1 - (i + 1) / 12.0);
      await tester.pumpWidget(scene(_ExternalSlider(value: value), dark: true));
      await tester.pump(const Duration(milliseconds: 16));
      await _save(tester, find.byType(GlassSlider), 'gif_frames/slider_drag', i + 24);
    }
  });

  testWidgets('glass tab bar segment switch', (tester) async {
    await setUpGlass(tester, size: const Size(500, 300), ratio: 2);
    int value = 0;
    await tester.pumpWidget(scene(_ExternalTabBar(value: value), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 8; i++) {
      await _pumpAndSave(tester, find.byType(GlassTabBar), 'gif_frames/tab_switch', i);
    }
    value = 1;
    await tester.pumpWidget(scene(_ExternalTabBar(value: value), dark: true));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 8; i < 32; i++) {
      await _pumpAndSave(tester, find.byType(GlassTabBar), 'gif_frames/tab_switch', i);
    }
  });

  testWidgets('glass magnifier moving over glass', (tester) async {
    await setUpGlass(tester, size: const Size(500, 400), ratio: 2);
    var dx = 40.0, dy = 40.0;
    for (var i = 0; i < 30; i++) {
      await tester.pumpWidget(scene(_MagnifierAt(dx: dx, dy: dy), dark: true));
      await tester.pump(const Duration(milliseconds: 16));
      final d = Directory('gif_frames/magnifier_move');
      await d.create(recursive: true);
      final elements = find.byType(GlassMagnifier).evaluate();
      if (elements.isNotEmpty) {
        final bytes = await _capturePng(tester, elements.single);
        if (bytes != null) {
          await File('${d.path}/${i.toString().padLeft(3, '0')}.png').writeAsBytes(bytes);
        }
      }
      dx += 10;
      dy += 6;
    }
  });
}

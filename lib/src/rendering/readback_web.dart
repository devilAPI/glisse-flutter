import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external _Canvas createElement(String tag);
}

extension type _Canvas._(JSObject _) implements JSObject {
  external set width(int value);
  external set height(int value);
  external _Context2D? getContext(String id);
  @JS('getContext')
  external _WebGL? getWebGL(String id);
}

extension type _WebGL._(JSObject _) implements JSObject {
  external _LoseContext? getExtension(String name);
}

extension type _LoseContext._(JSObject _) implements JSObject {
  external void loseContext();
}

extension type _Context2D._(JSObject _) implements JSObject {
  external set fillStyle(JSString value);
  external void fillRect(num x, num y, num width, num height);
  external _ImageData getImageData(num x, num y, num width, num height);
}

extension type _ImageData._(JSObject _) implements JSObject {
  external JSUint8ClampedArray get data;
}

/// Draws a 4x4 block of red on a canvas of its own and reads it back. A
/// browser that blocks reading canvases back (to resist fingerprinting)
/// hands back blank or random pixels instead; one that only adds noise, as
/// Brave does, still reads as red. Most of the block must be red, so one
/// odd pixel out of sixteen doesn't hide a browser that can read.
bool canReadPixelsBack() {
  try {
    final canvas =
        _document.createElement('canvas')
          ..width = 4
          ..height = 4;
    final context = canvas.getContext('2d');
    if (context == null) return false;
    context
      ..fillStyle = 'rgb(255, 0, 0)'.toJS
      ..fillRect(0, 0, 4, 4);
    final pixels = context.getImageData(0, 0, 4, 4).data.toDart;
    var red = 0;
    for (var i = 0; i + 3 < pixels.length; i += 4) {
      if (pixels[i] > 200 && pixels[i + 1] < 60 && pixels[i + 2] < 60 && pixels[i + 3] > 200) red++;
    }
    return red * 2 > pixels.length ~/ 4;
  } catch (_) {
    return false;
  }
}

/// Whether a WebGL context can be made, as Flutter's renderer needs to draw
/// on the GPU. The test context is let go at once, as browsers allow few.
bool hasGpu() {
  try {
    final canvas = _document.createElement('canvas');
    final gl = canvas.getWebGL('webgl2') ?? canvas.getWebGL('webgl');
    if (gl == null) return false;
    gl.getExtension('WEBGL_lose_context')?.loseContext();
    return true;
  } catch (_) {
    return false;
  }
}

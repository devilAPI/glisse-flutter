import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../foundation/theme.dart';
import 'lens.dart' show GlassShaders;

/// Content that glass above it refracts, on every platform.
///
/// Glass can bend only what it can read. Impeller (iOS, Android, macOS) lets
/// glass read the live backdrop behind it; elsewhere (Skia, the web, Linux and
/// Windows) a [GlassBackdrop] keeps a copy of its [background] for the glass
/// in its [child] to bend, as Glisse's `data-glisse-backdrop` marks content
/// for its glass to bend in every browser. The copy is taken again whenever
/// the background paints anything new, so it may move, scroll and animate.
///
/// ```dart
/// GlassBackdrop(
///   background: Image.asset('wallpaper.jpg', fit: BoxFit.cover),
///   child: Center(child: GlassButton(child: Text('Continue'), onPressed: () {})),
/// )
/// ```
class GlassBackdrop extends StatefulWidget {
  /// Lays [background] under [child] and keeps a copy of it for glass to bend.
  const GlassBackdrop({super.key, required this.background, required this.child, this.pixelRatio, this.enabled = true});

  /// What the glass in [child] bends: laid out to fill this widget, behind [child].
  final Widget background;

  /// The glass, and anything else over the background.
  ///
  /// The backdrop takes this child's size, so give it one that fills the
  /// space (a [Stack] of positioned children, a [Center], a
  /// `SizedBox.expand()`), or the background shrinks with it.
  final Widget child;

  /// The copy's resolution, in device pixels per logical pixel. Defaults to
  /// the display's, at most 3. Lower is cheaper and blurrier.
  final double? pixelRatio;

  /// Whether to copy the background at all. Off, glass frosts the live
  /// backdrop where it can and paints its rim.
  final bool enabled;

  /// The nearest backdrop's controller, if any.
  static GlassBackdropController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassBackdropScope>()?.controller;

  /// Gives the glass in [child] a backdrop found elsewhere, as for an overlay
  /// laid out outside the [GlassBackdrop] it floats over.
  static Widget inherit({required GlassBackdropController? controller, required Widget child}) =>
      _GlassBackdropScope(controller: controller, child: child);

  @override
  State<GlassBackdrop> createState() => _GlassBackdropState();
}

class _GlassBackdropState extends State<GlassBackdrop> {
  final GlassBackdropController _controller = GlassBackdropController._();

  @override
  void dispose() {
    _controller._dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The copy's resolution follows the theme's quality: glass frosts it,
    // so fewer pixels than the display's are rarely seen, and every pixel is
    // copied each time it changes. On the web each is also read back from the
    // GPU, which stalls the page (in Firefox, about half a microsecond a
    // pixel), so below high quality the web copies at half the display's.
    final display = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final quality = GlassTheme.of(context).effectiveQuality;
    final ratio =
        widget.pixelRatio ??
        (kIsWeb
            ? (quality == GlassQuality.high ? display.clamp(1.0, 2.0) : (display * 0.5).clamp(0.5, 1.0))
            : display.clamp(1.0, switch (quality) {
              GlassQuality.low => 1.0,
              GlassQuality.medium => 2.0,
              GlassQuality.high || GlassQuality.auto => 3.0,
            }));
    _controller._enabled = widget.enabled;
    return _GlassBackdropScope(
      controller: widget.enabled ? _controller : null,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: _CaptureBoundary(
              controller: _controller,
              pixelRatio: ratio,
              enabled: widget.enabled,
              // Glass in the background reads whatever is behind this
              // backdrop, never its own copy, which it is part of.
              child: _GlassBackdropScope(controller: GlassBackdrop.maybeOf(context), child: widget.background),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _GlassBackdropScope extends InheritedWidget {
  const _GlassBackdropScope({required this.controller, required super.child});

  final GlassBackdropController? controller;

  @override
  bool updateShouldNotify(_GlassBackdropScope oldWidget) => controller != oldWidget.controller;
}

/// The copy of a [GlassBackdrop]'s background, for the glass over it.
class GlassBackdropController extends ChangeNotifier {
  GlassBackdropController._();

  ui.Image? _image;
  double _ratio = 1;
  // Frosted versions of the copy, by the copy and its blur in quarter logical
  // px. Keyed by the copy too, so a backdrop copied in several parts frosts
  // each part rather than only the first.
  // Least recently used first: a hit moves its entry to the end, and an
  // overflow takes the first. A plain map would evict by insertion order and
  // throw away the frost a paint is about to ask for again.
  final Map<(ui.Image, int), ui.Image> _frosted = <(ui.Image, int), ui.Image>{};
  // Frosts that cost more than a frame, and whether that has happened often
  // enough to stop trying: see [frosted].
  int _dearFrosts = 0;
  // How long frosting the latest copy took, which counts towards its cost.
  Duration _frostCost = Duration.zero;
  RenderGlassCapture? _render;
  bool _enabled = true;
  int _users = 0;
  bool _disposed = false;

  // Where the copy lies in the background's box, when it covers only part.
  Rect? _imageRect;
  // On the web, the parts copied, each where its glass reads, so glass in
  // opposite corners copies two small parts rather than the page between.
  // The first is [_image]; the rest are only read through [pieceFor].
  List<(Rect, ui.Image)> _pieces = const [];
  // What each glass reading the copy reads, in the background's box, by glass.
  final Map<Object, Rect? Function()> _readers = {};
  // Glass reading the copy that doesn't say where: the copy stays whole.
  int _unplaced = 0;

  /// Whether a copy covers only what its glass reads rather than the whole
  /// background; null leaves it to the platform.
  @visibleForTesting
  static bool? debugCopyRegionsOverride;

  // On the web every copy is read back from the GPU, so the copy's cost
  // grows with its size, and the backdrop rests four times as long as a
  // copy took before the next. A whole page copied for one small lens kept
  // that lens on a copy seconds old, still showing what used to be under it
  // after a scroll. There a copy covers only what its glass reads.
  static bool get _copyRegions => debugCopyRegionsOverride ?? kIsWeb;

  /// The latest copy, covering [imageRect] of the background's box.
  ui.Image? get image => _enabled && !_disposed ? _image : null;

  /// Where [image] lies in the background's box, in logical px: the whole
  /// box, or on the web only what the glass over it reads.
  Rect get imageRect {
    final rect = _imageRect;
    if (rect != null) return rect;
    final box = _render;
    return box != null && box.hasSize ? Offset.zero & box.size : Rect.zero;
  }

  /// The copy and where it lies in the background's box, for glass that
  /// [reads] that rect: the part copied for it where the copy is in parts.
  (ui.Image, Rect)? pieceFor(Rect reads) {
    final image = this.image;
    if (image == null) return null;
    if (_pieces.length < 2) return (image, imageRect);
    (Rect, ui.Image)? best;
    var bestArea = -1.0;
    for (final piece in _pieces) {
      if (piece.$1.expandToInclude(reads) == piece.$1) return (piece.$2, piece.$1);
      final overlap = piece.$1.intersect(reads);
      final area = overlap.isEmpty ? 0.0 : overlap.width * overlap.height;
      if (area > bestArea) {
        bestArea = area;
        best = piece;
      }
    }
    return (best!.$2, best.$1);
  }

  /// Whether the backdrop that made this is still around. Overlays can
  /// outlive the page whose backdrop they carry.
  bool get isActive => !_disposed;

  /// The background's render box, for mapping glass into it.
  RenderBox? get renderBox => _render;

  /// [of] — the copy, or the part of it that glass reads — blurred by [sigma]
  /// logical px, made once per copy and shared by every glass that frosts by
  /// that much. Glass samples it once per pixel rather than blurring the copy
  /// itself, which costs it 7 to 23 taps.
  ///
  /// The web pays for this in a readback, which some browsers make dear: one
  /// copy is still worth it, but a background that repaints every frame earns
  /// a new copy each frame and would pay it every frame. After two frosts that
  /// each cost more than a frame, glass there goes back to blurring the copy
  /// itself, which is what it did before this was worth trying.
  ui.Image? frosted(double sigma, {ui.Image? of}) {
    final image = of ?? this.image;
    if (image == null || sigma < 0.25) return image;
    final key = (image, (sigma * 4).round());
    final hit = _frosted.remove(key);
    if (hit != null) return _frosted[key] = hit;
    if (_frostTooDear) return image;
    // One out, not all: the key holds the copy as well as the blur, so a
    // backdrop in several parts, each frosted at a few strengths, fills the
    // cache quickly. Clearing it whole would re-frost every part on every
    // paint — a readback each, on the web — which is the cost this exists to
    // avoid.
    if (_frosted.length >= 12) {
      final stale = _frosted.keys.first;
      _frosted.remove(stale)?.dispose();
    }
    final watch = Stopwatch()..start();
    final deviation = key.$2 / 4 * _ratio;
    final width = image.width;
    final height = image.height;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(
      image,
      Offset.zero,
      Paint()
        ..filterQuality = FilterQuality.low
        ..imageFilter = ui.ImageFilter.blur(sigmaX: deviation, sigmaY: deviation, tileMode: TileMode.clamp),
    );
    final picture = recorder.endRecording();
    final frosted = picture.toImageSync(width, height);
    picture.dispose();
    final cost = watch.elapsed;
    _frostCost += cost;
    if (kIsWeb) {
      if (cost > const Duration(milliseconds: 8)) {
        if (++_dearFrosts >= 2) _frostTooDear = true;
      } else {
        // A cheap one means the last was a spike, not a slow browser.
        _dearFrosts = 0;
      }
    }
    return _frosted[key] = frosted;
  }

  bool _frostTooDear = false;

  void _clearFrosted() {
    for (final image in _frosted.values) {
      image.dispose();
    }
    _frosted.clear();
  }

  /// Glass reading the copy registers, so no copy is taken while none is.
  ///
  /// Glass that gives a [reader] (itself) and what it [reads] (in the
  /// background's box, null when it can't tell) lets the copy cover only
  /// that, where copies are dear.
  void addUser({Object? reader, Rect? Function()? reads}) {
    // A reader added twice would count twice while holding one entry.
    if (reader != null && _readers.containsKey(reader)) {
      if (reads != null) _readers[reader] = reads;
      return;
    }
    _users++;
    if (reader != null && reads != null) {
      _readers[reader] = reads;
    } else {
      _unplaced++;
    }
    if (_users == 1) _render?._requestCapture();
  }

  /// Glass stops reading the copy, undoing one [addUser] with the same [reader].
  void removeUser({Object? reader}) {
    _users = (_users - 1).clamp(0, 1 << 30);
    if (reader == null || _readers.remove(reader) == null) _unplaced = math.max(0, _unplaced - 1);
  }

  /// Asks for a new copy if the latest doesn't cover [rect], in the
  /// background's box, as when glass moves off the part that was copied.
  void ensureCovers(Rect rect) {
    if (_imageRect == null || _image == null) return;
    final box = _render;
    final inBox = box != null && box.hasSize ? rect.intersect(Offset.zero & box.size) : rect;
    if (inBox.isEmpty) return;
    for (final piece in _pieces) {
      if (piece.$1.expandToInclude(inBox) == piece.$1) return;
    }
    _render?._requestCapture();
  }

  // The parts of [whole] to copy at [ratio]: what each glass reads, with
  // room to move, on whole device px, overlapping parts merged; null for all
  // of it.
  List<Rect>? _regionsToCopy(Rect whole, double ratio) {
    if (!_copyRegions || _unplaced > 0 || _readers.isEmpty) return null;
    final regions = <Rect>[];
    for (final reads in _readers.values) {
      final rect = reads();
      if (rect == null) return null;
      // Room for the glass to move a little before it needs another copy:
      // by its short side, so a bar across the page doesn't take it all.
      final room = (rect.shortestSide * 0.5).clamp(32.0, 128.0);
      final grown = rect.inflate(room).intersect(whole);
      if (grown.width <= 0 || grown.height <= 0) continue;
      regions.add(
        Rect.fromLTRB(
          (grown.left * ratio).floorToDouble() / ratio,
          (grown.top * ratio).floorToDouble() / ratio,
          (grown.right * ratio).ceilToDouble() / ratio,
          (grown.bottom * ratio).ceilToDouble() / ratio,
        ).intersect(whole),
      );
    }
    if (regions.isEmpty) return null;
    // Parts that overlap are copied as one.
    for (var merged = true; merged;) {
      merged = false;
      for (var i = 0; i < regions.length && !merged; i++) {
        for (var j = i + 1; j < regions.length; j++) {
          if (regions[i].overlaps(regions[j])) {
            regions[i] = regions[i].expandToInclude(regions.removeAt(j));
            merged = true;
            break;
          }
        }
      }
    }
    // Most of the page anyway: copying it all costs little more.
    final area = regions.fold(0.0, (sum, r) => sum + r.width * r.height);
    if (area > whole.width * whole.height * 0.5) return null;
    return regions;
  }

  /// Whether any glass is reading the copy.
  bool get hasUsers => _users > 0;

  void _setImage(ui.Image image, double ratio, Rect? rect, [List<(Rect, ui.Image)> pieces = const []]) {
    if (_disposed) {
      image.dispose();
      for (final piece in pieces.skip(1)) {
        piece.$2.dispose();
      }
      return;
    }
    final old = _image;
    final oldPieces = _pieces;
    _image = image;
    _imageRect = rect;
    _pieces = pieces;
    _ratio = ratio;
    _frostCost = Duration.zero;
    _clearFrosted();
    notifyListeners();
    // A picture already recorded with the old copy keeps its own reference.
    old?.dispose();
    for (final piece in oldPieces.skip(1)) {
      piece.$2.dispose();
    }
  }

  void _dispose() {
    _disposed = true;
    _clearFrosted();
    _image?.dispose();
    _image = null;
    for (final piece in _pieces.skip(1)) {
      piece.$2.dispose();
    }
    _pieces = const [];
    dispose();
  }
}

class _CaptureBoundary extends SingleChildRenderObjectWidget {
  const _CaptureBoundary({required this.controller, required this.pixelRatio, required this.enabled, super.child});

  final GlassBackdropController controller;
  final double pixelRatio;
  final bool enabled;

  @override
  RenderGlassCapture createRenderObject(BuildContext context) =>
      RenderGlassCapture(controller: controller, pixelRatio: pixelRatio, enabled: enabled);

  @override
  void updateRenderObject(BuildContext context, RenderGlassCapture renderObject) {
    renderObject
      ..controller = controller
      ..pixelRatio = pixelRatio
      ..enabled = enabled;
  }
}

/// A repaint boundary that copies itself after every frame in which anything
/// under it changed: its layer is asked to add itself to the scene only then.
class RenderGlassCapture extends RenderProxyBox {
  /// Creates a boundary that copies itself for [controller] at [pixelRatio].
  RenderGlassCapture({required GlassBackdropController controller, required double pixelRatio, required bool enabled})
    : _controller = controller,
      _pixelRatio = pixelRatio,
      _enabled = enabled {
    _controller._render = this;
  }

  GlassBackdropController _controller;

  /// The controller that receives the copies.
  set controller(GlassBackdropController value) {
    if (value == _controller) return;
    if (_controller._render == this) _controller._render = null;
    _controller = value;
    _controller._render = this;
    _requestCapture();
  }

  double _pixelRatio;

  /// The copy's resolution, in device pixels per logical pixel.
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    _requestCapture();
  }

  bool _enabled;

  /// Whether to copy at all.
  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    _requestCapture();
  }

  bool _scheduled = false;
  // Copying adds the layer to a scene of its own, which isn't a change.
  bool _capturing = false;

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({required covariant OffsetLayer? oldLayer}) {
    final layer = oldLayer is _CaptureLayer ? oldLayer : _CaptureLayer();
    layer.onAddToScene = _requestCapture;
    return layer;
  }

  // On the web a copy waits for the GPU to hand its pixels back, which can
  // take a large part of a second in Firefox. A background that changes
  // every frame, as one with a spinner in it does, would then copy every
  // frame and bring the page to a crawl. So there the next copy waits four
  // times as long as the last one took: copying takes at most a fifth of
  // the time, and the glass shows a copy a little behind meanwhile. Native
  // copies stay on the GPU and don't wait.
  Duration _lastCost = Duration.zero;
  final Stopwatch _sinceCopy = Stopwatch();
  Timer? _rest;

  Duration get _waitLeft {
    // Web only, deliberately. A native copy is a GPU-side snapshot that costs
    // the frame nothing to hand over, and glass must see the background it is
    // over on the frame it moves. Waiting there showed a stale copy: tests at
    // regressions_test.dart:315 and :684 caught exactly that. The cost of a
    // background that repaints every frame on native (a full-screen texture a
    // frame) is real, and belongs to whoever animates one, not to glass.
    if (!kIsWeb || !_sinceCopy.isRunning) return Duration.zero;
    final cost = _lastCost + _controller._frostCost;
    if (cost < const Duration(milliseconds: 4)) return Duration.zero;
    return cost * 4 - _sinceCopy.elapsed;
  }

  void _requestCapture() {
    if (_capturing || _scheduled || !attached || !_enabled) return;
    final wait = _waitLeft;
    if (wait > Duration.zero) {
      _rest ??= Timer(wait, () {
        _rest = null;
        _requestCapture();
      });
      return;
    }
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _capture();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _capture() {
    if (!attached || !_enabled || !hasSize || size.isEmpty) return;
    if (!_controller.hasUsers) return;
    // Where the browser blocks reading pictures back, there's no copy, and
    // glass frosts the live page instead.
    if (!GlassShaders.canRecordImages) return;
    final layer = this.layer;
    if (layer is! OffsetLayer || !layer.attached) return;
    // A platform view (a map, a web view, a video) can't be read back: the
    // copy would be a hole where it is, so glass frosts the live page instead.
    if (!layer.supportsRasterization()) return;
    final watch = Stopwatch()..start();
    try {
      _capturing = true;
      final whole = Offset.zero & size;
      final regions = _controller._regionsToCopy(whole, _pixelRatio);
      final pieces = <(Rect, ui.Image)>[];
      try {
        for (final region in regions ?? const <Rect>[]) {
          pieces.add((region, layer.toImageSync(region, pixelRatio: _pixelRatio)));
        }
      } catch (_) {
        // Half a copy is worth nothing, and each part is a whole region at
        // device px: let them go before the failure is reported.
        for (final piece in pieces) {
          piece.$2.dispose();
        }
        rethrow;
      }
      final region = regions?.first;
      final image = pieces.isEmpty ? layer.toImageSync(whole, pixelRatio: _pixelRatio) : pieces.first.$2;
      _controller._setImage(image, _pixelRatio, region, pieces);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'glisse_flutter',
          context: ErrorDescription('while copying a GlassBackdrop'),
        ),
      );
    } finally {
      // Even a failed copy costs the wait it took, or the web would retry one
      // every frame.
      _lastCost = watch.elapsed;
      _sinceCopy
        ..reset()
        ..start();
      _capturing = false;
    }
  }

  @override
  void detach() {
    _scheduled = false;
    _rest?.cancel();
    _rest = null;
    super.detach();
  }

  @override
  void dispose() {
    _scheduled = false;
    _rest?.cancel();
    _rest = null;
    if (_controller._render == this) _controller._render = null;
    super.dispose();
  }
}

class _CaptureLayer extends OffsetLayer {
  VoidCallback? onAddToScene;

  @override
  void addToScene(ui.SceneBuilder builder) {
    super.addToScene(builder);
    onAddToScene?.call();
  }
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../foundation/spring.dart';
import '../foundation/theme.dart';
import '../rendering/content_lens.dart';
import '../rendering/hit_padding.dart';
import '../rendering/lens.dart';
import '../rendering/liquid_glass.dart' show GlassMode;
import '../rendering/shadows.dart';
import 'thumb_frost.dart';

// Sizes from Glisse's slider.
const double _height = 40;
const double _trackTop = 17;
const double _trackHeight = 6;
const double _thumbWidth = 60;
const double _thumbHeight = 40;
// The thumb's centre travels from 18px in at either end.
const double _inset = 18;

/// A slider, as iOS 26's: a white knob on a rail that, held, lifts into a
/// glass lens showing the track thicker, as if magnified, bent at its rim.
class GlassSlider extends StatefulWidget {
  /// Creates a slider at [value], from [min] to [max].
  const GlassSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.onChangeStart,
    this.onChangeEnd,
    this.activeColor,
    this.mode = GlassMode.auto,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.semanticFormatter,
  }) : assert(min <= max, 'min must not exceed max'),
       assert(divisions == null || divisions > 0);

  /// The current value, from [min] to [max].
  final double value;

  /// Called as the value changes. Null disables the slider.
  final ValueChanged<double>? onChanged;

  /// The value at the left end of the rail.
  final double min;

  /// The value at the right end of the rail.
  final double max;

  /// Snaps the value to this many equal steps, if set.
  final int? divisions;

  /// Called when the knob is first held, with the value as it stands.
  final ValueChanged<double>? onChangeStart;

  /// Called when the knob is let go, with the value as it stands.
  final ValueChanged<double>? onChangeEnd;

  /// The fill's colour. Defaults to the theme's accent.
  final Color? activeColor;

  /// How the glass reads what is behind it.
  final GlassMode mode;

  /// Names the control for assistive technology.
  final String? semanticLabel;

  /// Takes keyboard focus; made for it if null.
  final FocusNode? focusNode;

  /// Writes the value as assistive technology reads it, such as "45 percent"
  /// or "3 of 5". Defaults to a percentage of the way along the rail.
  final String Function(double value)? semanticFormatter;

  /// Whether it takes focus when first built.
  final bool autofocus;

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<GlassSlider> with TickerProviderStateMixin {
  late final GlassSpring _lift = GlassSpring(vsync: this, stiffness: 2000, damping: 80);
  late final Listenable _repaint = Listenable.merge([_lift, GlassShaders.ready]);

  ui.FragmentShader? _shader;
  ui.FragmentShader? _railShader;
  // What the lifted thumb shows, recorded once: the track bare, and with its
  // fill all the way along. Dragging only moves where one gives way to the other.
  final ContentImageCache _railBed = ContentImageCache();
  final ContentImageCache _fillBed = ContentImageCache();
  bool _focused = false;
  bool _dragging = false;
  double _width = 0;
  bool _rtl = false;

  // One slider in the process draws its lift once, on a frame of its own, so
  // the engine compiles the shader and the layer a drag needs before anyone
  // drags. Without it the first drag stalls for seconds while they link, and
  // every drag after it is smooth. The frame that draws it shows the thumb
  // lifted; the frame right after clears it, so nothing of it is left on
  // screen — or in a golden.
  static bool _warmedProcessLift = false;
  bool _warmLift = false;
  bool _warmAsked = false;
  VoidCallback? _readyListener;

  bool get _enabled => widget.onChanged != null && widget.max > widget.min;

  double get _progress {
    if (widget.max <= widget.min) return 0;
    return ((widget.value - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    GlassShaders.load();
    _warmWhenReady();
  }

  /// Draws the warming lift on the next frame, once the shader is in. Called
  /// when the widget is made, and again when a shader that was still loading
  /// arrives.
  void _warmWhenReady() {
    if (_GlassSliderState._warmedProcessLift || _warmAsked) return;
    if (!GlassShaders.canRecordImages) return; // Nothing lifts without a copy.
    if (GlassShaders.program == null) {
      _warmAsked = true;
      void onReady() {
        if (!GlassShaders.ready.value) return;
        GlassShaders.ready.removeListener(onReady);
        _readyListener = null;
        _warmAsked = false;
        if (mounted) _warmWhenReady();
      }

      _readyListener = onReady;
      GlassShaders.ready.addListener(onReady);
      return;
    }
    _GlassSliderState._warmedProcessLift = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _GlassSliderState._warmedProcessLift = false;
        return;
      }
      // A frame that draws the lift, and the one after it that clears it.
      setState(() => _warmLift = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _warmLift = false);
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lift.reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void didUpdateWidget(GlassSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled) {
      // Disabled mid-drag, the drag still ends for the value it reached.
      if (_dragging) {
        _dragging = false;
        widget.onChangeEnd?.call(widget.value);
      }
      _lift.set(0);
    }
  }

  @override
  void dispose() {
    final listener = _readyListener;
    if (listener != null) GlassShaders.ready.removeListener(listener);
    _lift.dispose();
    _shader?.dispose();
    _railShader?.dispose();
    _railBed.dispose();
    _fillBed.dispose();
    super.dispose();
  }

  double _snap(double progress) {
    progress = progress.clamp(0.0, 1.0);
    final divisions = widget.divisions;
    if (divisions != null) progress = (progress * divisions).round() / divisions;
    return widget.min + progress * (widget.max - widget.min);
  }

  double _valueAt(double x) {
    final travel = math.max(1.0, _width - 2 * _inset);
    final raw = ((x - _inset) / travel).clamp(0.0, 1.0);
    // Right always means more, whichever way the page reads.
    return _snap(_rtl ? 1 - raw : raw);
  }

  void _emit(double value) {
    if (value != widget.value) widget.onChanged?.call(value);
  }

  void _down(PointerDownEvent event) {
    if (!_enabled || event.buttons != kPrimaryButton) return;
    _lift.set(1);
  }

  void _up(PointerEvent event) {
    if (!_dragging) _lift.set(0);
  }

  void _tapUp(TapUpDetails details) {
    if (!_enabled) return;
    final value = _valueAt(details.localPosition.dx);
    widget.onChangeStart?.call(widget.value);
    _emit(value);
    widget.onChangeEnd?.call(value);
    _lift.set(0);
  }

  void _dragStart(DragStartDetails details) {
    if (!_enabled) return;
    _dragging = true;
    _lift.set(1);
    widget.onChangeStart?.call(widget.value);
    _emit(_valueAt(details.localPosition.dx));
  }

  void _dragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    _emit(_valueAt(details.localPosition.dx));
  }

  void _dragEnd([DragEndDetails? details]) {
    if (!_dragging) return;
    _dragging = false;
    _lift.set(0);
    widget.onChangeEnd?.call(widget.value);
  }

  double get _step => widget.divisions != null ? 1 / widget.divisions! : 1 / 20;

  void _nudge(double steps) {
    if (!_enabled) return;
    final value = _snap(_progress + steps * _step);
    widget.onChangeStart?.call(widget.value);
    _emit(value);
    widget.onChangeEnd?.call(value);
  }

  void _jump(double progress) {
    if (!_enabled) return;
    final value = _snap(progress);
    widget.onChangeStart?.call(widget.value);
    _emit(value);
    widget.onChangeEnd?.call(value);
  }

  String _percent(double progress) => '${(progress.clamp(0.0, 1.0) * 100).round()}%';

  /// What a screen reader says for the value [progress] of the way along.
  String _announce(double progress) {
    final at = widget.min + (widget.max - widget.min) * progress.clamp(0.0, 1.0);
    return widget.semanticFormatter?.call(at) ?? _percent(progress);
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    _rtl = Directionality.maybeOf(context) == TextDirection.rtl;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    Widget result = LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth ? constraints.maxWidth : 200.0;
        _width = width;
        final paint = CustomPaint(
          size: Size(width, _height),
          painter: _SliderPainter(
            state: this,
            theme: theme,
            progress: _progress,
            activeColor: widget.activeColor ?? theme.fill,
            devicePixelRatio: dpr,
            focused: _focused,
            repaint: _repaint,
          ),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // The page under the lifted thumb, frosted, under its lens.
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _repaint,
                builder: (context, _) {
                  final lift = _lift.value;
                  if (lift <= 0.01) return const SizedBox.shrink();
                  final travel = math.max(0.0, width - 2 * _inset) * (_rtl ? 1 - _progress : _progress);
                  final thumb = Rect.fromLTWH(travel - 12, 0, _thumbWidth, _thumbHeight);
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [ThumbFrost(rect: scaleAbout(thumb, 0.6 + 0.4 * lift), lift: lift, mode: widget.mode)],
                  );
                },
              ),
            ),
            paint,
          ],
        );
      },
    );
    result = SizedBox(height: _height, child: result);
    result = Listener(
      onPointerDown: _down,
      onPointerUp: _up,
      onPointerCancel: _up,
      behavior: HitTestBehavior.opaque,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The slider describes itself, with increase and decrease.
        excludeFromSemantics: true,
        onTapUp: _enabled ? _tapUp : null,
        onHorizontalDragStart: _enabled ? _dragStart : null,
        onHorizontalDragUpdate: _enabled ? _dragUpdate : null,
        onHorizontalDragEnd: _enabled ? _dragEnd : null,
        onHorizontalDragCancel: _enabled ? _dragEnd : null,
        child: result,
      ),
    );
    // The thumb hangs 12px past either end of the track.
    result = HitPadding(padding: const EdgeInsets.symmetric(horizontal: 12), child: result);
    result = FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      enabled: _enabled,
      mouseCursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      // Right moves right, whichever way the page reads.
      shortcuts: <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): _NudgeIntent(_rtl ? -1.0 : 1.0),
        const SingleActivator(LogicalKeyboardKey.arrowUp): const _NudgeIntent(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _NudgeIntent(_rtl ? 1.0 : -1.0),
        const SingleActivator(LogicalKeyboardKey.arrowDown): const _NudgeIntent(-1),
        const SingleActivator(LogicalKeyboardKey.pageUp): const _NudgeIntent(5),
        const SingleActivator(LogicalKeyboardKey.pageDown): const _NudgeIntent(-5),
        const SingleActivator(LogicalKeyboardKey.home): const _JumpIntent(0),
        const SingleActivator(LogicalKeyboardKey.end): const _JumpIntent(1),
      },
      actions: <Type, Action<Intent>>{
        _NudgeIntent: CallbackAction<_NudgeIntent>(
          onInvoke: (intent) {
            _nudge(intent.steps);
            return null;
          },
        ),
        _JumpIntent: CallbackAction<_JumpIntent>(
          onInvoke: (intent) {
            _jump(intent.progress);
            return null;
          },
        ),
      },
      child: result,
    );
    final progress = _progress;
    return Semantics(
      slider: true,
      enabled: _enabled,
      label: widget.semanticLabel,
      value: _announce(progress),
      increasedValue: _announce(progress + _step),
      decreasedValue: _announce(progress - _step),
      onIncrease: _enabled ? () => _nudge(1) : null,
      onDecrease: _enabled ? () => _nudge(-1) : null,
      child: Opacity(opacity: _enabled ? 1 : 0.35, child: result),
    );
  }
}

class _NudgeIntent extends Intent {
  const _NudgeIntent(this.steps);

  final double steps;
}

class _JumpIntent extends Intent {
  const _JumpIntent(this.progress);

  final double progress;
}

class _SliderPainter extends CustomPainter {
  _SliderPainter({
    required this.state,
    required this.theme,
    required this.progress,
    required this.activeColor,
    required this.devicePixelRatio,
    required this.focused,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _GlassSliderState state;
  final GlassThemeData theme;
  final double progress;
  final Color activeColor;
  final double devicePixelRatio;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    // The warming frame: a lift drawn once, so the engine compiles what a drag
    // needs. It is painted over by the resting thumb the same frame draws, and
    // the frame after it clears what is left.
    if (state._warmLift) _paintAt(canvas, size, 1);
    _paintAt(canvas, size, state._lift.value);
  }

  void _paintAt(Canvas canvas, Size size, double lift) {
    final width = size.width;
    final travel = math.max(0.0, width - 2 * _inset) * progress;
    final lifted = lift.clamp(0.0, 1.0);
    final scale = 0.6 + 0.4 * lift;
    final thumb = Rect.fromLTWH(travel - 12, 0, _thumbWidth, _thumbHeight);
    final lens = scaleAbout(thumb, scale);
    final lensRRect = roundedRect(lens, double.infinity);
    final shader = state._shader ??= GlassShaders.create();
    // Where pictures can't be read back into images, the thumb lifts
    // without its lens.
    final lensing = lift > 0.01 && shader != null && GlassShaders.canRecordImages;

    // The rail, and the fill ending under the middle of the thumb, rounded
    // rather than clipped by the rail.
    void paintTrack(Canvas canvas) {
      final rail = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, _trackTop, width, _trackHeight),
        const Radius.circular(_trackHeight / 2),
      );
      canvas.drawRRect(rail, Paint()..color = theme.rail);
      final fill = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, _trackTop, math.min(width, travel + _inset), _trackHeight),
        const Radius.circular(_trackHeight / 2),
      );
      canvas.drawRRect(fill, Paint()..color = activeColor);
    }

    if (lensing) {
      canvas.saveLayer(Rect.fromLTWH(-20, -20, width + 40, size.height + 40), Paint());
      paintTrack(canvas);
      cutOut(canvas, lensRRect);
      canvas.restore();

      // What the lifted thumb shows in place of the track: the track a little
      // thicker, as if magnified, growing as the thumb does. Within a few px
      // of either end the fill gives way from the middle of the thumb to the
      // end of the track, so an empty slider shows no fill and a full one no
      // bare rail.
      //
      // The track is recorded once at its full thickness, bare and filled all
      // the way, and squashed to the thickness of the moment by where the
      // image is laid. The lens draws the filled one up to the fill's end and
      // the bare one beyond, so a drag records nothing.
      const centre = 20.0;
      const fullLine = 8.0;
      final bed = Rect.fromLTRB(-16, -4, width + 16, size.height + 4);
      final line = fullLine * (0.6 + 0.4 * lifted);
      final rest = math.max(0.0, width - 2 * _inset) - travel;
      final fillEnd = math.min(width, travel + math.min(_inset, travel * 4) + math.max(0.0, _inset - rest * 4));
      final key = (bed.size, devicePixelRatio, theme.rail, activeColor);
      final bar = Rect.fromLTWH(0, centre - fullLine / 2, width, fullLine);
      void paintBar(Canvas canvas, {required bool filled}) {
        canvas.translate(-bed.left, -bed.top);
        canvas.drawRRect(roundedRect(bar, double.infinity), Paint()..color = theme.rail);
        if (filled) canvas.drawRRect(roundedRect(bar, double.infinity), Paint()..color = activeColor);
      }

      final railImage = state._railBed.get(key, bed.size, devicePixelRatio, (c) => paintBar(c, filled: false));
      final fillImage = state._fillBed.get(key, bed.size, devicePixelRatio, (c) => paintBar(c, filled: true));
      final squash = line / fullLine;
      final imageRect = Rect.fromLTRB(
        bed.left,
        centre + (bed.top - centre) * squash,
        bed.right,
        centre + (bed.bottom - centre) * squash,
      );
      final settled = 1 - lifted;
      const spec = LensSpec.sliderThumb;
      final shape = thumb.size;
      final reach = spec.reachOf(shape, strengthOverride: theme.sliderBend, dark: theme.isDark) * scale;
      final draw = LensDraw(
        quality: theme.effectiveQuality,
        rect: lens,
        shape: shape,
        radius: double.infinity,
        spec: spec,
        devicePixelRatio: devicePixelRatio,
        reach: reach,
        blur: 2 * settled + 0.5 * lifted,
        brightness: 1 + 0.15 * settled,
        saturation: 1.5,
        shine: theme.lensShine,
        light: theme.lensShine < 0 ? LensLight.light : LensLight.dark,
      );
      // The fill, up to its rounded end; the bare rail everywhere else.
      final everywhere = lens.inflate(4);
      final filled =
          fillEnd > everywhere.left
              ? (Path()..addRRect(
                roundedRect(
                  Rect.fromLTRB(everywhere.left, centre - line / 2, fillEnd, centre + line / 2),
                  double.infinity,
                ),
              ))
              : Path();
      canvas.save();
      canvas.clipPath(filled);
      paintContentLens(canvas, shader, image: fillImage, imageRect: imageRect, draw: draw);
      canvas.restore();
      final railShader = state._railShader ??= GlassShaders.create();
      if (railShader != null) {
        canvas.save();
        canvas.clipPath(Path.combine(PathOperation.difference, Path()..addRect(everywhere), filled));
        paintContentLens(canvas, railShader, image: railImage, imageRect: imageRect, draw: draw);
        canvas.restore();
      }
    } else {
      paintTrack(canvas);
    }

    paintThumbChrome(canvas, rect: thumb, scale: scale, lift: lifted);

    if (focused) {
      canvas.drawRRect(
        roundedRect(lens, double.infinity).inflate(4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = theme.ring,
      );
    }
  }

  @override
  bool shouldRepaint(_SliderPainter oldDelegate) =>
      oldDelegate.theme != theme ||
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.devicePixelRatio != devicePixelRatio ||
      oldDelegate.focused != focused;
}

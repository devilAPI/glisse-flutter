import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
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

// Sizes from Glisse's switch: --lg-scale 0.375 of Aave's 160 by 67 switch.
const double _scale = 0.375;
const double _width = 160 * _scale;
const double _height = 67 * _scale;
const double _travel = 57.9 * _scale;
const double _thumbLeft = -21.95 * _scale;
const double _thumbWidth = 146 * _scale;
const double _thumbHeight = 92 * _scale;

/// An on/off switch, as iOS 26's: a white knob that, held, lifts into a glass
/// lens bending the track under its rim, and can be dragged across.
class GlassSwitch extends StatefulWidget {
  /// Creates a switch.
  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
    this.mode = GlassMode.auto,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
  });

  /// Whether the switch is on.
  final bool value;

  /// Called with the new value. Null disables the switch.
  final ValueChanged<bool>? onChanged;

  /// The track's colour when on. Defaults to the theme's green.
  final Color? activeColor;

  /// How the glass reads what is behind it.
  final GlassMode mode;

  /// Names the control for assistive technology.
  final String? semanticLabel;

  /// The control's focus node, to drive or watch its focus.
  final FocusNode? focusNode;

  /// Whether it takes focus when first built.
  final bool autofocus;

  @override
  State<GlassSwitch> createState() => _GlassSwitchState();
}

class _GlassSwitchState extends State<GlassSwitch> with TickerProviderStateMixin {
  late final GlassSpring _position = GlassSpring(
    vsync: this,
    value: widget.value ? 1 : 0,
    stiffness: 1000,
    damping: 80,
  );
  late final GlassSpring _color = GlassSpring(vsync: this, value: widget.value ? 1 : 0, stiffness: 1000, damping: 80);
  late final GlassSpring _lift = GlassSpring(vsync: this, stiffness: 2000, damping: 80);
  late final Listenable _repaint = Listenable.merge([_position, _color, _lift, GlassShaders.ready]);

  ui.FragmentShader? _shader;
  // The track the lifted thumb shows, recorded only when its colour moves.
  final ContentImageCache _bed = ContentImageCache();
  double? _dragFrom;
  double _dragDx = 0;
  bool _focused = false;

  bool get _enabled => widget.onChanged != null;

  @override
  void initState() {
    super.initState();
    GlassShaders.load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    for (final spring in [_position, _color, _lift]) {
      spring.reduceMotion = reduce;
    }
  }

  @override
  void didUpdateWidget(GlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _dragFrom == null) _sync();
    if (!_enabled) _lift.set(0);
  }

  @override
  void dispose() {
    _position.dispose();
    _color.dispose();
    _lift.dispose();
    _shader?.dispose();
    _bed.dispose();
    super.dispose();
  }

  void _sync() {
    _position.set(widget.value ? 1 : 0);
    _color.set(widget.value ? 1 : 0);
  }

  void _settle(bool? next) {
    _dragFrom = null;
    _lift.set(0);
    if (next == null || next == widget.value) {
      _sync();
      return;
    }
    _position.set(next ? 1 : 0);
    _color.set(next ? 1 : 0);
    widget.onChanged?.call(next);
  }

  /// How far the thumb is lifted, for tests.
  @visibleForTesting
  double get debugLift => _lift.value;

  // Where and when a press began, for telling a scroll from a hold.
  Offset? _pressAt;
  Duration _pressTime = Duration.zero;
  // A sideways move under Flutter's drag slop, which lands where it's let
  // go, as Glisse's drags do, rather than counting as a tap.
  double? _preview;
  bool _ignoreTap = false;

  void _down(PointerDownEvent event) {
    if (!_enabled || event.buttons != kPrimaryButton) return;
    _pressAt = event.position;
    _pressTime = event.timeStamp;
    _preview = null;
    _ignoreTap = false;
    _lift.set(1);
  }

  // As Glisse: a quick vertical swipe that starts on the switch is a scroll,
  // and the thumb settles; a press held 150ms, or a drag, keeps the touch.
  void _move(PointerMoveEvent event) {
    final at = _pressAt;
    if (at == null || _dragFrom != null) return;
    final held = event.timeStamp - _pressTime >= const Duration(milliseconds: 150);
    final dx = (event.position.dx - at.dx).abs();
    final dy = (event.position.dy - at.dy).abs();
    if (!held && dy > 10 && dy > dx + 4) {
      _pressAt = null;
      _lift.set(0);
      _sync();
      return;
    }
    // Glisse's thumb follows a finger from 4px across. Flutter's drag waits
    // for its usual slop before winning (so scrolls and taps still work);
    // until then a clearly sideways move already moves the thumb.
    final sideways = event.position.dx - at.dx;
    if (dx >= 4 && dx > 2 * dy) {
      final from = widget.value ? 1.0 : 0.0;
      final value = from + sideways / _travel;
      _preview = value;
      _position.set(value.clamp(0.0, 1.0));
      _color.set(value > 0.5 ? 1 : 0);
    }
  }

  void _up(PointerEvent event) {
    _pressAt = null;
    final preview = _preview;
    _preview = null;
    if (_dragFrom == null && preview != null && event is PointerUpEvent) {
      // Moved, but not far enough for the drag: it lands where it's let go.
      _ignoreTap = true;
      // The tap, if any, comes in this same event; after it, taps count again.
      SchedulerBinding.instance.addPostFrameCallback((_) => _ignoreTap = false);
      SchedulerBinding.instance.ensureVisualUpdate();
      _settle(preview > 0.5);
      return;
    }
    if (_dragFrom == null) {
      _lift.set(0);
      _sync();
    }
  }

  void _toggle() {
    if (_ignoreTap) {
      _ignoreTap = false;
      return;
    }
    if (!_enabled) return;
    _settle(!widget.value);
  }

  void _dragStart(DragStartDetails details) {
    if (!_enabled) return;
    _preview = null;
    _dragFrom = widget.value ? 1 : 0;
    _dragDx = 0;
    _lift.set(1);
  }

  void _dragUpdate(DragUpdateDetails details) {
    final from = _dragFrom;
    if (from == null) return;
    _dragDx += details.delta.dx;
    final value = from + _dragDx / _travel;
    final overshoot = value < 0 ? value : (value > 1 ? value - 1 : 0.0);
    _position.set(value.clamp(0.0, 1.0) + overshoot / 22);
    _color.set(value > 0.5 ? 1 : 0);
  }

  void _dragEnd(DragEndDetails details) {
    final from = _dragFrom;
    if (from == null) return;
    _settle(from + _dragDx / _travel > 0.5);
  }

  void _dragCancel() {
    if (_dragFrom == null) return;
    _settle(null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    Widget result = Stack(
      clipBehavior: Clip.none,
      children: [
        // The page under the lifted thumb, frosted, under its lens.
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _repaint,
            builder: (context, _) {
              final lift = _lift.value;
              if (lift <= 0.01) return const SizedBox.shrink();
              final thumb = Rect.fromLTWH(
                _thumbLeft + _position.value * _travel,
                (_height - _thumbHeight) / 2,
                _thumbWidth,
                _thumbHeight,
              );
              return Stack(
                clipBehavior: Clip.none,
                children: [ThumbFrost(rect: scaleAbout(thumb, 0.65 + 0.25 * lift), lift: lift, mode: widget.mode)],
              );
            },
          ),
        ),
        CustomPaint(
          size: const Size(_width, _height),
          painter: _SwitchPainter(
            state: this,
            theme: theme,
            activeColor: widget.activeColor ?? theme.on,
            devicePixelRatio: dpr,
            focused: _focused,
            repaint: _repaint,
          ),
        ),
      ],
    );
    result = Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      behavior: HitTestBehavior.opaque,
      child: GestureDetector(
        // The Semantics below gives the switch its one tap action.
        excludeFromSemantics: true,
        // A drag counts from where the finger came down, as Glisse's does.
        dragStartBehavior: DragStartBehavior.down,
        behavior: HitTestBehavior.opaque,
        onTap: _enabled ? _toggle : null,
        onHorizontalDragStart: _enabled ? _dragStart : null,
        onHorizontalDragUpdate: _enabled ? _dragUpdate : null,
        onHorizontalDragEnd: _enabled ? _dragEnd : null,
        onHorizontalDragCancel: _enabled ? _dragCancel : null,
        child: result,
      ),
    );
    // A touch target 44px tall, as Glisse's ::before gives it.
    result = HitPadding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: (44 - _height) / 2),
      child: result,
    );
    result = FocusableActionDetector(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      enabled: _enabled,
      mouseCursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _toggle();
            return null;
          },
        ),
      },
      child: result,
    );
    return Semantics(
      toggled: widget.value,
      enabled: _enabled,
      label: widget.semanticLabel,
      onTap: _enabled ? _toggle : null,
      child: Opacity(opacity: _enabled ? 1 : 0.35, child: result),
    );
  }
}

class _SwitchPainter extends CustomPainter {
  _SwitchPainter({
    required this.state,
    required this.theme,
    required this.activeColor,
    required this.devicePixelRatio,
    required this.focused,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _GlassSwitchState state;
  final GlassThemeData theme;
  final Color activeColor;
  final double devicePixelRatio;
  final bool focused;

  void _paintTrack(Canvas canvas, RRect rrect, double fill) {
    canvas.drawRRect(rrect, Paint()..color = theme.track);
    if (fill > 0) {
      canvas.drawRRect(rrect, Paint()..color = activeColor.withValues(alpha: activeColor.a * fill.clamp(0.0, 1.0)));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final track = roundedRect(box, double.infinity);
    final lift = state._lift.value;
    final lifted = lift.clamp(0.0, 1.0);
    final fill = state._color.value;
    final x = state._position.value * _travel;
    final scale = 0.65 + 0.25 * lift;
    final thumb = Rect.fromLTWH(_thumbLeft + x, (size.height - _thumbHeight) / 2, _thumbWidth, _thumbHeight);
    final lens = scaleAbout(thumb, scale);
    final lensRRect = roundedRect(lens, double.infinity);
    final shader = state._shader ??= GlassShaders.create();
    // Where pictures can't be read back into images, the thumb lifts
    // without its lens.
    final lensing = lift > 0.01 && shader != null && GlassShaders.canRecordImages;

    if (lensing) {
      canvas.saveLayer(box.inflate(4), Paint());
      _paintTrack(canvas, track, fill);
      cutOut(canvas, lensRRect);
      canvas.restore();

      // What the lifted thumb shows in place of the track: the track a little
      // smaller, so the glass rings it, growing as the thumb does.
      final bedRect = Rect.fromLTRB(box.left - 12, box.top - 6, box.right + 12, box.bottom + 6);
      // Recorded once at its fully lifted size, and laid smaller while the
      // thumb lifts; recorded again only as the colour moves, in steps too
      // small to see.
      final inset = Rect.fromCenter(
        center: bedRect.center,
        width: (bedRect.width - 24) * 0.95,
        height: (bedRect.height - 12) * 0.75 * 0.975,
      );
      final shade = (fill.clamp(0.0, 1.0) * 32).roundToDouble() / 32;
      final image = state._bed.get(
        (bedRect.size, devicePixelRatio, theme.track, activeColor, shade),
        bedRect.size,
        devicePixelRatio,
        (canvas) {
          canvas.translate(-bedRect.left, -bedRect.top);
          _paintTrack(canvas, roundedRect(inset, double.infinity), shade);
        },
      );
      final imageRect = Rect.fromCenter(
        center: bedRect.center,
        width: bedRect.width * (0.85 + 0.1 * lifted) / 0.95,
        height: bedRect.height * (0.525 + 0.45 * lifted) / 0.975,
      );
      final settled = 1 - lifted;
      final spec = LensSpec.switchThumb;
      final shape = thumb.size;
      final reach = spec.reachOf(shape, strengthOverride: theme.switchBend, dark: theme.isDark) * scale;
      paintContentLens(
        canvas,
        shader,
        image: image,
        imageRect: imageRect,
        draw: LensDraw(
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
        ),
      );
    } else {
      _paintTrack(canvas, track, fill);
    }

    paintThumbChrome(canvas, rect: thumb, scale: scale, lift: lifted);

    if (focused) {
      canvas.drawRRect(
        track.inflate(3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = theme.ring,
      );
    }
  }

  @override
  bool shouldRepaint(_SwitchPainter oldDelegate) =>
      oldDelegate.theme != theme ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.devicePixelRatio != devicePixelRatio ||
      oldDelegate.focused != focused;
}

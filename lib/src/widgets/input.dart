import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../foundation/theme.dart';
import '../rendering/lens.dart';
import '../rendering/liquid_glass.dart';

/// A text field on glass, as Glisse's `Input`: a 40px capsule whose frost
/// brightens while it has focus, with an optional leading icon.
class GlassInput extends StatefulWidget {
  /// Creates a glass text field.
  const GlassInput({
    super.key,
    this.controller,
    this.focusNode,
    this.placeholder,
    this.icon,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.obscureText = false,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.clearable = false,
    this.maxWidth = 360,
    this.height = 40,
    this.autocorrect = true,
    this.inputFormatters,
    this.semanticLabel,
    this.mode = GlassMode.auto,
  });

  /// Holds the text; null makes one that the field looks after.
  final TextEditingController? controller;

  /// The focus node to use; null makes one that the field looks after.
  final FocusNode? focusNode;

  /// Shown, muted, while the field is empty.
  final String? placeholder;

  /// Shown before the text, such as a person or envelope glyph.
  final Widget? icon;

  /// Called with the text each time it changes.
  final ValueChanged<String>? onChanged;

  /// Called with the text when the user submits it.
  final ValueChanged<String>? onSubmitted;

  /// Whether the field takes input; off, it is dimmed.
  final bool enabled;

  /// Whether to hide the text, as for a password.
  final bool obscureText;

  /// Whether to take focus when first built.
  final bool autofocus;

  /// The keyboard to show; null leaves it to the platform.
  final TextInputType? keyboardType;

  /// The action key the keyboard shows; null leaves it to the platform.
  final TextInputAction? textInputAction;

  /// Shows a clear button while there's text, as a search field does.
  final bool clearable;

  /// The widest the field grows to.
  final double maxWidth;

  /// The field's height, in logical px; its corners are a capsule.
  final double height;

  /// Whether the keyboard suggests corrections.
  final bool autocorrect;

  /// Filters or reshapes what is typed.
  final List<TextInputFormatter>? inputFormatters;

  /// Names the field for assistive technology.
  final String? semanticLabel;

  /// How the glass reads what's behind it.
  final GlassMode mode;

  @override
  State<GlassInput> createState() => _GlassInputState();
}

class _GlassInputState extends State<GlassInput> {
  TextEditingController? _ownController;
  FocusNode? _ownFocus;

  TextEditingController get _controller => widget.controller ?? (_ownController ??= TextEditingController());
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void didUpdateWidget(GlassInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    // An own node handed over still serves the frame's build; it goes once
    // that's done.
    if (oldWidget.controller == null && widget.controller != null) {
      final own = _ownController;
      _ownController = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => own?.dispose());
    }
    if (oldWidget.focusNode == null && widget.focusNode != null) {
      final own = _ownFocus;
      _ownFocus = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => own?.dispose());
    }
  }

  @override
  void dispose() {
    _ownController?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged?.call('');
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    // The page's own font, as the input inherits it on the web.
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(theme.textStyle).copyWith(color: theme.foreground, fontSize: 14, decoration: TextDecoration.none);

    Widget field = CupertinoTextField.borderless(
      controller: _controller,
      focusNode: _focus,
      enabled: widget.enabled,
      obscureText: widget.obscureText,
      autofocus: widget.autofocus,
      autocorrect: widget.autocorrect,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      inputFormatters: widget.inputFormatters,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      placeholder: widget.placeholder,
      placeholderStyle: style.copyWith(color: theme.muted),
      style: style,
      cursorColor: theme.fill,
      padding: EdgeInsets.zero,
      maxLines: 1,
    );
    if (widget.semanticLabel != null) {
      field = Semantics(label: widget.semanticLabel, textField: true, child: field);
    }

    // Only the clear button rebuilds as the text changes, and only the tint
    // as the focus does, so the glass is built once.
    final clearButton = ListenableBuilder(
      listenable: _controller,
      builder:
          (context, _) =>
              widget.clearable && widget.enabled && _controller.text.isNotEmpty
                  ? Semantics(
                    container: true,
                    button: true,
                    label: 'Clear',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _clear,
                      child: SizedBox(
                        width: 32,
                        height: 32,
                        child: Center(child: GlassGlyph.clear(color: theme.muted, size: 14)),
                      ),
                    ),
                  )
                  : const SizedBox.shrink(),
    );

    final row = Row(
      children: [
        if (widget.icon != null) ...[
          IconTheme.merge(
            data: IconThemeData(color: theme.muted, size: 16),
            child: SizedBox(width: 16, height: 16, child: Center(child: widget.icon)),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(child: field),
        // The clear button hangs 8px into the padding, as Glisse's margin-right: -8px.
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final showClear = widget.clearable && widget.enabled && _controller.text.isNotEmpty;
            Widget trailing = const SizedBox.shrink();
            if (showClear) {
              trailing = Padding(padding: const EdgeInsetsDirectional.only(start: 10), child: clearButton);
            }
            return Padding(padding: EdgeInsetsDirectional.only(end: showClear ? 6 : 14), child: trailing);
          },
        ),
      ],
    );

    Widget glass = ListenableBuilder(
      listenable: _focus,
      builder: (context, child) {
        final focused = _focus.hasFocus;
        return TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: focused ? theme.glassActive : theme.glass),
          duration: const Duration(milliseconds: 200),
          curve: Curves.ease,
          builder:
              (context, color, child) => LiquidGlassBox(
                radius: widget.height / 2,
                style: GlassStyle(
                  tint: color ?? theme.glass,
                  edge: theme.edge,
                  drop: theme.drop,
                  rimShine: theme.rimShine,
                  blur: theme.blur,
                  saturation: theme.saturation,
                  bend: theme.glassBend,
                  dispersion: theme.glassDispersion,
                  spec: LensSpec.glass,
                  mode: widget.mode,
                ),
                child: child,
              ),
          child: child,
        );
      },
      child: SizedBox(
        height: widget.height,
        child: Padding(padding: const EdgeInsetsDirectional.only(start: 14), child: row),
      ),
    );

    glass = GestureDetector(
      // A press anywhere on the glass focuses the field; the field itself
      // is what assistive technology taps.
      excludeFromSemantics: true,
      onTapDown: widget.enabled ? (_) => _focus.requestFocus() : null,
      child: glass,
    );

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.maxWidth),
      child: Opacity(opacity: widget.enabled ? 1 : 0.35, child: glass),
    );
  }
}

/// A [GlassInput] for searching: a magnifier icon, a "Search" placeholder and
/// a clear button.
class GlassSearchField extends StatelessWidget {
  /// Creates a search field.
  const GlassSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.placeholder = 'Search',
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.autofocus = false,
    this.maxWidth = 360,
    this.mode = GlassMode.auto,
  });

  /// Holds the text; null makes one that the field looks after.
  final TextEditingController? controller;

  /// The focus node to use; null makes one that the field looks after.
  final FocusNode? focusNode;

  /// Shown, muted, while the field is empty.
  final String placeholder;

  /// Called with the text each time it changes.
  final ValueChanged<String>? onChanged;

  /// Called with the text when the user submits it.
  final ValueChanged<String>? onSubmitted;

  /// Whether the field takes input; off, it is dimmed.
  final bool enabled;

  /// Whether to take focus when first built.
  final bool autofocus;

  /// The widest the field grows to.
  final double maxWidth;

  /// How the glass reads what's behind it.
  final GlassMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = GlassTheme.of(context);
    return GlassInput(
      controller: controller,
      focusNode: focusNode,
      placeholder: placeholder,
      icon: GlassGlyph.magnifier(color: theme.muted, size: 16),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      enabled: enabled,
      autofocus: autofocus,
      clearable: true,
      maxWidth: maxWidth,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.search,
      mode: mode,
    );
  }
}

/// Glisse's own small glyphs, drawn as its SVGs are: a 16-unit box, 1.5-unit
/// round-capped strokes.
class GlassGlyph extends StatelessWidget {
  const GlassGlyph._(this._kind, {required this.color, required this.size});

  /// A magnifying glass.
  const GlassGlyph.magnifier({Key? key, required Color color, double size = 16})
    : this._(_Glyph.magnifier, color: color, size: size);

  /// A cross, for clearing.
  const GlassGlyph.clear({Key? key, required Color color, double size = 14})
    : this._(_Glyph.clear, color: color, size: size);

  /// Three dots, as a "more" button.
  const GlassGlyph.ellipsis({Key? key, required Color color, double size = 20})
    : this._(_Glyph.ellipsis, color: color, size: size);

  /// A tick.
  const GlassGlyph.check({Key? key, required Color color, double size = 16})
    : this._(_Glyph.check, color: color, size: size);

  /// A chevron pointing right.
  const GlassGlyph.chevron({Key? key, required Color color, double size = 16})
    : this._(_Glyph.chevron, color: color, size: size);

  /// A plus.
  const GlassGlyph.plus({Key? key, required Color color, double size = 16})
    : this._(_Glyph.plus, color: color, size: size);

  /// A minus.
  const GlassGlyph.minus({Key? key, required Color color, double size = 16})
    : this._(_Glyph.minus, color: color, size: size);

  final _Glyph _kind;

  /// The stroke colour.
  final Color color;

  /// The side of the glyph's square box, in logical px.
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: size, child: CustomPaint(painter: _GlyphPainter(_kind, color)));
  }
}

enum _Glyph { magnifier, clear, ellipsis, check, chevron, plus, minus }

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.kind, this.color);

  final _Glyph kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 16, size.height / 16);
    final stroke =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    switch (kind) {
      case _Glyph.magnifier:
        canvas.drawCircle(const Offset(7, 7), 4.75, stroke);
        canvas.drawLine(const Offset(10.5, 10.5), const Offset(13.75, 13.75), stroke);
      case _Glyph.clear:
        canvas.drawLine(const Offset(4.5, 4.5), const Offset(11.5, 11.5), stroke);
        canvas.drawLine(const Offset(11.5, 4.5), const Offset(4.5, 11.5), stroke);
      case _Glyph.ellipsis:
        final fill = Paint()..color = color;
        for (final x in const [3.0, 8.0, 13.0]) {
          canvas.drawCircle(Offset(x, 8), 1.4, fill);
        }
      case _Glyph.check:
        canvas.drawPath(
          Path()
            ..moveTo(3.5, 8.5)
            ..lineTo(6.5, 11.5)
            ..lineTo(12.5, 4.5),
          stroke,
        );
      case _Glyph.chevron:
        canvas.drawPath(
          Path()
            ..moveTo(6, 3.5)
            ..lineTo(10.5, 8)
            ..lineTo(6, 12.5),
          stroke,
        );
      case _Glyph.plus:
        canvas.drawLine(const Offset(8, 3.5), const Offset(8, 12.5), stroke);
        canvas.drawLine(const Offset(3.5, 8), const Offset(12.5, 8), stroke);
      case _Glyph.minus:
        canvas.drawLine(const Offset(3.5, 8), const Offset(12.5, 8), stroke);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) => oldDelegate.kind != kind || oldDelegate.color != color;
}

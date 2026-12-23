// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/strings.dart';

extension ChatColors on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
}

extension ChatPalette on ColorScheme {
  Color get ink => onSurface;
  Color get muted => onSurfaceVariant;
  Color get faint => outline;
  Color get accent => primary;
  Color get selectedSurface => primaryContainer;
  Color get selectedBorder =>
      Color.alphaBlend(primary.withValues(alpha: .22), primaryContainer);
  Color get sidebar => surfaceContainerLow;
  Color get panel => surfaceContainer;
  Color get input => surfaceContainerLowest;
  Color get line => outlineVariant;
}

ThemeData chatTheme({bool japanese = false, bool light = false}) {
  final fallback = japanese
      ? const ['Noto JP UI', 'Noto SC UI', 'Noto Sans CJK JP']
      : const ['Noto SC UI', 'Noto JP UI', 'Noto Sans CJK SC'];
  final scheme = light
      ? const ColorScheme.light(
          primary: Color(0xff245e4c),
          onPrimary: Colors.white,
          secondary: Color(0xff245e4c),
          primaryContainer: Color(0xffdfede7),
          surface: Color(0xfff5f7f6),
          surfaceContainerLow: Color(0xffedf1ee),
          surfaceContainer: Colors.white,
          surfaceContainerLowest: Color(0xfff8faf9),
          onSurface: Color(0xff1d2723),
          onSurfaceVariant: Color(0xff4d5e56),
          outline: Color(0xff66766e),
          outlineVariant: Color(0xffd5ded9),
          error: Color(0xff98312c),
          onError: Colors.white,
        )
      : const ColorScheme.dark(
          primary: Color(0xff83cbb7),
          onPrimary: Color(0xff172723),
          secondary: Color(0xff83cbb7),
          primaryContainer: Color(0xff202c29),
          surface: Color(0xff111315),
          surfaceContainerLow: Color(0xff16181a),
          surfaceContainer: Color(0xff1b1e21),
          surfaceContainerLowest: Color(0xff141618),
          onSurface: Color(0xffedf0ef),
          onSurfaceVariant: Color(0xffa7afb0),
          outline: Color(0xff8c9596),
          outlineVariant: Color(0xff303437),
          error: Color(0xfff0aea8),
          onError: Color(0xff361f1d),
        );
  return ThemeData(
    colorScheme: scheme,
    brightness: scheme.brightness,
    useMaterial3: true,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: 'Geist',
    fontFamilyFallback: fallback,
    textTheme: ThemeData(brightness: scheme.brightness).textTheme.apply(
      bodyColor: scheme.ink,
      displayColor: scheme.ink,
      fontFamily: 'Geist',
      fontFamilyFallback: fallback,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.input,
      labelStyle: TextStyle(color: scheme.muted, fontWeight: FontWeight.w600),
      hintStyle: TextStyle(color: scheme.faint),
      counterStyle: TextStyle(color: scheme.muted, fontFamily: 'Geist Mono'),
      prefixIconColor: scheme.muted,
      suffixIconColor: scheme.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.accent, width: 1.4),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return null;
              if (states.contains(WidgetState.pressed)) {
                return Color.alphaBlend(
                  scheme.onPrimary.withValues(alpha: .13),
                  scheme.primary,
                );
              }
              if (states.contains(WidgetState.hovered)) {
                return Color.alphaBlend(
                  Colors.white.withValues(alpha: .12),
                  scheme.primary,
                );
              }
              return scheme.accent;
            }),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.ink,
        side: BorderSide(color: scheme.line),
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size.square(44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
        side: BorderSide(color: scheme.line),
      ),
    ),
    dividerColor: scheme.line,
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.selectedSurface,
      contentTextStyle: TextStyle(color: scheme.ink),
    ),
  );
}

class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(26),
    this.color,
    this.shadow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final bool shadow;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color ?? context.colors.panel,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.colors.line),
      boxShadow: shadow
          ? [
              BoxShadow(
                color: context.colors.shadow.withValues(
                  alpha: Theme.of(context).brightness == Brightness.light
                      ? .08
                      : .32,
                ),
                blurRadius: 28,
                offset: Offset(0, 14),
              ),
            ]
          : null,
    ),
    child: Padding(padding: padding, child: child),
  );
}

class Mark extends StatelessWidget {
  const Mark(this.icon, {super.key, this.size = 42, this.filled = false});

  final IconData icon;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: filled ? context.colors.accent : context.colors.selectedSurface,
      borderRadius: BorderRadius.circular(size * .26),
      border: Border.all(
        color: filled ? context.colors.accent : context.colors.selectedBorder,
      ),
    ),
    child: Icon(
      icon,
      color: filled ? context.colors.onPrimary : context.colors.accent,
      size: size * .52,
    ),
  );
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.label, {super.key, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(
          label,
          style: TextStyle(
            color: context.colors.ink,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      const SizedBox(height: 8),
      Semantics(label: label, child: child),
    ],
  );
}

class PasswordInput extends StatefulWidget {
  const PasswordInput({
    super.key,
    required this.controller,
    required this.label,
    this.onSubmit,
    this.enabled = true,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String label;
  final VoidCallback? onSubmit;
  final bool enabled;
  final bool autofocus;

  @override
  State<PasswordInput> createState() => _PasswordInputState();
}

class _PasswordInputState extends State<PasswordInput> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => FieldLabel(
    widget.label,
    child: TextField(
      controller: widget.controller,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      obscureText: _hidden,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.go,
      onSubmitted: widget.onSubmit == null ? null : (_) => widget.onSubmit!(),
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
        suffixIcon: IconButton(
          tooltip: _hidden
              ? context.strings.showPassword
              : context.strings.hidePassword,
          onPressed: widget.enabled
              ? () => setState(() => _hidden = !_hidden)
              : null,
          icon: Icon(
            _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 20,
          ),
        ),
      ),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? context.colors.error : context.colors.muted;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .08),
          border: Border.all(color: color.withValues(alpha: .24)),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(text, style: TextStyle(color: color, height: 1.45)),
            ),
          ],
        ),
      ),
    );
  }
}

class Entrance extends StatelessWidget {
  const Entrance({super.key, required this.child, this.order = 0});

  final Widget child;
  final int order;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: 320 + order * 45),
      tween: Tween(begin: 0, end: 1),
      curve: Interval(order == 0 ? 0 : .12, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 8),
          child: child,
        ),
      ),
    );
  }
}

class ActivityPulse extends StatefulWidget {
  const ActivityPulse({super.key, required this.child});

  final Widget child;

  @override
  State<ActivityPulse> createState() => _ActivityPulseState();
}

class _ActivityPulseState extends State<ActivityPulse>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );
  late final _opacity = _controller.drive(
    Tween(begin: .55, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}

class ActionProgress extends StatelessWidget {
  const ActionProgress({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 20,
    height: 18,
    child: Center(
      child: ActivityPulse(
        child: SizedBox(
          width: 20,
          height: 3,
          child: ColoredBox(color: context.colors.accent),
        ),
      ),
    ),
  );
}

class ThemeToggle extends StatelessWidget {
  const ThemeToggle({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    return IconButton(
      tooltip: light
          ? context.strings.enableDarkMode
          : context.strings.enableLightMode,
      icon: Icon(
        light ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
        size: 20,
      ),
      color: context.colors.muted,
      onPressed: onPressed,
    );
  }
}

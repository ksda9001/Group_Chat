// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/strings.dart';

const ink = Color(0xffedf0ef);
const muted = Color(0xffa7afb0);
const faint = Color(0xff8c9596);
const accent = Color(0xff83cbb7);
const accentInk = Color(0xff172723);
const selectedSurface = Color(0xff202c29);
const danger = Color(0xfff0aea8);
const background = Color(0xff111315);
const sidebar = Color(0xff16181a);
const panel = Color(0xff1b1e21);
const input = Color(0xff141618);
const line = Color(0xff303437);

ThemeData chatTheme({bool japanese = false}) {
  final fallback = japanese
      ? const ['Noto JP UI', 'Noto SC UI', 'Noto Sans CJK JP']
      : const ['Noto SC UI', 'Noto JP UI', 'Noto Sans CJK SC'];
  const scheme = ColorScheme.dark(
    primary: accent,
    onPrimary: accentInk,
    secondary: accent,
    surface: panel,
    onSurface: ink,
    error: danger,
    onError: Color(0xff361f1d),
    outline: line,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    scaffoldBackgroundColor: background,
    fontFamily: 'Geist',
    fontFamilyFallback: fallback,
    textTheme: ThemeData.dark().textTheme.apply(
      bodyColor: ink,
      displayColor: ink,
      fontFamily: 'Geist',
      fontFamilyFallback: fallback,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: input,
      labelStyle: const TextStyle(color: muted, fontWeight: FontWeight.w600),
      hintStyle: const TextStyle(color: faint),
      counterStyle: const TextStyle(color: muted, fontFamily: 'Geist Mono'),
      prefixIconColor: muted,
      suffixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: accent, width: 1.4),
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
                return const Color(0xff70b29f);
              }
              if (states.contains(WidgetState.hovered)) {
                return const Color(0xff94d6c3);
              }
              return accent;
            }),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: const BorderSide(color: line),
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
    dialogTheme: const DialogThemeData(
      backgroundColor: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
        side: BorderSide(color: line),
      ),
    ),
    dividerColor: line,
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: selectedSurface,
      contentTextStyle: TextStyle(color: ink),
    ),
  );
}

class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(26),
    this.color = panel,
    this.shadow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final bool shadow;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: line),
      boxShadow: shadow
          ? const [
              BoxShadow(
                color: Color(0x55101315),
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
      color: filled ? accent : selectedSurface,
      borderRadius: BorderRadius.circular(size * .26),
      border: Border.all(color: filled ? accent : const Color(0xff384842)),
    ),
    child: Icon(icon, color: filled ? accentInk : accent, size: size * .52),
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
          style: const TextStyle(
            color: ink,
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
    final color = error ? danger : muted;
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
  Widget build(BuildContext context) => const SizedBox(
    width: 20,
    height: 18,
    child: Center(
      child: ActivityPulse(
        child: SizedBox(width: 20, height: 3, child: ColoredBox(color: accent)),
      ),
    ),
  );
}

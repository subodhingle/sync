import 'package:material_ui/material_ui.dart';

const waveBlue = Color(0xff4166fc);
const waveViolet = Color(0xff7141e6);
const waveGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xff2455e8), waveViolet],
);

ThemeData waveTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xff090b13) : const Color(0xfff3f5fc);
  final panel = dark ? const Color(0xff151925) : Colors.white;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: waveBlue,
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xff98b3ff) : const Color(0xff2349d4),
        onPrimary: dark ? const Color(0xff081842) : Colors.white,
        secondary: dark ? const Color(0xffc0a6ff) : const Color(0xff6941bc),
        surface: background,
        surfaceContainerLow: panel,
        surfaceContainerHighest: dark
            ? const Color(0xff24293b)
            : const Color(0xffe4eafb),
        onSurfaceVariant: dark
            ? const Color(0xffadb5cc)
            : const Color(0xff505976),
        outlineVariant: dark
            ? const Color(0xff292f42)
            : const Color(0xffdce1f2),
      );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  final type = base.textTheme;
  final buttonStyle = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(48, 52)),
    textStyle: WidgetStatePropertyAll(
      type.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
  return base.copyWith(
    scaffoldBackgroundColor: background,
    textTheme: type.copyWith(
      headlineLarge: type.headlineLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
      ),
      headlineMedium: type.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.9,
      ),
      titleLarge: type.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
      ),
      titleMedium: type.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      bodyMedium: type.bodyMedium?.copyWith(height: 1.45),
      bodySmall: type.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
        height: 1.4,
      ),
    ),
    appBarTheme: AppBarThemeData(
      centerTitle: false,
      toolbarHeight: 68,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: type.titleLarge?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.primary,
      subtitleTextStyle: type.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(style: buttonStyle),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: background,
      indicatorColor: scheme.primary.withValues(alpha: 0.16),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: panel,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    sliderTheme: const SliderThemeData(trackHeight: 5),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
  );
}

extension WaveStyles on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get type => Theme.of(this).textTheme;
}

import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/library/library_repository.dart';

ThemeMode scannerThemeMode(ScannerAppearance appearance) =>
    switch (appearance) {
      ScannerAppearance.system => ThemeMode.system,
      ScannerAppearance.light => ThemeMode.light,
      ScannerAppearance.dark => ThemeMode.dark,
    };

ThemeData scannerTheme(Brightness brightness, ScannerAccent accent) {
  final dark = brightness == Brightness.dark;
  final primary = switch ((accent, dark)) {
    (ScannerAccent.teal, false) => const Color(0xff145e50),
    (ScannerAccent.teal, true) => const Color(0xff60dec3),
    (ScannerAccent.blue, false) => const Color(0xff224f8b),
    (ScannerAccent.blue, true) => const Color(0xffabccff),
  };
  final background = dark ? const Color(0xff101622) : const Color(0xfff7f8fa);
  final surface = dark ? const Color(0xff182231) : const Color(0xffffffff);
  final body = dark ? const Color(0xfff7f8fa) : const Color(0xff182231);
  final secondary = dark ? const Color(0xffb7c5d5) : const Color(0xff42546b);
  final focus = dark ? const Color(0xffa8d4ff) : const Color(0xff386386);
  final scheme =
      ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
        primary: primary,
        onPrimary: dark ? const Color(0xff101622) : const Color(0xffffffff),
        surface: surface,
        onSurface: body,
        onSurfaceVariant: secondary,
        outline: focus,
        error: dark ? const Color(0xffffbac2) : const Color(0xffa12235),
      );
  final theme = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    focusColor: focus.withValues(alpha: 0.22),
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const _ScannerTransition(),
      },
    ),
  );
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      bodySmall: theme.textTheme.bodySmall!.copyWith(
        fontSize: 14,
        height: 20 / 14,
      ),
      bodyMedium: theme.textTheme.bodyMedium!.copyWith(
        fontSize: 16,
        height: 1.5,
      ),
      titleLarge: theme.textTheme.titleLarge!.copyWith(
        fontSize: 22,
        height: 28 / 22,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: controlShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: controlShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: controlShape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    cardTheme: CardThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}

class _ScannerTransition extends PageTransitionsBuilder {
  const _ScannerTransition();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
      child: child,
    );
  }
}

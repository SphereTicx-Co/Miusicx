import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Inferno {
  static const background = Color(0xFF0D0909);
  static const surface = Color(0xFF241212);
  static const red = Color(0xFFFF3030);
  static const orange = Color(0xFFFF7849);
  static const ink = Color(0xFFFFF5F0);
  static const muted = Color(0xFFC9AAA4);
  static const border = Color(0xFF58302F);
  static const track = Color(0xFF5B3A38);
  static const panel = Color(0xFF1B1010);
  static const selected = Color(0xFF3D1918);
  static const rule = Color(0xFF322121);
  static const mark = 'assets/branding/miusicx_mark.webp';
  static const gutter = 16.0;
  static const maxWidth = 640.0;
  static const radius = 14.0;

  static Duration motion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 190);
  static AnimationStyle animation(BuildContext context) => AnimationStyle(
    duration: motion(context),
    reverseDuration: motion(context),
  );
  static const verse = TextStyle(
    fontFamily: _inter,
    fontSize: 22,
    height: 1.32,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );
  static const chrome = SystemUiOverlayStyle.light;
}

const _inter = 'Inter';
const _plusJakartaSans = 'Plus Jakarta Sans';
const _tabularFigures = [FontFeature.tabularFigures()];
const _titleStyle = TextStyle(
  fontFamily: _inter,
  fontSize: 15,
  height: 1.32,
  letterSpacing: 0,
  fontWeight: FontWeight.w600,
);
const _metadataStyle = TextStyle(
  fontFamily: _inter,
  fontSize: 13,
  height: 1.38,
  letterSpacing: 0,
  fontWeight: FontWeight.w400,
);
const _labelStyle = TextStyle(
  fontFamily: _inter,
  fontSize: 11,
  height: 1.3,
  letterSpacing: 0,
  fontWeight: FontWeight.w500,
  fontFeatures: _tabularFigures,
);

const _actionStyle = TextStyle(
  fontFamily: _inter,
  fontSize: 14,
  fontWeight: FontWeight.w500,
  height: 1.35,
  letterSpacing: 0,
);
const _heading = TextStyle(
  fontFamily: _plusJakartaSans,
  fontSize: 18,
  fontWeight: FontWeight.w700,
  height: 1.25,
  letterSpacing: 0,
  color: Inferno.ink,
);

class _InfernoPages extends PageTransitionsBuilder {
  const _InfernoPages();
  @override
  Duration get transitionDuration => const Duration(milliseconds: 210);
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

const _type = TextTheme(
  displayLarge: TextStyle(
    fontFamily: _plusJakartaSans,
    fontWeight: FontWeight.w700,
    fontSize: 56,
    height: 1.15,
    letterSpacing: -1,
  ),
  displayMedium: TextStyle(
    fontFamily: _plusJakartaSans,
    fontWeight: FontWeight.w700,
    fontSize: 44,
    height: 1.2,
    letterSpacing: -.8,
  ),
  displaySmall: TextStyle(
    fontFamily: _inter,
    fontWeight: FontWeight.w600,
    fontSize: 36,
    height: 1.2,
    letterSpacing: 0,
    fontFeatures: _tabularFigures,
  ),
  headlineLarge: TextStyle(
    fontFamily: _plusJakartaSans,
    fontWeight: FontWeight.w700,
    fontSize: 30,
    height: 1.25,
    letterSpacing: -.7,
  ),
  titleLarge: _heading,
  titleSmall: _actionStyle,
  bodyLarge: _actionStyle,
  bodySmall: TextStyle(
    fontFamily: _inter,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.33,
    letterSpacing: 0,
  ),
  headlineMedium: TextStyle(
    fontFamily: _plusJakartaSans,
    fontSize: 26,
    height: 1.25,
    letterSpacing: -.65,
    fontWeight: FontWeight.w700,
  ),
  headlineSmall: TextStyle(
    fontFamily: _plusJakartaSans,
    fontSize: 22,
    height: 1.25,
    letterSpacing: -.35,
    fontWeight: FontWeight.w700,
  ),
  titleMedium: _titleStyle,
  bodyMedium: _metadataStyle,
  labelLarge: _actionStyle,
  labelMedium: _labelStyle,
  labelSmall: _labelStyle,
);

final miusicxDarkTheme = ThemeData(
  fontFamily: _inter,
  pageTransitionsTheme: const PageTransitionsTheme(
    builders: {
      TargetPlatform.android: _InfernoPages(),
      TargetPlatform.windows: _InfernoPages(),
    },
  ),
  dialogTheme: const DialogThemeData(
    titleTextStyle: _heading,
    contentTextStyle: _metadataStyle,
  ),
  inputDecorationTheme: const InputDecorationThemeData(
    labelStyle: _actionStyle,
    hintStyle: _metadataStyle,
  ),
  textTheme: _type,
  primaryTextTheme: _type,
  chipTheme: const ChipThemeData(
    labelStyle: _actionStyle,
    secondaryLabelStyle: _actionStyle,
  ),
  snackBarTheme: SnackBarThemeData(
    contentTextStyle: _metadataStyle.copyWith(color: Inferno.background),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    labelTextStyle: WidgetStatePropertyAll(_labelStyle),
  ),
  scaffoldBackgroundColor: Inferno.background,
  colorScheme: ColorScheme.fromSeed(
    seedColor: Inferno.red,
    brightness: Brightness.dark,
    primary: Inferno.red,
    onPrimary: Inferno.background,
    secondary: Inferno.orange,
    surface: Inferno.surface,
    onSurface: Inferno.ink,
    onSurfaceVariant: Inferno.muted,
    outline: Inferno.border,
  ),
  popupMenuTheme: const PopupMenuThemeData(
    color: Inferno.surface,
    textStyle: _actionStyle,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(Inferno.radius)),
    ),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Inferno.background,
    foregroundColor: Inferno.ink,
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: Inferno.chrome,
    elevation: 0,
    scrolledUnderElevation: 0,
    titleSpacing: Inferno.gutter,
    toolbarHeight: 52,
    titleTextStyle: _heading,
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: Inferno.red,
      foregroundColor: Inferno.background,
      minimumSize: const Size(48, 48),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: Inferno.ink,
      backgroundColor: Inferno.surface,
      side: BorderSide.none,
      minimumSize: const Size(48, 48),
    ),
  ),
  listTileTheme: ListTileThemeData(
    titleTextStyle: _titleStyle.copyWith(color: Inferno.ink),
    subtitleTextStyle: _metadataStyle.copyWith(color: Inferno.muted),
    iconColor: Inferno.muted,
  ),
  dividerTheme: const DividerThemeData(color: Inferno.rule, space: 1),
  sliderTheme: const SliderThemeData(
    trackHeight: 3,
    activeTrackColor: Inferno.red,
    inactiveTrackColor: Inferno.track,
    thumbColor: Inferno.red,
    thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
    overlayShape: RoundSliderOverlayShape(overlayRadius: 20),
  ),
);

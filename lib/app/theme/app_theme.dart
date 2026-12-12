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

  static const chrome = SystemUiOverlayStyle.light;
}

const _inter = 'Inter';
const _plusJakartaSans = 'Plus Jakarta Sans';
const _tabularFigures = [FontFeature.tabularFigures()];
const _titleStyle = TextStyle(
  fontFamily: _inter,
  fontSize: 15,
  fontWeight: FontWeight.w600,
);
const _metadataStyle = TextStyle(
  fontFamily: _inter,
  fontSize: 13,
  fontWeight: FontWeight.w400,
);
const _labelStyle = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w500,
  fontFeatures: _tabularFigures,
);

final miusicxDarkTheme = ThemeData(
  fontFamily: _inter,
  textTheme: const TextTheme(
    headlineMedium: TextStyle(
      fontFamily: _plusJakartaSans,
      fontSize: 26,
      fontWeight: FontWeight.w700,
    ),
    headlineSmall: TextStyle(
      fontFamily: _plusJakartaSans,
      fontSize: 22,
      fontWeight: FontWeight.w700,
    ),
    titleMedium: _titleStyle,
    bodyMedium: _metadataStyle,
    labelLarge: _labelStyle,
    labelMedium: _labelStyle,
    labelSmall: _labelStyle,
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
    titleTextStyle: TextStyle(
      fontFamily: _plusJakartaSans,
      fontSize: 18,
      fontWeight: FontWeight.w700,
      color: Inferno.ink,
    ),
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

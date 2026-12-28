import 'package:material_ui/material_ui.dart';

/// Warm editorial palette: ivory paper, pine sidebar, vermilion signal, amber marker.
class AppColors {
  static const paper = Color(0xFFF4F1E8);
  static const paperDeep = Color(0xFFEAE4D6);
  static const surface = Color(0xFFFBFAF5);
  static const ink = Color(0xFF1D1C19);
  static const inkSoft = Color(0xFF55524A);
  static const inkMuted = Color(0xFF8A857A);
  static const inkFaint = Color(0xFFB3AD9F);
  static const line = Color(0xFFE1DBCE);
  static const lineStrong = Color(0xFFCEC6B5);
  static const accent = Color(0xFFD9512B);
  static const accentDeep = Color(0xFFB03E1D);
  static const accentSoft = Color(0xFFF7DDD2);
  static const amber = Color(0xFFF2C14E);
  static const amberSoft = Color(0xFFFBE7B5);
  static const amberInk = Color(0xFF6E4E0F);
  static const pine = Color(0xFF1F2E29);
  static const pineSoft = Color(0xFF2B3E37);
  static const pineLine = Color(0xFF3A4E46);
  static const cream = Color(0xFFF4EFE3);
  static const creamMuted = Color(0xFFA9B3AD);
  static const mint = Color(0xFF7FB8A4);
  static const successBg = Color(0xFFE7F0E9);
  static const successLine = Color(0xFFC4D9CC);
  static const successInk = Color(0xFF24483F);
  static const warnBg = Color(0xFFFBEFD2);
  static const warnLine = Color(0xFFE9D29B);
}

TextStyle _withWeight(TextStyle s, FontWeight w) => s.copyWith(
  fontWeight: w,
  fontVariations: [FontVariation('wght', w.value.toDouble())],
);

/// UI sans (Noto Sans SC variable).
TextStyle sans({
  double size = 14,
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.ink,
  double? height,
  double? letterSpacing,
  FontStyle? fontStyle,
  TextDecoration? decoration,
  List<FontFeature>? features,
}) => _withWeight(
  TextStyle(
    fontFamily: 'NotoSansSC',
    fontSize: size,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    fontStyle: fontStyle,
    decoration: decoration,
    fontFeatures: features,
  ),
  weight,
);

/// Editorial serif (Noto Serif SC variable) for titles, lyrics and numbers of weight.
TextStyle serif({
  double size = 16,
  FontWeight weight = FontWeight.w600,
  Color color = AppColors.ink,
  double? height,
  double? letterSpacing,
  FontStyle? fontStyle,
  TextDecoration? decoration,
  List<FontFeature>? features,
}) => _withWeight(
  TextStyle(
    fontFamily: 'NotoSerifSC',
    fontSize: size,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
    fontStyle: fontStyle,
    decoration: decoration,
    fontFeatures: features,
  ),
  weight,
);

const List<FontFeature> kTabular = [FontFeature.tabularFigures()];

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: 'NotoSansSC',
    scaffoldBackgroundColor: AppColors.paper,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: AppColors.accent,
          brightness: Brightness.light,
        ).copyWith(
          primary: AppColors.accent,
          onPrimary: Colors.white,
          secondary: AppColors.pine,
          onSecondary: AppColors.cream,
          surface: AppColors.surface,
          onSurface: AppColors.ink,
          outline: AppColors.lineStrong,
        ),
  );
  return base.copyWith(
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: AppColors.ink.withValues(alpha: 0.035),
    dividerColor: AppColors.line,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: AppColors.accent,
      selectionColor: AppColors.amber.withValues(alpha: 0.45),
      selectionHandleColor: AppColors.accent,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(
        AppColors.ink.withValues(alpha: 0.18),
      ),
      thickness: WidgetStateProperty.all(5),
      radius: const Radius.circular(3),
      crossAxisMargin: 2,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.pine,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: sans(
        size: 11.5,
        color: AppColors.cream,
        weight: FontWeight.w500,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      waitDuration: const Duration(milliseconds: 450),
    ),
  );
}

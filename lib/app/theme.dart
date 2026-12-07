import 'dart:ui' show ImageFilter, TileMode;

import 'package:flutter/material.dart';

import '../core/icons/centli_chrome_icon.dart';
import '../core/widgets/glass.dart';

/// Centli 青紫主题：高辨识度主色搭配低干扰中性页面。
/// Shared layout density tokens — prefer these over one-off magic numbers.
abstract final class CentliSpacing {
  /// Horizontal page inset (ListView / column).
  static const double pageH = 16;

  /// Top inset under app bar / safe area.
  static const double pageTop = 8;

  /// Bottom inset on settings-style pages (no bottom nav).
  static const double pageBottom = 32;

  /// Breathing room above the shell's non-overlapping bottom bar.
  static const double pageBottomNav = 20;

  /// Keep tab content within reading distance on tablets and desktop.
  static const double tabMaxWidth = 760;

  /// Unified page padding for every scrolling root: 16 / 12 / 16 / bottom.
  /// (Home / stats / settings pages all use this via [pagePadding] /
  /// [pagePaddingNav].)
  static const EdgeInsets pagePadding = EdgeInsets.fromLTRB(
    pageH,
    pageTop,
    pageH,
    pageBottom,
  );

  /// Same as [pagePadding] but leaves room for the bottom navigation bar.
  static const EdgeInsets pagePaddingNav = EdgeInsets.fromLTRB(
    pageH,
    pageTop,
    pageH,
    pageBottomNav,
  );

  /// Gap between soft cards / major blocks.
  static const double section = 12;

  /// Gap before a section title or looser break.
  static const double sectionLoose = 16;

  /// Gap between related items inside a section.
  static const double item = 8;

  /// Tight gap (labels under titles, chip runs).
  static const double dense = 4;

  /// Default inner padding for [CentliSoftCard] content.
  static const double cardPad = 16;

  /// Bookkeeping: note field → keypad.
  static const double sheetGap = 12;
}

abstract final class CentliTheme {
  /// Brand purple — primary chrome / CTAs（偏淡、低饱和）。
  static const seed = Color(0xFF6D55D9);
  static const brandPrimary = Color(0xFF6D55D9);
  static const brandGreen = Color(0xFF159D98);

  /// CTA pill gradient: mint -> lilac (master 绿紫, not Teal).
  static const brandGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [brandGreen, brandPrimary],
  );
  static const brandGradientDark = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF45C6B5), Color(0xFF9A86FF)],
  );
  static LinearGradient brandGrad(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark ? brandGradientDark : brandGradient;
  }

  /// 青 → 蓝 → 紫 之间的过渡色，图表 / 图标配色用。
  static const brandSea = Color(0xFF1C93B5);
  static const brandBlue = Color(0xFF3A84B5);
  static const brandIndigo = Color(0xFF5468D4);
  static const brandViolet = Color(0xFF8A4FCB);

  /// 首页主卡等大面积品牌底：135° 青 → 蓝 → 紫。
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [brandGreen, brandBlue, brandPrimary],
    stops: [0, 0.52, 1],
  );
  static const heroGradientDark = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2FB7AE), Color(0xFF4E90C8), Color(0xFF8E78F5)],
    stops: [0, 0.52, 1],
  );
  static LinearGradient heroGrad(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark ? heroGradientDark : heroGradient;
  }

  // Nearly neutral surfaces keep transaction lists readable; brand color stays
  // on actions, selection and small accent marks.
  static const gradientTop = Color(0xFFF2F8F7);
  static const gradientMid = Color(0xFFF5F5FA);
  static const gradientBottom = Color(0xFFF1EFF9);

  static const cardRadius = 8.0;
  static const pillRadius = 28.0;

  static const expenseRed = Color(0xFFE53935);
  static const incomeGreen = Color(0xFF159D98);
  static const warningAmber = Color(0xFFF9A825);
  static const transferBlue = Color(0xFF1E88E5);

  /// Legacy name kept for call sites; value is [brandPrimary].
  static const softBlue = brandPrimary;
  static const coral = Color(0xFFFF8A80);
  // Light keypad — muted green / purple chrome.
  static const keypadNumBgLight = Color(0xFFF1F3F5);
  static const keypadOpBgLight = Color(0xFFDDF4F0);
  static const keypadAcBgLight = Color(0xFFFEDBD7);
  static const keypadConfirmLight = Color(0xFF6D55D9);
  static const keypadOpFgLight = Color(0xFF087F79);
  static const keypadAcFgLight = Color(0xFFA45D61);
  static const keypadNumFgLight = Color(0xFF1F2229);
  static const chipBorderLight = Color(0xFFE5E7EB);

  // Dark keypad — deep tones coordinated with dark ColorScheme surfaces.
  static const keypadNumBgDark = Color(0xFF2A2F3A);
  static const keypadOpBgDark = Color(0xFF2A3A34);
  static const keypadAcBgDark = Color(0xFF432E2E);
  static const keypadConfirmDark = Color(0xFF9A86FF);

  /// Brightness-aware keypad backgrounds (prefer these over Light/Dark consts).
  static Color keypadNumBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? keypadNumBgDark
      : keypadNumBgLight;

  static Color keypadOpBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? keypadOpBgDark
      : keypadOpBgLight;

  static Color keypadAcBg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? keypadAcBgDark
      : keypadAcBgLight;

  static Color keypadConfirm(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? keypadConfirmDark
      : keypadConfirmLight;

  /// AC / backspace foreground.
  static Color keypadAcFg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.error
      : keypadAcFgLight;

  static Color keypadOpFg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? softBlue
      : keypadOpFgLight;

  static Color keypadNumFg(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.onSurface
      : keypadNumFgLight;

  static Color chipBorder(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.outlineVariant
      : chipBorderLight;

  static List<Color> scaffoldGradientColors({bool dark = false}) {
    if (dark) {
      // 深色：墨绿 → 靛紫 → 丁香暗紫，看得出青紫渐变但不刺眼。
      return const [Color(0xFF112422), Color(0xFF1C1A2B), Color(0xFF252033)];
    }
    return const [gradientTop, gradientMid, gradientBottom];
  }

  static BoxDecoration scaffoldGradient({bool dark = false}) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: scaffoldGradientColors(dark: dark),
      ),
    );
  }

  static List<BoxShadow> get softCardShadow => [
    BoxShadow(
      color: const Color(0xFF5A6B7A).withValues(alpha: 0.08),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];

  // ---------------------------------------------------------------------------
  // 毛玻璃（glassmorphism）
  //
  // 只新增半透明的「玻璃」色，**渐变本身一个字节都不改**：页面底色仍然是
  // gradientTop / gradientMid / gradientBottom 与 scaffoldGradient。
  // 玻璃层叠在渐变之上，所以视觉主色不变，只多了一层磨砂质感。
  // ---------------------------------------------------------------------------

  /// 页面背景亚克力：渐变层自身的高斯模糊强度。
  static const double scaffoldFrostSigma = 36;

  /// 模糊半径：弹层 / 浮动菜单 / 弹窗（SoftCard 不开模糊）。
  static const double glassSigma = 42;

  /// 模糊半径：弹窗自身的玻璃面板（与 [glassSigma] 同档）。
  static const double glassDialogSigma = 48;

  /// 浮动菜单圆角（与首页账本下拉一致）。
  static const double glassMenuRadius = 16;

  /// 毛玻璃轻提示距底栏上方的间距。
  static const double glassSnackBottomGap = 88;

  /// 玻璃填充色：浅色白雾 0.28 / 深色炭灰 0.24（更通透，靠模糊 + 投影分界）。
  static Color glassTint(BuildContext context, {bool? dark}) {
    final d = dark ?? Theme.of(context).brightness == Brightness.dark;
    return d
        ? const Color(0xFF1B1F24).withValues(alpha: 0.24)
        : Colors.white.withValues(alpha: 0.28);
  }

  /// 底部导航：比卡片略实一点，仍透渐变。
  static Color glassNavTint(BuildContext context, {bool? dark}) {
    final d = dark ?? Theme.of(context).brightness == Brightness.dark;
    return d
        ? const Color(0xFF1B1F24).withValues(alpha: 0.36)
        : Colors.white.withValues(alpha: 0.38);
  }

  /// 弹窗 / 弹层 / 菜单表面：与 [glassTint] 同套调教参数。
  static Color glassSurface(BuildContext context, {bool? dark}) {
    return glassTint(context, dark: dark);
  }

  /// 磨砂底的色纱：偏薄，避免盖住模糊。
  static Color glassVeil(BuildContext context, {bool? dark}) {
    final d = dark ?? Theme.of(context).brightness == Brightness.dark;
    return d
        ? const Color(0xFF0E1114).withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.12);
  }

  /// 玻璃描边线宽：全站玻璃面（弹窗 / sheet / 菜单 / 底栏 / SoftCard）统一不描边。
  static const double glassBorderWidth = 0;

  /// 玻璃边缘描边：已弃用描边，保留 API；靠雾面 + 投影分界。
  static Color glassBorder(BuildContext context, {bool? dark}) =>
      Colors.transparent;

  /// SoftCard 与玻璃体同一套：无描边。
  static const double glassCardBorderWidth = glassBorderWidth;

  static Color glassCardBorder(BuildContext context, {bool? dark}) =>
      glassBorder(context, dark: dark);

  /// 卡片内部分界线（摘要卡净资产/资产负债分隔、流水行界等）。
  static const double cardDividerThickness = 1.0;

  static Color cardDivider(BuildContext context, {bool? dark}) {
    final d = dark ?? Theme.of(context).brightness == Brightness.dark;
    return d
        ? Colors.white.withValues(alpha: 0.22)
        : const Color(0xFF3D4A5C).withValues(alpha: 0.16);
  }

  /// 玻璃卡片的投影：略加强，体块从渐变上「浮」起来。
  static List<BoxShadow> glassShadow(BuildContext context, {bool? dark}) {
    final d = dark ?? Theme.of(context).brightness == Brightness.dark;
    return d
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.34),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ]
        : [
            BoxShadow(
              color: const Color(0xFF5A6B7A).withValues(alpha: 0.14),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ];
  }

  static ThemeData _chrome(ThemeData theme, {required bool dark}) {
    // 毛玻璃：弹窗 / 弹层 / 菜单与 [glassTint] 同档（浅 0.28 / 深 0.24）。
    final surface = dark
        ? const Color(0xFF1B1F24).withValues(alpha: 0.24)
        : Colors.white.withValues(alpha: 0.28);
    // 玻璃面不描边；主题 shape 与 CentliGlass 一致用 BorderSide.none。
    final edge = BorderSide.none;
    final menuShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(glassMenuRadius),
      side: edge,
    );
    return theme.copyWith(
      dialogTheme: DialogThemeData(
        // 透明：毛玻璃由 CentliGlassDialog 自己画，避免主题再盖一层实底。
        backgroundColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: edge,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          side: edge,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        elevation: 2,
        surfaceTintColor: Colors.transparent,
        shape: menuShape,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(menuShape),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(menuShape),
        ),
      ),
      // 未走 showGlassSnackBar 的旧 SnackBar：浮动 + 半透，少挡一点。
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: surface,
        contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: edge,
        ),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        dismissDirection: DismissDirection.horizontal,
      ),
    );
  }

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
      primary: softBlue,
      error: expenseRed,
    );
    final data = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: scheme.onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
        headlineSmall: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: scheme.onSurface,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: scheme.onSurface,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
      ),
      scaffoldBackgroundColor: gradientTop,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        // 玻璃顶栏：极淡的雾面 + 细高光边，绿紫渐变仍然从下面透上来。
        backgroundColor: Colors.white.withValues(alpha: 0.35),
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.onSecondaryContainer;
            }
            return scheme.onSurface;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.secondaryContainer;
            }
            return null;
          }),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        // 透明：毛玻璃由外层 CentliGlass 画，不能再盖一层实心白。
        backgroundColor: Colors.transparent,
        indicatorColor: softBlue.withValues(alpha: 0.18),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            // 未选中加深，浅紫底上才分得清。
            color: selected ? softBlue : const Color(0xFF5C6578),
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? softBlue : const Color(0xFF5C6578),
          );
        }),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        margin: EdgeInsets.zero,
        shadowColor: const Color(0xFF6B7A99).withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dividerTheme: const DividerThemeData(
        space: 1,
        thickness: cardDividerThickness,
        color: Color(0x333D4A5C), // ≈ #3D4A5C @ 20%，与 glassBorder 一致
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        minVerticalPadding: 10,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: const BorderSide(color: Color(0xFFE6E8EC)),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        backgroundColor: Colors.white,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFE6E8EC)),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        elevation: 2,
        backgroundColor: Colors.white,
        foregroundColor: softBlue,
        shape: CircleBorder(),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
    );
    return _chrome(data, dark: false);
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    );
    final data = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: scheme.onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
        headlineSmall: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: scheme.onSurface,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w400,
          color: scheme.onSurface,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: Colors.white.withValues(alpha: 0.04),
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.onSecondaryContainer;
            }
            return scheme.onSurface;
          }),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.secondaryContainer;
            }
            return null;
          }),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        // 透明：毛玻璃由外层 CentliGlass 画。
        backgroundColor: Colors.transparent,
        indicatorColor: softBlue.withValues(alpha: 0.16),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? softBlue : scheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? softBlue : scheme.onSurfaceVariant,
          );
        }),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerHighest,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dividerTheme: const DividerThemeData(
        space: 1,
        thickness: cardDividerThickness,
        color: Color(0x47FFFFFF), // 白 @ 28%，与 glassBorder 一致
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        minVerticalPadding: 10,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide.none,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        elevation: 2,
        shape: CircleBorder(),
      ),
    );
    return _chrome(data, dark: true);
  }
}

/// 绿紫渐变底，铺在页面内容后方。
class CentliGradientScaffold extends StatelessWidget {
  const CentliGradientScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.extendBody = false,
  });

  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final bool extendBody;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 背景：渐变放大后高斯模糊 + 薄纱 → 整页亚克力底；卡片只叠半透明雾面。
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: CentliTheme.scaffoldFrostSigma,
                sigmaY: CentliTheme.scaffoldFrostSigma,
                tileMode: TileMode.decal,
              ),
              child: Transform.scale(
                scale: 1.14,
                child: DecoratedBox(
                  decoration: CentliTheme.scaffoldGradient(dark: dark),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ColoredBox(color: CentliTheme.glassVeil(context, dark: dark)),
        ),
        Scaffold(
          extendBody: extendBody,
          backgroundColor: Colors.transparent,
          appBar: appBar,
          floatingActionButton: floatingActionButton,
          bottomNavigationBar: bottomNavigationBar,
          body: body,
        ),
      ],
    );
  }
}

/// 雾面圆角卡片。
///
/// 半透明叠在已磨砂的页面背景上；不在卡片上再开 [BackdropFilter]，
/// 避免列表里每张卡各糊一遍。弹窗 / 菜单仍走真毛玻璃。
class CentliSoftCard extends StatelessWidget {
  const CentliSoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(CentliSpacing.cardPad),
    this.margin,
    this.onTap,
    this.color,
    this.clipBehavior = Clip.antiAlias,
    this.glass = true,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  /// 玻璃底色覆盖；为 null 时用 [CentliTheme.glassTint]。
  /// 传入不透明颜色即恢复成实色卡片。
  final Color? color;
  final Clip clipBehavior;

  /// 关掉毛玻璃（例如需要完全实色、或嵌在另一个玻璃层里避免重复模糊）。
  final bool glass;

  /// 玻璃投影；流水日组等嵌在渐变上的面板关掉，避免整块「浮」得太实。
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = color ?? CentliTheme.glassTint(context, dark: dark);
    final radius = BorderRadius.circular(CentliTheme.cardRadius);
    // 点了才有 InkWell 的波纹层；Material 自身保持透明，避免盖住玻璃。
    final content = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        // 统一的内边距：所有卡片默认 16，避免 12/14/18/20/24 混用。
        child: Padding(
          padding: padding ?? const EdgeInsets.all(CentliSpacing.cardPad),
          child: child,
        ),
      ),
    );
    if (!glass) {
      return Container(
        margin: margin,
        clipBehavior: clipBehavior,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          boxShadow: (!shadow || dark || color != null)
              ? null
              : CentliTheme.softCardShadow,
        ),
        child: content,
      );
    }
    return CentliGlass(
      margin: margin,
      borderRadius: radius,
      clipBehavior: clipBehavior,
      tint: color,
      blur: false,
      shadow: shadow,
      borderColor: CentliTheme.glassCardBorder(context, dark: dark),
      borderWidth: CentliTheme.glassCardBorderWidth,
      child: content,
    );
  }
}

/// Friendly empty / placeholder block used across list pages.
class CentliEmptyState extends StatelessWidget {
  const CentliEmptyState({
    super.key,
    this.icon,
    this.chromeIcon,
    required this.title,
    this.message,
    this.action,
    this.padding = const EdgeInsets.all(28),
  }) : assert(icon != null || chromeIcon != null);

  final IconData? icon;
  final CentliChromeIconData? chromeIcon;
  final String title;
  final String? message;
  final Widget? action;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (chromeIcon != null)
            CentliChromeIcon(chromeIcon!, size: 56, color: scheme.outline)
          else
            Icon(icon, size: 56, color: scheme.outline),
          const SizedBox(height: CentliSpacing.item + 4),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (message != null && message!.trim().isNotEmpty) ...[
            const SizedBox(height: CentliSpacing.item),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: CentliSpacing.sectionLoose),
            action!,
          ],
        ],
      ),
    );
  }
}

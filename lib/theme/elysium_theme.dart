import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../services/program_theme.dart';
import '../widgets/localized_text.dart';

extension ColorAlpha on Color {
  /// Opacity helper that works on every Flutter version (no deprecations).
  Color fade(double opacity) =>
      withAlpha((opacity.clamp(0.0, 1.0) * 255).round());
}

/// ONE place for the whole look & feel.
///
/// V1.2.4: a plain, team-made look. Rubik font, a solid blue top bar with
/// text tabs, white pages, grey lines, square-ish corners, and big flat
/// colored blocks in the forms.
class Elysium {
  /// The font that comes with the app. A style that replaces one of the theme
  /// has to name it: the website cannot use the fonts of the device, and
  /// without internet the Hebrew of another font is drawn as boxes.
  static const String font = 'Rubik';

  // Brand
  static const Color primary = Color(0xFF0164CC); // logo blue
  static const Color primaryDark = Color(0xFF0A4A99);
  static const Color accent = Color(0xFF0891D1); // second chart series
  static const Color navy = Color(0xFF1E2532); // ink (Leader color)

  // Surfaces (light)
  static const Color bg = Color(0xFFF3F4F6);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surface2 = Color(0xFFE6E8EC);
  static const Color border = Color(0xFFD5D8DE);

  // Text (light)
  static const Color text = Color(0xFF1A1C20);
  static const Color muted = Color(0xFF61666E);

  // Dark mode
  // Dark mode is deep Elysium blue (the logo blue, darkened) (V1.4).
  static const Color darkBg = Color(0xFF041631);
  static const Color darkSurface = Color(0xFF0A2149);
  static const Color darkRaised = Color(0xFF0F2D5E);
  static const Color darkBorder = Color(0xFF1B4485);
  static const Color darkLine = Color(0xFF2D5FA8);
  static const Color darkText = Color(0xFFEAF2FF);
  static const Color darkMuted = Color(0xFFA6C0E6);

  /// The dark-mode colours of the program in use (V2.1): FRC's navy, or
  /// BTJ black for FTC. For widgets that pick a dark colour themselves.
  static bool get _ftcNow => ProgramTheme.instance.isFtc;
  static Color get darkSurfaceNow => _ftcNow ? ftcDarkSurface : darkSurface;
  static Color get darkRaisedNow => _ftcNow ? ftcDarkRaised : darkRaised;
  static Color get darkBorderNow => _ftcNow ? ftcDarkBorder : darkBorder;
  static Color get darkTextNow => _ftcNow ? ftcDarkText : darkText;
  static Color get darkMutedNow => _ftcNow ? ftcDarkMuted : darkMuted;

  /// The top bar in dark mode: the Elysium logo blue, as in light mode.
  static const Color darkBar = primary;
  static const Color darkPrimary = Color(0xFF4C9EFF);
  static const Color darkPrimarySoft = Color(0xFF9CC3F7);
  static const Color darkOnPrimary = Color(0xFF07172E);

  // Status
  static const Color success = Color(0xFF2E9E4F);
  static const Color warning = Color(0xFFC26A06);
  static const Color danger = Color(0xFFD64545);
  static const Color info = Color(0xFF0B6FB8);

  // FTC: Elysium × BTJ #13452 (V2.0). Orange leads (buttons, links); BTJ
  // black for the top bar with a BTJ red edge; BTJ red for headings, tags
  // and Leaders; the Elysium blue as the second color.
  static const Color ftcOrange = Color(0xFFD84315);
  static const Color btjRed = Color(0xFFD7262E);
  static const Color btjRedSoft = Color(0xFFFBE3E4); // tag background
  static const Color btjRedText = Color(0xFFB71C24); // tag text
  static const Color ftcDarkBg = Color(0xFF101010); // BTJ black
  static const Color ftcDarkSurface = Color(0xFF1A1A1A);
  static const Color ftcDarkRaised = Color(0xFF242424);
  static const Color ftcDarkBorder = Color(0xFF3A3A3A);
  static const Color ftcDarkText = Color(0xFFF2F2F2);
  static const Color ftcDarkMuted = Color(0xFFB4B8BE); // BTJ silver
  static const Color ftcDarkPrimary = Color(0xFFFF7043);

  /// BTJ's logo, when the file is in the app (else the name is shown).
  static const String btjLogoAsset = 'assets/images/btj_logo.jpg';

  /// Corner radius for boxes, buttons and fields.
  static const double radius = 4;

  /// Shown in the account menu and on the welcome screen.
  /// The test app is built with a number of its own, like 3.2.0-test.1.
  static const String version =
      String.fromEnvironment('ELYSIUM_TEST_VERSION', defaultValue: '3.3.0');

  static const String iconAsset = 'assets/images/elysium_icon.png';
  static const String iconWhiteAsset = 'assets/images/elysium_icon_white.png';
  static const String fullAsset = 'assets/images/elysium_full.png';
  static const String fullWhiteAsset = 'assets/images/elysium_full_white.png';

  /// Readable text/icon color on top of [c].
  static Color onColor(Color c) =>
      c.computeLuminance() > 0.55 ? text : Colors.white;

  /// The colour of the program in use: FRC's logo blue, or orange for FTC.
  static Color get primaryNow => _ftcNow ? ftcOrange : primary;

  /// The same as a text: lighter in dark mode.
  static Color blueTextOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? (_ftcNow ? ftcDarkPrimary : darkPrimary)
          : primaryNow;

  /// Muted text color of the current theme (FRC or FTC, light or dark).
  static Color mutedOf(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;

  /// FTC role colors: Leader in BTJ red, Scouter in orange.
  static Color ftcRoleColor(String role) =>
      role == 'Leader' ? btjRed : ftcOrange;

  static Color roleColor(String role) {
    switch (role) {
      case 'Leader':
        return navy;
      case 'Strategy':
        return accent;
      default:
        return primary;
    }
  }

  static ThemeData theme() => _build(
        brightness: Brightness.light,
        primary: primary,
        onPrimary: Colors.white,
        secondary: accent,
        background: bg,
        surface: surface,
        raised: surface2,
        border: border,
        text: text,
        muted: muted,
        error: danger,
      );

  static ThemeData darkTheme() => _build(
        brightness: Brightness.dark,
        primary: darkPrimary,
        onPrimary: darkOnPrimary,
        secondary: const Color(0xFF5CC0E8),
        background: darkBg,
        surface: darkSurface,
        raised: darkRaised,
        border: darkBorder,
        text: darkText,
        muted: darkMuted,
        error: const Color(0xFFFF7A7A),
      );

  /// FTC (V2.0): Elysium × BTJ, orange first.
  static ThemeData ftcTheme() => _build(
        brightness: Brightness.light,
        primary: ftcOrange,
        onPrimary: Colors.white,
        secondary: primary,
        background: bg,
        surface: surface,
        raised: surface2,
        border: border,
        text: text,
        muted: muted,
        error: danger,
        brand: ftcOrange,
        bar: ftcDarkBg,
        barEdge: btjRed,
      );

  static ThemeData ftcDarkTheme() => _build(
        brightness: Brightness.dark,
        primary: ftcDarkPrimary,
        onPrimary: const Color(0xFF1A0A00),
        secondary: const Color(0xFF5CA8FF),
        background: ftcDarkBg,
        surface: ftcDarkSurface,
        raised: ftcDarkRaised,
        border: ftcDarkBorder,
        text: ftcDarkText,
        muted: ftcDarkMuted,
        error: const Color(0xFFFF7A7A),
        brand: ftcOrange,
        bar: ftcDarkBg,
        barEdge: btjRed,
      );

  static ThemeData _build({
    required Brightness brightness,
    required Color primary,
    required Color onPrimary,
    required Color secondary,
    required Color background,
    required Color surface,
    required Color raised,
    required Color border,
    required Color text,
    required Color muted,
    required Color error,
    // The solid color of buttons in dark mode (and of the top bar).
    Color brand = Elysium.primary,
    Color? bar,
    Color? barEdge,
  }) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      secondary: secondary,
      onSecondary: onPrimary,
      error: error,
      onError: Colors.white,
      surface: surface,
      onSurface: text,
      onSurfaceVariant: muted,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surface,
      surfaceContainer: raised,
      surfaceContainerHigh: raised,
      surfaceContainerHighest: raised,
      outline: border,
      outlineVariant: border,
      surfaceTint: Colors.transparent,
    );
    final corner = BorderRadius.circular(radius);
    final shape = RoundedRectangleBorder(borderRadius: corner);
    OutlineInputBorder outline(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: corner,
          borderSide: BorderSide(color: c, width: w),
        );
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: font,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: border,
      splashFactory: InkRipple.splashFactory,
      // Fields and answers under the mouse: a light touch of the theme's own
      // color, instead of the grey that Flutter puts over them (V3.2).
      hoverColor: primary.fade(dark ? 0.14 : 0.04),
    );
    final textTheme = base.textTheme.apply(bodyColor: text, displayColor: text);

    return base.copyWith(
      textTheme: textTheme.copyWith(
        titleLarge: textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleMedium:
            textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: bar ?? brand,
        shape: barEdge == null
            ? null
            : Border(bottom: BorderSide(color: barEdge, width: 3)),
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: surface,
          systemNavigationBarDividerColor: border,
          systemNavigationBarIconBrightness:
              dark ? Brightness.light : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(
          fontFamily: font,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: corner,
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        labelStyle: TextStyle(color: muted),
        hintStyle: TextStyle(color: muted.fade(0.7)),
        prefixIconColor: muted,
        suffixIconColor: muted,
        border: outline(border),
        enabledBorder: outline(border),
        focusedBorder: outline(primary, 1.6),
        errorBorder: outline(error),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          // The brand color (Elysium blue / FTC orange) in dark mode too.
          backgroundColor: dark ? brand : primary,
          foregroundColor: dark ? Colors.white : onPrimary,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          textStyle: const TextStyle(
              fontFamily: font, fontWeight: FontWeight.w600, fontSize: 15),
          shape: shape,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: dark ? brand : primary,
          foregroundColor: dark ? Colors.white : onPrimary,
          disabledBackgroundColor: raised,
          disabledForegroundColor: muted,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(64, 48),
          textStyle: const TextStyle(
              fontFamily: font, fontWeight: FontWeight.w600, fontSize: 15),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: BorderSide(color: border),
          minimumSize: const Size(64, 48),
          textStyle: const TextStyle(
              fontFamily: font, fontWeight: FontWeight.w600, fontSize: 15),
          shape: shape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle:
              const TextStyle(fontFamily: font, fontWeight: FontWeight.w600),
          shape: shape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(shape: shape),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.standard,
          minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
          shape: WidgetStatePropertyAll(shape),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
                fontFamily: font, fontWeight: FontWeight.w600, fontSize: 14),
          ),
          side: WidgetStatePropertyAll(BorderSide(color: border)),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? (dark ? brand : primary)
                : surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? (dark ? Colors.white : onPrimary)
                : muted,
          ),
          iconColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? (dark ? Colors.white : onPrimary)
                : muted,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 62,
        indicatorColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected) ? primary : muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? primary : muted,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: Colors.transparent,
        selectedIconTheme: IconThemeData(color: primary),
        unselectedIconTheme: IconThemeData(color: muted),
        selectedLabelTextStyle: TextStyle(
            fontFamily: font, color: primary, fontWeight: FontWeight.w700),
        unselectedLabelTextStyle: TextStyle(
            fontFamily: font, color: muted, fontWeight: FontWeight.w500),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: border,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        titleTextStyle: TextStyle(
          fontFamily: font,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: text,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: corner,
          side: BorderSide(color: border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? raised : text,
        contentTextStyle:
            TextStyle(fontFamily: font, color: dark ? text : Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        side: BorderSide(color: border),
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStatePropertyAll(border),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primary,
        inactiveTrackColor: border,
        thumbColor: primary,
        overlayColor: primary.fade(0.12),
        valueIndicatorColor: dark ? raised : text,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(muted.fade(0.5)),
        trackColor: WidgetStatePropertyAll(raised.fade(0.6)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: border,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? raised : text,
          borderRadius: BorderRadius.circular(4),
        ),
        textStyle: TextStyle(
            fontFamily: font, color: dark ? text : Colors.white, fontSize: 12),
      ),
    );
  }
}

/// Elysium mark. [wordmark] adds "ELYSIUM 1937 / Scouting" beside it.
/// [onDark] forces the white logo; dark mode picks it on its own.
class ElysiumLogo extends StatelessWidget {
  final double size;
  final bool wordmark;
  final bool onDark;

  const ElysiumLogo({
    super.key,
    this.size = 34,
    this.wordmark = true,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context) {
    final white = onDark || Theme.of(context).brightness == Brightness.dark;
    final fg = white ? Colors.white : Elysium.primary;
    final icon = Image.asset(
      white ? Elysium.iconWhiteAsset : Elysium.iconAsset,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.shield_rounded, size: size, color: fg),
    );
    if (!wordmark) return icon;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        SizedBox(width: size * 0.28),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'ELYSIUM 1937',
              style: TextStyle(
                fontSize: size * 0.44,
                height: 1.1,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: white ? Colors.white : Elysium.text,
              ),
            ),
            Text(
              'Scouting',
              style: TextStyle(
                fontSize: size * 0.34,
                height: 1.15,
                fontWeight: FontWeight.w500,
                color: white ? Colors.white70 : Elysium.muted,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Big logo: rabbit + "1937 ELYSIUM" wordmark (as designed by the team).
class ElysiumFullLogo extends StatelessWidget {
  final double height;
  final bool onDark;

  const ElysiumFullLogo({super.key, this.height = 120, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final white = onDark || Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      white ? Elysium.fullWhiteAsset : Elysium.fullAsset,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, __, ___) =>
          ElysiumLogo(size: height * 0.4, onDark: onDark),
    );
  }
}

/// BTJ #13452's logo on its black square. Until the logo file is in the
/// app ([Elysium.btjLogoAsset]) it shows "BTJ" and the number in BTJ red.
class BtjLogo extends StatelessWidget {
  final double size;
  const BtjLogo({super.key, this.size = 34});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Elysium.ftcDarkBg,
        borderRadius: BorderRadius.circular(size * 0.14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        Elysium.btjLogoAsset,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => const FittedBox(
          child: Padding(
            padding: EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'BTJ',
                  style: TextStyle(
                    fontSize: 20,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    color: Elysium.btjRed,
                  ),
                ),
                Text(
                  '13452',
                  style: TextStyle(
                    fontSize: 8,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: Elysium.btjRed,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// FTC logo (V2.0): the Elysium rabbit × the BTJ logo. [named] adds
/// "Elysium × BTJ" (only on the FTC sign-up screens).
class FtcLogo extends StatelessWidget {
  final double size;
  final bool onDark;
  final bool named;

  const FtcLogo({
    super.key,
    this.size = 34,
    this.onDark = false,
    this.named = false,
  });

  static const String name = 'Elysium × BTJ';

  @override
  Widget build(BuildContext context) {
    final white = onDark || Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ElysiumLogo(size: size, wordmark: false, onDark: onDark),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: size * 0.25),
          child: Text(
            '×',
            style: TextStyle(
              fontSize: size * 0.55,
              fontWeight: FontWeight.w600,
              color: white ? Colors.white70 : Elysium.muted,
            ),
          ),
        ),
        BtjLogo(size: size),
        if (named) ...[
          SizedBox(width: size * 0.35),
          Text(
            name,
            style: TextStyle(
              fontSize: size * 0.5,
              fontWeight: FontWeight.w700,
              color: white ? Colors.white : Elysium.text,
            ),
          ),
        ],
      ],
    );
  }
}

/// The top bar of every page. It has the English layout in Hebrew too (V3.2);
/// the page under it, and tabs in [bottom], go in the direction of the language.
class TopBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? leading;
  final double? leadingWidth;
  final bool automaticallyImplyLeading;
  final Widget? title;
  final double? titleSpacing;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final double? toolbarHeight;

  const TopBar({
    super.key,
    this.leading,
    this.leadingWidth,
    this.automaticallyImplyLeading = true,
    this.title,
    this.titleSpacing,
    this.actions,
    this.bottom,
    this.toolbarHeight,
  });

  @override
  Size get preferredSize => Size.fromHeight(
      (toolbarHeight ?? kToolbarHeight) + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: AppBar(
          leading: leading,
          leadingWidth: leadingWidth,
          automaticallyImplyLeading: automaticallyImplyLeading,
          title: title,
          titleSpacing: titleSpacing,
          actions: actions,
          toolbarHeight: toolbarHeight,
          bottom: bottom == null
              ? null
              : PreferredSize(
                  preferredSize: bottom!.preferredSize,
                  child: Directionality(
                    textDirection: Directionality.of(context),
                    child: bottom!,
                  ),
                ),
        ),
      );
}

/// Title of a [TopBar]: small rabbit + title text.
class ElysiumAppBarTitle extends StatelessWidget {
  final String title;
  const ElysiumAppBarTitle(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const ElysiumLogo(size: 26, wordmark: false, onDark: true),
        const SizedBox(width: 10),
        Expanded(child: Text(title, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// Standard box: white, thin border, small corners, no shadow
/// (a real Material Card so ListTile splashes work).
class ElysiumCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry margin;
  final Color? borderColor;
  final Color? color;

  const ElysiumCard({
    super.key,
    required this.child,
    this.padding,
    this.margin = EdgeInsets.zero,
    this.borderColor,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      margin: margin,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: color ?? (dark ? Elysium.darkSurfaceNow : Elysium.surface),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Elysium.radius),
        side: BorderSide(
          color: borderColor ?? (dark ? Elysium.darkBorderNow : Elysium.border),
        ),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

/// A plain heading for a part of a screen, with an optional line under it.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? subtitle;

  const SectionTitle(this.title, {super.key, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: dark ? Elysium.darkTextNow : Elysium.text,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 12.5,
              color: dark ? Elysium.darkMutedNow : Elysium.muted,
            ),
          ),
        ],
      ],
    );
  }
}

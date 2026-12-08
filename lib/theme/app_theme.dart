import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Palet warna ala Discord (light & dark).
@immutable
class DiscordColors extends ThemeExtension<DiscordColors> {
  final Color bg; // background halaman
  final Color surface; // kartu
  final Color surfaceAlt; // input, chip, tile sekunder
  final Color border;
  final Color ink; // teks utama
  final Color muted; // teks sekunder
  final Color faint; // placeholder / ikon pasif
  final Color accent; // blurple
  final Color accentSoft; // latar ikon/chip aksen
  final Color success;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;

  const DiscordColors({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.accentSoft,
    required this.success,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
  });

  static const blurple = Color(0xFF5865F2);

  static const dark = DiscordColors(
    bg: Color(0xFF1E1F22),
    surface: Color(0xFF2B2D31),
    surfaceAlt: Color(0xFF383A40),
    border: Color(0xFF3F4147),
    ink: Color(0xFFF2F3F5),
    muted: Color(0xFFB5BAC1),
    faint: Color(0xFF80848E),
    accent: blurple,
    accentSoft: Color(0x335865F2),
    success: Color(0xFF23A55A),
    warning: Color(0xFFF0B232),
    warningSoft: Color(0x26F0B232),
    danger: Color(0xFFF23F43),
    dangerSoft: Color(0x26F23F43),
  );

  static const light = DiscordColors(
    bg: Color(0xFFF2F3F5),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEBEDEF),
    border: Color(0xFFE3E5E8),
    ink: Color(0xFF060607),
    muted: Color(0xFF4E5058),
    faint: Color(0xFF80848E),
    accent: blurple,
    accentSoft: Color(0x1F5865F2),
    success: Color(0xFF23A55A),
    warning: Color(0xFFC27C0E),
    warningSoft: Color(0x1FF0B232),
    danger: Color(0xFFDA373C),
    dangerSoft: Color(0x1AF23F43),
  );

  @override
  DiscordColors copyWith() => this;

  @override
  DiscordColors lerp(ThemeExtension<DiscordColors>? other, double t) {
    if (other is! DiscordColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return DiscordColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceAlt: l(surfaceAlt, other.surfaceAlt),
      border: l(border, other.border),
      ink: l(ink, other.ink),
      muted: l(muted, other.muted),
      faint: l(faint, other.faint),
      accent: l(accent, other.accent),
      accentSoft: l(accentSoft, other.accentSoft),
      success: l(success, other.success),
      warning: l(warning, other.warning),
      warningSoft: l(warningSoft, other.warningSoft),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
    );
  }
}

extension DiscordColorsX on BuildContext {
  DiscordColors get dc => Theme.of(this).extension<DiscordColors>()!;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

/// Simpan & ubah mode tema (light / dark / system).
class ThemeController {
  ThemeController._();

  static const _key = 'theme_mode';
  static final ValueNotifier<ThemeMode> mode =
      ValueNotifier<ThemeMode>(ThemeMode.dark);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    mode.value = ThemeMode.values.firstWhere(
      (m) => m.name == saved,
      orElse: () => ThemeMode.dark,
    );
  }

  static Future<void> set(ThemeMode value) async {
    mode.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value.name);
  }

  /// Toggle light <-> dark berdasarkan brightness yang sedang tampil.
  static Future<void> toggle(BuildContext context) =>
      set(context.isDark ? ThemeMode.light : ThemeMode.dark);
}

class AppTheme {
  AppTheme._();

  static ThemeData light() => _build(Brightness.light, DiscordColors.light);
  static ThemeData dark() => _build(Brightness.dark, DiscordColors.dark);

  static ThemeData _build(Brightness b, DiscordColors c) {
    final scheme = ColorScheme.fromSeed(
      seedColor: DiscordColors.blurple,
      brightness: b,
    ).copyWith(
      primary: c.accent,
      onPrimary: Colors.white,
      surface: c.surface,
      onSurface: c.ink,
      error: c.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      extensions: [c],
      dividerColor: c.border,
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      splashFactory: InkRipple.splashFactory, // InkSparkle pakai shader, berat di emulator
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: c.ink,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: c.muted),
      ),
      iconTheme: IconThemeData(color: c.muted),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceAlt,
        labelStyle: TextStyle(color: c.muted),
        floatingLabelStyle: TextStyle(color: c.accent),
        prefixIconColor: c.faint,
        suffixIconColor: c.faint,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c.accent, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c.danger, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.accent),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        side: BorderSide(color: c.faint, width: 1.6),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: b == Brightness.dark
            ? const Color(0xFF111214)
            : const Color(0xFF313338),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
    );
  }
}

/// Komponen kecil yang dipakai ulang di semua halaman.

/// Header seksi ala Discord: "INFORMASI AKUN".
class SectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: context.dc.muted,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Kartu grup rounded (tanpa border di dark, border tipis di light).
class DCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;

  const DCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
    this.color,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final radius = BorderRadius.circular(22);
    return Material(
      color: color ?? c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: borderColor != null
            ? BorderSide(color: borderColor!)
            : (context.isDark
                ? BorderSide.none
                : BorderSide(color: c.border)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
  }
}

/// Tombol ganti tema (matahari / bulan) dengan animasi putar.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return IconButton(
      tooltip: dark ? 'Mode terang' : 'Mode gelap',
      onPressed: () => ThemeController.toggle(context),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        transitionBuilder: (child, anim) => RotationTransition(
          turns: Tween<double>(begin: 0.6, end: 1).animate(anim),
          child: FadeTransition(opacity: anim, child: child),
        ),
        child: Icon(
          dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          key: ValueKey(dark),
          color: context.dc.muted,
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

/// Commercial tactical visual system shared across every Tabletop Siege screen.
class SiegeColors {
  const SiegeColors._();

  static const Color bg = Color(0xFF080C14);
  static const Color surface = Color(0xFF101724);
  static const Color card = Color(0xFF151F30);
  static const Color elevated = Color(0xFF1C2940);
  static const Color border = Color(0xFF26344B);
  static const Color borderBright = Color(0xFF3A4E6E);

  static const Color amber = Color(0xFFF59E0B);
  static const Color gold = Color(0xFFFBBF24);
  static const Color emerald = Color(0xFF10B981);
  static const Color mint = Color(0xFF34FFA0);
  static const Color cyan = Color(0xFF38BDF8);
  static const Color crimson = Color(0xFFEF4444);
  static const Color orange = Color(0xFFFF5722);

  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFFCBD5E1);
  static const Color textMuted = Color(0xFF94A3B8);
}

ThemeData buildSiegeTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: SiegeColors.amber,
    brightness: Brightness.dark,
  ).copyWith(
    primary: SiegeColors.amber,
    onPrimary: const Color(0xFF0A0D12),
    secondary: SiegeColors.cyan,
    onSecondary: const Color(0xFF07131A),
    surface: SiegeColors.surface,
    onSurface: SiegeColors.textPrimary,
    error: SiegeColors.crimson,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: SiegeColors.bg,
    colorScheme: scheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: SiegeColors.bg,
      foregroundColor: SiegeColors.textPrimary,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: SiegeColors.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.5,
      ),
    ),
    cardTheme: CardThemeData(
      color: SiegeColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: SiegeColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: SiegeColors.border,
      thickness: 1,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: SiegeColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: SiegeColors.borderBright),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w900,
          letterSpacing: 1.1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: SiegeColors.textPrimary,
        side: const BorderSide(color: SiegeColors.borderBright),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: SiegeColors.amber,
      inactiveTrackColor: SiegeColors.elevated,
      thumbColor: SiegeColors.gold,
      overlayColor: SiegeColors.amber.withValues(alpha: 0.18),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: SiegeColors.surface,
      selectedColor: SiegeColors.amber.withValues(alpha: 0.22),
      side: const BorderSide(color: SiegeColors.border),
      labelStyle: const TextStyle(
        color: SiegeColors.textSecondary,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  );
}

/// Smooth commercial fade + subtle upward slide transition between screens.
Route<T> siegeRoute<T>(Widget page, {RouteSettings? settings}) {
  return PageRouteBuilder<T>(
    settings: settings,
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (_, animation, __, child) {
      final curved =
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.03),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Crisp chamfer-inspired tactical panel with hairline border.
class SiegePanel extends StatelessWidget {
  const SiegePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
    this.backgroundColor,
    this.radius = 12,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final Color? backgroundColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor ?? SiegeColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: borderColor ?? SiegeColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

/// Uppercase section header with crisp amber accent bar.
class SiegeSectionHeader extends StatelessWidget {
  const SiegeSectionHeader(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 14,
          margin: const EdgeInsets.only(right: 8),
          decoration: BoxDecoration(
            color: SiegeColors.amber,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Expanded(
          child: Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: SiegeColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Subtle angled background pattern for pre-game screens (lightweight, zero images).
class SiegeBackdrop extends StatelessWidget {
  const SiegeBackdrop({super.key, required this.child, this.accent});
  final Widget child;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BackdropPainter(accent ?? SiegeColors.amber),
      child: child,
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = SiegeColors.bg,
    );
    // Subtle top-right radial glow.
    final glowRect = Offset.zero & size;
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.7, -0.75),
          radius: 1.05,
          colors: [
            accent.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(glowRect),
    );
    // Minimal precision grid lines.
    final grid = Paint()
      ..color = const Color(0x0DFFFFFF)
      ..strokeWidth = 1;
    const step = 44.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    // Crisp corner brackets.
    final bracket = Paint()
      ..color = accent.withValues(alpha: 0.25)
      ..strokeWidth = 2;
    const m = 14.0;
    const len = 18.0;
    canvas.drawLine(const Offset(m, m), const Offset(m + len, m), bracket);
    canvas.drawLine(const Offset(m, m), const Offset(m, m + len), bracket);
    canvas.drawLine(Offset(size.width - m, m),
        Offset(size.width - m - len, m), bracket);
    canvas.drawLine(Offset(size.width - m, m),
        Offset(size.width - m, m + len), bracket);
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) =>
      oldDelegate.accent != accent;
}

/// Compact pill status badge.
class SiegeBadge extends StatelessWidget {
  const SiegeBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

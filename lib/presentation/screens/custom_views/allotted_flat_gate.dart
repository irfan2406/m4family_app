import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/allotted_units_provider.dart';

/// Stands in for the Custom Views wizard until one of the user's own allotted
/// flats is open (website parity: "Opens at allotment" / "Choose your flat").
/// No property can be picked here other than a flat allotted to this user.
class AllottedFlatGate extends StatelessWidget {
  const AllottedFlatGate({
    super.key,
    required this.access,
    required this.units,
    required this.onOpen,
    required this.onRetry,
  });

  final CustomViewsAccess access;
  final List<Map<String, dynamic>> units;
  final ValueChanged<Map<String, dynamic>> onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    // No card yet: it would flash for users who end up without one.
    if (access == CustomViewsAccess.loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: CircularProgressIndicator.adaptive(
            valueColor: AlwaysStoppedAnimation<Color>(
              M4Theme.loaderGreen(context),
            ),
          ),
        ),
      );
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF141B3A)
            : Colors.white.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: onSurface.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: switch (access) {
        CustomViewsAccess.loading => const SizedBox.shrink(),
        CustomViewsAccess.failed => _message(
          context,
          icon: LucideIcons.wifiOff,
          title: 'COULD NOT LOAD',
          text:
              'We could not check your allotted units. Please check your '
              'connection and try again.',
          child: _retryButton(context),
        ),
        CustomViewsAccess.none => _message(
          context,
          icon: LucideIcons.lock,
          title: 'OPENS AT ALLOTMENT',
          text:
              'Custom Views opens once a unit is allotted to you. Your '
              'allotted flat will appear here to personalise.',
        ),
        CustomViewsAccess.choose || CustomViewsAccess.open => _message(
          context,
          icon: LucideIcons.building2,
          title: 'CHOOSE YOUR FLAT',
          text:
              'Custom Views is for your allotted flats. Choose the one you '
              'would like to personalise.',
          child: Column(
            children: [for (final unit in units) _flatTile(context, unit)],
          ),
        ),
      },
    );
  }

  Widget _message(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String text,
    Widget? child,
  }) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: onSurface.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(icon, size: 26, color: onSurface),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          style: GoogleFonts.gelasio(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            letterSpacing: 1,
            color: onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 13,
            height: 1.6,
            color: onSurface.withValues(alpha: 0.75),
          ),
        ),
        if (child != null) ...[const SizedBox(height: 28), child],
      ],
    );
  }

  Widget _retryButton(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.onSurface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onRetry,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          child: Text(
            'TRY AGAIN',
            style: GoogleFonts.gelasio(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: scheme.surface,
            ),
          ),
        ),
      ),
    );
  }

  Widget _flatTile(BuildContext context, Map<String, dynamic> unit) {
    final scheme = Theme.of(context).colorScheme;
    final project = unit['projectName']?.toString().trim() ?? '';
    final number = unit['unitNumber']?.toString().trim() ?? '';
    final title = [
      if (project.isNotEmpty) project,
      if (number.isNotEmpty) 'Unit $number',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.onSurface.withValues(alpha: 0.1)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onOpen(unit),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.isEmpty ? 'YOUR FLAT' : title.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        allottedUnitSummary(unit),
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: scheme.onSurface.withValues(alpha: 0.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

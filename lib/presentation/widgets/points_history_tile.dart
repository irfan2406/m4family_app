import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/core/utils/points_history.dart';

/// One line of POINT HISTORY. [investor] keeps each portal's own card look
/// (the customer Referral page and the investor one were styled apart).
class PointsHistoryTile extends StatelessWidget {
  const PointsHistoryTile({
    super.key,
    required this.entry,
    required this.investor,
  });

  final PointsEntry entry;
  final bool investor;

  static final _points = NumberFormat('#,##0.##');
  static final _day = DateFormat('dd/MM/yyyy');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = investor
        ? (isDark ? Colors.white : const Color(0xFF0C312B))
        : theme.colorScheme.onSurface;
    final background = investor
        ? (isDark
              ? Colors.white.withValues(alpha: 0.03)
              : const Color(0xFFF4EFE3))
        : theme.cardColor.withValues(alpha: 0.2);
    final border = investor
        ? (isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06))
        : ink.withValues(alpha: 0.05);

    // Deep green would vanish on the dark page.
    final green = isDark ? M4Theme.taglineAccent : const Color(0xFF163A2C);
    final red = investor ? Colors.redAccent : const Color(0xFFC65B46);
    final statusColor = switch (entry.tone) {
      PointsTone.pending =>
        isDark ? const Color(0xFFE3B341) : const Color(0xFF9A6A00),
      PointsTone.approved => green,
      PointsTone.rejected => red,
      PointsTone.neutral => ink.withValues(alpha: 0.72),
    };

    final sign = entry.isDebit ? '-' : '+';
    final date = entry.date;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: ink,
                    fontSize: investor ? 10 : 13,
                    fontWeight: investor ? FontWeight.w600 : FontWeight.w700,
                  ),
                ),
                if (entry.note.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    entry.note,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      color: ink.withValues(alpha: 0.72),
                      fontSize: investor ? 10 : 11,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                if (date != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    _day.format(date),
                    style: GoogleFonts.inter(
                      color: ink.withValues(alpha: 0.72),
                      fontSize: investor ? 10 : 11,
                      fontWeight: investor ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$sign${_points.format(entry.points)}',
                maxLines: 1,
                style: GoogleFonts.inter(
                  color: entry.isDebit ? red : green,
                  fontSize: investor ? 12 : 14,
                  fontWeight: investor ? FontWeight.w600 : FontWeight.w700,
                  fontStyle: investor ? FontStyle.normal : FontStyle.italic,
                ),
              ),
              if (entry.status.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  'STATUS: ${entry.status.toUpperCase()}',
                  maxLines: 1,
                  style: GoogleFonts.inter(
                    color: statusColor,
                    fontSize: 9,
                    fontWeight: entry.tone == PointsTone.neutral
                        ? FontWeight.w600
                        : FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// "SEE ALL HISTORY (12)" under the latest lines on a Referral page.
class PointsSeeAllButton extends StatelessWidget {
  const PointsSeeAllButton({
    super.key,
    required this.count,
    required this.onTap,
    required this.ink,
  });

  final int count;
  final VoidCallback onTap;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'See all point history',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: double.infinity,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ink.withValues(alpha: 0.18)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'SEE ALL HISTORY ($count)',
                  style: GoogleFonts.gelasio(
                    color: ink,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(LucideIcons.chevronRight, size: 14, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

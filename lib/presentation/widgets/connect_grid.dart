import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

/// One cell of [ConnectGrid].
class ConnectGridItem {
  const ConnectGridItem({
    required this.icon,
    required this.title,
    required this.desc,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String desc;
  final VoidCallback onTap;
}

/// "EXPLORE, CONNECT AND ENGAGE WITH US" on the home page: the heading and
/// the card of four cells. One widget for all four portals (guest, customer,
/// partner, investor), so they look the same and cannot drift apart again;
/// each portal passes only what a tap does.
///
/// Responsive: each row is as tall as its tallest cell, so on a narrow phone
/// the text wraps onto more lines instead of being cut with "…" or running
/// out of a fixed-height cell (the old investor grid overflowed at 361dp).
class ConnectGrid extends StatelessWidget {
  const ConnectGrid({
    super.key,
    required this.onExploreProperties,
    required this.onBookViewing,
    required this.onMediaGallery,
    required this.onRegisterInterest,
  });

  final VoidCallback onExploreProperties;
  final VoidCallback onBookViewing;
  final VoidCallback onMediaGallery;
  final VoidCallback onRegisterInterest;

  /// The four cells, in order. The same words in every portal.
  List<ConnectGridItem> get items => [
    ConnectGridItem(
      icon: LucideIcons.building2,
      title: 'EXPLORE PROPERTIES',
      desc: 'Browse our portfolio of properties',
      onTap: onExploreProperties,
    ),
    ConnectGridItem(
      icon: LucideIcons.calendarDays,
      title: 'BOOK A VIEWING',
      desc: 'Schedule a visit to our show apartment',
      onTap: onBookViewing,
    ),
    ConnectGridItem(
      icon: LucideIcons.image,
      title: 'MEDIA GALLERY',
      desc: 'Watch films and view property renders',
      onTap: onMediaGallery,
    ),
    ConnectGridItem(
      icon: LucideIcons.user,
      title: 'REGISTER INTEREST',
      desc: 'Register your interest in our properties',
      onTap: onRegisterInterest,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final cells = items.map((item) => Expanded(child: _Cell(item))).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'EXPLORE,\nCONNECT AND ENGAGE\nWITH US',
          style: GoogleFonts.gelasio(
            fontSize: 30,
            fontWeight: FontWeight.w400,
            height: 1.15,
            color: ink,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 28),
        Container(
          decoration: BoxDecoration(
            // A 3% lift over the page, the same colour on cream and on green.
            color: ink.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: ink.withValues(alpha: 0.08)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            // Plain Rows, not IntrinsicHeight or a fixed-ratio grid: both
            // got the height of wrapping text wrong and cut or overflowed it.
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: cells.sublist(0, 2),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: cells.sublist(2, 4),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.item);

  final ConnectGridItem item;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: item.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icon in a soft bordered circle.
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ink.withValues(alpha: 0.05),
                border: Border.all(color: ink.withValues(alpha: 0.1)),
              ),
              child: Icon(item.icon, color: ink, size: 20),
            ),
            const SizedBox(height: 14),
            Text(
              item.title,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ink,
                letterSpacing: 0.8,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            // Small, light and soft, so it reads as the line under the
            // title. No line limit: on a narrow phone it wraps.
            Text(
              item.desc,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: ink.withValues(alpha: 0.68),
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

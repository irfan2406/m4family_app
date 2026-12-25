import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// PHASE TRACKING as a row of progress rings — one per construction phase,
/// the same in every portal.
///
/// Each phase is a segmented ring (20 segments, filled clockwise from twelve
/// o'clock as the phase advances) with its percentage in the middle, and the
/// phase name and status underneath. Up to four phases share the width
/// equally; with more, the row scrolls sideways and the next ring peeks in.
/// With no phase yet it shows the website's dashed "AWAITING CONSTRUCTION
/// DATA" box instead.
///
/// Built from the progress API's phase records exactly as they arrive, so an
/// admin edit shows as soon as the page reloads them (see
/// `listenForAdminChanges` on each project page).
class PhaseProgressRings extends StatelessWidget {
  const PhaseProgressRings({super.key, required this.phases});

  /// The progress API's phase records (`phaseName` / `name`, `phaseOrder`,
  /// `progressPercent`, `status`).
  final List<Map<String, dynamic>> phases;

  /// Ring segments, as in the reference design.
  static const int segments = 20;

  /// How many rings share the width before the row scrolls.
  static const int _perRow = 4;

  /// Number of filled segments for [percent] (0–100): whole segments, but at
  /// least one as soon as the phase has started, and all of them at 100.
  static int filledSegments(num percent) {
    final p = percent.clamp(0, 100).toDouble();
    if (p <= 0) return 0;
    return math.max(1, (p * segments / 100).floor());
  }

  /// The phase's progress as a whole percentage, 0–100.
  static int percentOf(Map<String, dynamic> phase) {
    final raw = phase['progressPercent'] ?? phase['progress'] ?? 0;
    final n = raw is num ? raw : num.tryParse('$raw') ?? 0;
    return n.round().clamp(0, 100);
  }

  static int _order(Map<String, dynamic> phase) {
    final o = phase['phaseOrder'];
    return o is num ? o.toInt() : int.tryParse('$o') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    // No phases yet: the website's dashed "AWAITING CONSTRUCTION DATA" box.
    if (phases.isEmpty) return const _AwaitingConstructionData();
    // Phase order, as the admin set it; records without one keep their place.
    final sorted = phases.asMap().entries.toList()
      ..sort((a, b) {
        final byOrder = _order(a.value).compareTo(_order(b.value));
        return byOrder != 0 ? byOrder : a.key.compareTo(b.key);
      });
    final ordered = [for (final e in sorted) e.value];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (ordered.length <= _perRow) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final phase in ordered)
                Expanded(
                  child: _PhaseRing(
                    phase: phase,
                    width: width / ordered.length,
                  ),
                ),
            ],
          );
        }
        // More than four: a sideways row, with the fifth ring peeking in so
        // it is clear there is more to see.
        final itemWidth = width / (_perRow + 0.35);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final phase in ordered)
                SizedBox(
                  width: itemWidth,
                  child: _PhaseRing(phase: phase, width: itemWidth),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// What PHASE TRACKING shows before the admin adds any phase, as on the
/// website: a dashed rounded box with "AWAITING CONSTRUCTION DATA" in the
/// middle. The first phase saved in admin replaces it with the rings.
class _AwaitingConstructionData extends StatelessWidget {
  const _AwaitingConstructionData();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF0C312B);
    return CustomPaint(
      painter: _DashedBoxPainter(color: ink.withValues(alpha: 0.2)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 48),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: 0.02),
          borderRadius: BorderRadius.circular(_DashedBoxPainter.radius),
        ),
        child: Text(
          'AWAITING CONSTRUCTION DATA',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
            color: ink.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

/// The 2px dashed outline of [_AwaitingConstructionData] (the web's
/// `border-2 border-dashed`, 40px corners).
class _DashedBoxPainter extends CustomPainter {
  _DashedBoxPainter({required this.color});

  final Color color;

  static const double radius = 40;
  static const double _stroke = 2;
  static const double _dash = 6;
  static const double _gap = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    // Inset by half the stroke so the whole line stays inside the box.
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(_stroke / 2),
          const Radius.circular(radius),
        ),
      );
    final dashes = Path();
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += _dash + _gap) {
        dashes.addPath(metric.extractPath(d, d + _dash), Offset.zero);
      }
    }
    canvas.drawPath(dashes, paint);
  }

  @override
  bool shouldRepaint(_DashedBoxPainter old) => old.color != color;
}

class _PhaseRing extends StatelessWidget {
  const _PhaseRing({required this.phase, required this.width});

  final Map<String, dynamic> phase;

  /// The width this phase has in the row.
  final double width;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF0C312B);
    final pct = PhaseProgressRings.percentOf(phase);
    final name = (phase['phaseName'] ?? phase['name'] ?? 'Phase')
        .toString()
        .trim();
    final status = (phase['status'] ?? 'Upcoming').toString().trim();
    final s = status.toLowerCase();
    final statusColor = s == 'completed'
        ? const Color(0xFF2E7D32)
        : s == 'in progress'
        ? ink
        : ink.withValues(alpha: 0.45);
    // The ring fills its column, leaving a little air between neighbours.
    final ring = math.min(72.0, math.max(40.0, width - 14));

    return Semantics(
      label: '$name, $pct percent, $status',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: ring,
              height: ring,
              // Grows to the new value when an admin edit comes in.
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: pct.toDouble()),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => CustomPaint(
                  painter: SegmentedRingPainter(
                    filled: PhaseProgressRings.filledSegments(value),
                    color: ink,
                    trackColor: ink.withValues(alpha: 0.1),
                  ),
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(ring * 0.16),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$pct%',
                          maxLines: 1,
                          style: GoogleFonts.gelasio(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              name.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                height: 1.3,
                color: ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              status.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 7.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: statusColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A ring of [segments] equal blocks with thin gaps, starting at twelve
/// o'clock: the first [filled] in [color], the rest in [trackColor].
class SegmentedRingPainter extends CustomPainter {
  SegmentedRingPainter({
    required this.filled,
    required this.color,
    required this.trackColor,
    this.segments = PhaseProgressRings.segments,
  });

  final int filled;
  final Color color;
  final Color trackColor;
  final int segments;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    // Band thickness ~11% of the diameter, as in the reference ring.
    final stroke = side * 0.11;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (side - stroke) / 2,
    );
    final step = 2 * math.pi / segments;
    // ~2° gap between blocks.
    final gap = step * 0.11;
    final sweep = step - gap;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    for (var i = 0; i < segments; i++) {
      paint.color = i < filled ? color : trackColor;
      // Centre the gaps around twelve o'clock so the first block starts there.
      final start = -math.pi / 2 + i * step + gap / 2;
      canvas.drawArc(rect, start, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(SegmentedRingPainter old) =>
      old.filled != filled ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.segments != segments;
}

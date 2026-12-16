import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

/// The card row under a home's COMMUNITIES / PROPERTIES / MEDIA tabs, in every
/// portal and on every screen size: one card at a time, filling the width. A
/// swipe moves to the next card and always comes to rest on a whole one, so no
/// part of another picture shows at the edge.
class HomeCardRow extends StatelessWidget {
  const HomeCardRow({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.padding = EdgeInsets.zero,
  });

  final int itemCount;

  /// Builds a [HomeImageCard] (or a widget wrapping one).
  final IndexedWidgetBuilder itemBuilder;

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Outside the scrolling area, so the next card cannot show in it.
      padding: EdgeInsets.only(left: padding.left, right: padding.right),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return SizedBox(
            // The card, its 10 bottom margin (shadow room) and the padding.
            height: HomeImageCard.heightFor(width) + 10 + padding.vertical,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const _OneCardPhysics(parent: BouncingScrollPhysics()),
              padding: EdgeInsets.only(
                top: padding.top,
                bottom: padding.bottom,
              ),
              // Nothing to scroll: let the card's shadow show at the sides.
              clipBehavior: itemCount == 1 ? Clip.none : Clip.hardEdge,
              itemCount: itemCount,
              itemBuilder: (context, index) => _HomeCardSlot(
                width: width,
                gap: index == itemCount - 1 ? 0 : _OneCardPhysics.gap,
                child: Builder(
                  builder: (context) => itemBuilder(context, index),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// [PageScrollPhysics] for cards as wide as the row with a [gap] between them:
/// a swipe settles on a whole card, and the same card stays in place when the
/// row's width changes (rotation, split screen).
class _OneCardPhysics extends ScrollPhysics {
  const _OneCardPhysics({super.parent});

  static const double gap = 16;

  static double _step(ScrollMetrics position) =>
      position.viewportDimension + gap;

  @override
  _OneCardPhysics applyTo(ScrollPhysics? ancestor) =>
      _OneCardPhysics(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (oldPosition.viewportDimension == newPosition.viewportDimension) {
      return super.adjustPositionForNewDimensions(
        oldPosition: oldPosition,
        newPosition: newPosition,
        isScrolling: isScrolling,
        velocity: velocity,
      );
    }
    return (oldPosition.pixels / _step(oldPosition) * _step(newPosition)).clamp(
      newPosition.minScrollExtent,
      newPosition.maxScrollExtent,
    );
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    // Past either end: the parent springs back.
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    var card = position.pixels / _step(position);
    if (velocity < -tolerance.velocity) {
      card -= 0.5;
    } else if (velocity > tolerance.velocity) {
      card += 0.5;
    }
    final target = (card.roundToDouble() * _step(position)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// Hands a [HomeCardRow]'s card width and gap to the [HomeImageCard] inside.
class _HomeCardSlot extends InheritedWidget {
  const _HomeCardSlot({
    required this.width,
    required this.gap,
    required super.child,
  });

  final double width;

  /// Space after the card; none after the last, so it ends at the edge.
  final double gap;

  @override
  bool updateShouldNotify(_HomeCardSlot old) =>
      old.width != width || old.gap != gap;
}

/// The app's image card, in every portal: the homes' Communities / Properties
/// / Media tabs, the Properties list (Ongoing / Upcoming / Completed), the
/// Communities list and a community's Projects. The picture is clean —
/// nothing drawn over it — and beneath it a separate cream panel carries the
/// name, an optional detail line and the round arrow.
///
/// Purely visual: each screen passes its own [image] builder (so its image
/// loading and placeholders stay as they were) and wraps the card in its own
/// tap handling.
class HomeImageCard extends StatelessWidget {
  const HomeImageCard({
    super.key,
    required this.image,
    required this.title,
    this.caption,
    this.tags = const [],
    this.imageBadge,
    this.width = defaultWidth,
    this.margin = const EdgeInsets.only(right: 16, bottom: 10),
    this.panelOpacity = 0.8,
  });

  /// Builds the picture at a given [BoxFit]. The card draws it twice: whole
  /// ([BoxFit.contain], never cropped) and, behind it, blurred and filling the
  /// frame ([BoxFit.cover]) so the sides carry the photo's own colours instead
  /// of empty strips. Same URL, so one download.
  final Widget Function(BoxFit fit) image;

  /// The name in the panel (community, project or media title).
  final String title;

  /// A detail line under the name, with a location pin — a project's
  /// locality. Hidden when null or blank.
  final String? caption;

  /// Small pills beside the caption (e.g. the status, a starting price).
  /// Blank entries are skipped.
  final List<String> tags;

  /// An optional mark in the picture's top-right corner. Only for the Admin
  /// Panel's image-overlay label ("Artistic Impression"), which the admin
  /// switches on and off; nothing else is drawn on the picture.
  final Widget? imageBadge;

  /// The card's width; null fills the available width (list screens). Inside a
  /// [HomeCardRow] the row decides the width and the gap instead.
  final double? width;

  final EdgeInsets margin;

  /// Opacity of the cream name panel. Default 0.8 for every card; a caller can
  /// pass a lower value to make the strip read softer (e.g. community cards).
  final double panelOpacity;

  /// Landscape width of the cards in the homes' horizontal rows.
  static const double defaultWidth = 320;

  /// The slim name panel under the picture.
  static const double panelHeight = 52;

  /// The YouTube layout: the picture is a full-width 16:9 frame (so a 16:9
  /// photo touches both edges with nothing cut off) and the slim panel sits
  /// below it. A [defaultWidth] card's picture is 320 x 180.
  static const double imageHeight = defaultWidth * 9 / 16;
  static const double cardHeight = imageHeight + panelHeight;

  /// The height a home's horizontal list needs: the card plus its 10 bottom
  /// margin (shadow room).
  static const double rowHeight = cardHeight + 10;

  /// The height of a card [cardWidth] wide: its 16:9 picture plus the panel.
  static double heightFor(double cardWidth) => cardWidth * 9 / 16 + panelHeight;

  // App palette.
  static const Color _cream = Color(0xFFF4EFE3);
  static const Color _deepGreen = Color(0xFF0C312B);
  static const Color _green = Color(0xFF155A4F);

  @override
  Widget build(BuildContext context) {
    final slot = context.dependOnInheritedWidgetOfExactType<_HomeCardSlot>();
    final fixed = slot?.width ?? width;
    final card = fixed != null
        ? _card(fixed)
        : LayoutBuilder(
            builder: (context, constraints) => _card(constraints.maxWidth),
          );
    return Container(
      width: fixed,
      margin: slot == null
          ? margin
          : EdgeInsets.only(right: slot.gap, bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: card,
    );
  }

  Widget _card(double cardWidth) {
    final captionText = caption?.trim() ?? '';
    final pills = tags.map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
    final hasDetails = captionText.isNotEmpty || pills.isNotEmpty;

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: cardWidth,
            // A 16:9 frame, full width.
            height: cardWidth * 9 / 16,
            // The whole photo, never cropped. A 16:9 photo fills the frame
            // edge to edge; one of another shape is still shown whole, over a
            // blurred, filling copy of itself instead of empty strips.
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRect(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: 18,
                      sigmaY: 18,
                      tileMode: TileMode.mirror,
                    ),
                    child: image(BoxFit.cover),
                  ),
                ),
                // A light shade so the sharp photo stands off the blur.
                const ColoredBox(color: Color(0x26000000)),
                image(BoxFit.contain),
                if (imageBadge != null)
                  Positioned(top: 14, right: 14, child: imageBadge!),
              ],
            ),
          ),
          Container(
            height: panelHeight,
            // Translucent cream so the name strip reads clearly softer against
            // the page behind it (same in every portal — one shared card). The
            // dark-green title/caption stay legible.
            color: _cream.withValues(alpha: panelOpacity),
            padding: const EdgeInsets.only(left: 18, right: 9),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.gelasio(
                          color: _deepGreen,
                          fontSize: hasDetails ? 15.5 : 18,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.3,
                          height: 1.15,
                        ),
                      ),
                      if (hasDetails) ...[
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (captionText.isNotEmpty)
                              Flexible(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      LucideIcons.mapPin,
                                      size: 10,
                                      color: _green,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        captionText.toUpperCase(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          color: _green,
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            for (var i = 0; i < pills.length; i++) ...[
                              if (captionText.isNotEmpty || i > 0)
                                const SizedBox(width: 8),
                              Flexible(child: _pill(pills[i])),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 34,
                  height: 34,
                  decoration: const BoxDecoration(
                    color: _deepGreen,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.arrowRight,
                    color: _cream,
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: _green.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(
          color: _deepGreen,
          fontSize: 7.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

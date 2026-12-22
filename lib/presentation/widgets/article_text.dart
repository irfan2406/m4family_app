import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Long-form body copy for the app's articles — community/project overviews,
/// Who We Are, and the like.
///
/// Two things every article gets, consistently:
///  1. Clean, left-aligned body copy with even single spacing between words.
///     (Plain justify was tried but, on a narrow phone column, it stretched
///     the spaces to reach the right edge and left big gaps between words.
///     [ArticleText.balancedJustify] is the opt-in alternative: edge to edge
///     without the gaps.)
///  2. A **Read more / Read less** toggle whenever the copy is taller than
///     [collapsedLines] (default 4). Short copy shows in full with no toggle.
///
/// Measuring with a [TextPainter] against the real width is what decides
/// whether the toggle is needed, so it never appears on text that already fits.
///
/// The copy is normalised first: soft line breaks (a single `\n` the admin
/// typed mid-sentence) become spaces so each justified line fills with words,
/// while blank-line paragraph breaks are kept. Without this, a forced short
/// line — e.g. "…it's experienced." on its own — gets stretched to full width
/// and leaves large gaps between the words.
String _normalizeArticle(String raw) {
  return raw
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      // Split on blank-line paragraph breaks.
      .split(RegExp(r'\n[ \t]*\n+'))
      // Inside a paragraph, collapse every run of whitespace to one space.
      .map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((p) => p.isNotEmpty)
      .join('\n\n');
}

/// Balanced justification: the most a line may add between two letters, and
/// on top of a normal space. Every line spends the same share of both
/// (see `_balancedLines`), so all lines keep one even texture: letter spacing
/// moves by a fraction of a point, word spacing carries the rest. A line that
/// would need more than these allow is filled only as far as they go.
const double _kMaxExtraLetterSpacing = 0.4;
const double _kMaxExtraWordSpacing = 2.5;

/// …and the most a line may tighten, so it can take one more word when that
/// lands nearer the edge than breaking early would (the lines are broken
/// here, not by the plain wrapper, for exactly this choice).
const double _kMaxShrinkLetterSpacing = 0.15;
const double _kMaxShrinkWordSpacing = 1.0;

/// One laid-out line of a [ArticleText.balancedJustify] paragraph.
class _ArticleLine {
  const _ArticleLine({
    required this.text,
    required this.rest,
    required this.letterSpacing,
    required this.wordSpacing,
    required this.paragraph,
    this.fits = true,
    this.full = false,
    this.splitsWord = false,
  });

  /// The words on this line.
  final String text;

  /// This line and everything after it in the paragraph, for the collapsed
  /// view's ellipsis.
  final String rest;

  /// Extra spacing that fills this line to the right edge.
  final double letterSpacing;
  final double wordSpacing;

  /// Index of the paragraph the line belongs to.
  final int paragraph;

  /// False for a single word wider than the column even when tightened (a
  /// long link): that line wraps normally instead of running off the edge.
  final bool fits;

  /// True when the line is set exactly to the measure (not a paragraph's
  /// last line, and within the spacing limits).
  final bool full;

  /// True when the line ends inside a word split across lines
  /// ([ArticleText.evenBlock]'s last resort).
  final bool splitsWord;
}

/// [ArticleText.evenBlock]: the narrowest measure tried, as a share of the
/// available width.
const double _kEvenBlockMinShare = 0.75;

/// [ArticleText.evenBlock]: the opening-up limits tried, as multiples of the
/// normal ones, smallest first. A narrow card column often cannot take one
/// line length within the normal limits (a long word forces a short line);
/// the smallest raise that can is used, so only a card that needs wider
/// spacing gets it — at most 2x: beyond that the gaps read as holes (the
/// "Touch" pillar needed 3.5x), so such copy has a long word split instead
/// (see [ArticleText.evenBlock]). Tightening is never raised: words would
/// touch.
const List<double> _kEvenBlockLimitScales = [1.0, 1.25, 1.5, 1.75, 2.0];

/// [ArticleText.evenBlock]'s last resort: what a split word costs in the
/// line breaking, so lines break between words whenever that is as good.
const double _kHyphenPenalty = 1.0;

/// Prefixes a long word may be split after. The short ones only before a
/// consonant ("re-lationships", never "re-ality").
const List<String> _kHyphenPrefixes = [
  'trans', 'inter', 'under', 'over', 'con', 'com', 'dis', 'pre', //
  'ex', 'in', 'im', 're', 'de', 'un',
];
const Set<String> _kShortPrefixes = {'ex', 'in', 'im', 're', 'de', 'un'};

/// Endings a long word may be split before, by how the split sits:
/// - [_kSuffixesPlain]: right before the ending ("connec-tions",
///   "build-ing");
/// - [_kSuffixesAfterT]: before it, or one letter earlier after a "t"
///   ("authentic-ity", "iden-tity");
/// - [_kSuffixesTakeConsonant]: the consonant before goes with the ending
///   ("confi-dence", "experi-ence").
/// A doubled consonant before any ending is split between ("run-ning",
/// "excel-lence").
const List<String> _kSuffixesPlain = [
  'tions', 'tion', 'sions', 'sion', 'ments', 'ment', 'nesses', 'ness', //
  'ships', 'ship', 'fully', 'ful', 'less', 'ings', 'ing', 'ables', 'able',
];
const List<String> _kSuffixesAfterT = ['ities', 'ity'];
const List<String> _kSuffixesTakeConsonant = [
  'ences',
  'ence',
  'ances',
  'ance',
  'ible',
  'ously',
  'ous',
  'ively',
  'ive',
];

/// Where [ArticleText.evenBlock] may split a long word, as a last resort:
/// the word's parts in order (joined, they give the word back). Only safe
/// points — after a hyphen the word already has ("buyer-" / "first"),
/// between a doubled consonant ("con-nections"), after a common prefix or
/// before a common ending — and every part keeps at least two letters (the
/// last at least three). Words under seven letters, and words with digits
/// or marks inside, stay whole.
List<String> _hyphenParts(String word) {
  if (word.contains('-')) {
    final parts = <String>[];
    var start = 0;
    for (var i = 0; i < word.length - 1; i++) {
      if (word[i] == '-' && i > start) {
        parts.add(word.substring(start, i + 1));
        start = i + 1;
      }
    }
    parts.add(word.substring(start));
    return parts;
  }
  final m = RegExp(r'^([^A-Za-z]*)([A-Za-z]+)([^A-Za-z]*)$').firstMatch(word);
  if (m == null) return [word];
  final lead = m.group(1)!;
  final core = m.group(2)!;
  final tail = m.group(3)!;
  if (core.length < 7) return [word];
  final lower = core.toLowerCase();
  const vowels = 'aeiouy';
  bool consonant(int i) => !vowels.contains(lower[i]);
  bool doubled(int c) =>
      c >= 2 && lower[c - 1] == lower[c - 2] && consonant(c - 1);
  final cuts = <int>{};
  for (final pre in _kHyphenPrefixes) {
    final c = pre.length;
    if (!lower.startsWith(pre) || lower.length - c < 4) continue;
    if (_kShortPrefixes.contains(pre) && !consonant(c)) continue;
    cuts.add(c);
  }
  void ending(String suf, int Function(int c) place) {
    if (!lower.endsWith(suf) || lower.length - suf.length < 4) return;
    var c = lower.length - suf.length;
    c = doubled(c) ? c - 1 : place(c);
    cuts.add(c);
  }

  for (final suf in _kSuffixesPlain) {
    ending(suf, (c) => c);
  }
  for (final suf in _kSuffixesAfterT) {
    ending(suf, (c) => lower[c - 1] == 't' ? c - 1 : c);
  }
  for (final suf in _kSuffixesTakeConsonant) {
    ending(suf, (c) => consonant(c - 1) ? c - 1 : c);
  }
  for (var c = 2; c < lower.length - 2; c++) {
    if (lower[c - 1] == lower[c] && consonant(c)) cuts.add(c);
  }
  final kept = <int>[];
  var last = 0;
  for (final c in cuts.toList()..sort()) {
    if (c - last >= 2 && core.length - c >= 3) {
      kept.add(c);
      last = c;
    }
  }
  if (kept.isEmpty) return [word];
  final parts = <String>[];
  var s = 0;
  for (final c in kept) {
    parts.add(core.substring(s, c));
    s = c;
  }
  parts.add(core.substring(s));
  parts[0] = lead + parts[0];
  parts[parts.length - 1] = parts.last + tail;
  return parts;
}

class ArticleText extends StatefulWidget {
  const ArticleText({
    super.key,
    required this.text,
    required this.style,
    required this.linkColor,
    this.collapsedLines = 4,
    this.textAlign = TextAlign.start,
    this.paragraphGap,
    this.balancedJustify = false,
    this.evenBlock = false,
  });

  /// The article copy (may contain its own paragraph breaks).
  final String text;

  /// The body text style.
  final TextStyle style;

  /// The "Read more" / "Read less" colour.
  final Color linkColor;

  /// How many lines to show before the toggle collapses the rest.
  final int collapsedLines;

  /// Start-aligned by default. [TextAlign.justify] runs each line edge to
  /// edge; the last line of every paragraph stays start-aligned.
  final TextAlign textAlign;

  /// Height of the space between paragraphs. Null keeps a full blank text
  /// line (one line-height); a value draws that blank line at this height
  /// instead, for a tighter gap.
  final double? paragraphGap;

  /// Lines run edge to edge without widening the gaps between words: each
  /// line is filled mostly with fractional letter spacing and only a little
  /// word spacing (see [_kMaxExtraLetterSpacing] / [_kMaxExtraWordSpacing]).
  /// The last line of every paragraph keeps its natural spacing; it sits at
  /// the start, or in the middle when [textAlign] is [TextAlign.center] (for
  /// centred copy). Otherwise overrides [textAlign].
  final bool balancedJustify;

  /// With [balancedJustify] and [TextAlign.center], for a narrow column
  /// (e.g. a card): a centred block whose lines — the last too — all start
  /// at its start, and all but a paragraph's last share one length. The
  /// measure is narrowed (down to [_kEvenBlockMinShare] of the width) until
  /// each of those lines can be set to it within the small spacing limits;
  /// when no measure can, the opening-up limits are raised a step at a time
  /// ([_kEvenBlockLimitScales], at most 2x) — the smallest raise that gives
  /// equal lines. Copy that would need more has a long word split at a safe
  /// point ("con-" / "nections"; [_hyphenParts]) — as few as possible — and
  /// only if even that cannot give equal lines keeps the normal spacing
  /// with a few short lines. Without [evenBlock], a line that cannot reach
  /// the full width stays short and centred.
  final bool evenBlock;

  /// The height a [balancedJustify] [ArticleText] takes for [text] at
  /// [maxWidth], shown in full (no Read more): the same line breaks and the
  /// same per-line spacing it draws with, measured line by line. For a
  /// parent that must size a box to fit it, e.g. equal-height cards.
  ///
  /// [inheritedStyle] is the [DefaultTextStyle] where the text will sit: a
  /// drawn line takes from it whatever [style] leaves unset (its line height,
  /// say), so the measure must too.
  static double balancedHeight(
    String text, {
    required TextStyle style,
    required double maxWidth,
    TextDirection direction = TextDirection.ltr,
    TextScaler textScaler = TextScaler.noScaling,
    TextAlign textAlign = TextAlign.start,
    double? paragraphGap,
    TextStyle? inheritedStyle,
    bool evenBlock = false,
  }) {
    // What a drawn line's Text resolves to: the inherited style under ours.
    final drawn = inheritedStyle?.merge(style) ?? style;
    final normal = _normalizeArticle(text);
    if (normal.isEmpty || maxWidth <= 0) return 0;
    final layout = _ArticleTextState._layoutLines(
      normal.split('\n\n'),
      maxWidth,
      direction,
      textScaler,
      style,
      textAlign == TextAlign.center,
      evenBlock,
    );
    final lines = layout.lines;
    final gap = paragraphGap ?? (style.fontSize ?? 14) * (style.height ?? 1.0);
    var height = 0.0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (i > 0 && line.paragraph != lines[i - 1].paragraph) height += gap;
      // As drawn: a fitting line on one line with its own spacing; a word
      // too wide for the column wraps at the natural spacing.
      final painter = TextPainter(
        text: TextSpan(
          text: line.text,
          style: line.fits
              ? drawn.copyWith(
                  letterSpacing:
                      (style.letterSpacing ?? 0) + line.letterSpacing,
                  wordSpacing: (style.wordSpacing ?? 0) + line.wordSpacing,
                )
              : drawn,
        ),
        textDirection: direction,
        textScaler: textScaler,
        maxLines: line.fits ? 1 : null,
        // (a too-wide word wraps within the block it is drawn in)
      )..layout(maxWidth: line.fits ? double.infinity : layout.measure);
      height += painter.height;
      painter.dispose();
    }
    return height;
  }

  /// Whether an [evenBlock] layout of [text] at [maxWidth] sets every line
  /// but each paragraph's last to one length within its spacing limits. For
  /// a parent choosing room for the text, e.g. a card's side padding.
  static bool evenBlockIsEven(
    String text, {
    required TextStyle style,
    required double maxWidth,
    TextDirection direction = TextDirection.ltr,
    TextScaler textScaler = TextScaler.noScaling,
    bool allowHyphens = true,
  }) {
    final normal = _normalizeArticle(text);
    if (normal.isEmpty) return true;
    if (maxWidth <= 0) return false;
    return _ArticleTextState._evenBlockLines(
      normal.split('\n\n'),
      maxWidth,
      direction,
      textScaler,
      style,
      hyphenation: allowHyphens,
    ).even;
  }

  @override
  State<ArticleText> createState() => _ArticleTextState();
}

class _ArticleTextState extends State<ArticleText> {
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.dispose();
  }

  /// A font that arrives after the lines were laid out (Google Fonts are
  /// fetched at runtime) changes every width: lay them out again, rather
  /// than keep spacing worked out with the fallback font.
  void _fontsChanged() {
    if (mounted) setState(() => _linesKey = null);
  }

  /// The last balanced layout and what it was computed for: breaking the
  /// lines measures every word, so it is redone only when the copy, width,
  /// style or direction changes — not on every rebuild (e.g. Read more).
  Object? _linesKey;
  List<_ArticleLine> _lines = const [];

  /// The measure [_lines] are set to (the full width, or an
  /// [ArticleText.evenBlock]'s narrower block).
  double _measure = 0;

  /// The normalised copy as one span. With [ArticleText.paragraphGap] set, the
  /// blank line between paragraphs is drawn from a small, fixed-height newline
  /// (a blank line takes the height of the text on it), so the gap shrinks
  /// while each paragraph keeps the body style and its own line breaks.
  TextSpan _articleSpan(String text) {
    final gap = widget.paragraphGap;
    if (gap == null) return TextSpan(text: text, style: widget.style);
    final paragraphs = text.split('\n\n');
    final gapStyle = widget.style.copyWith(fontSize: gap, height: 1.0);
    return TextSpan(
      style: widget.style,
      children: [
        for (var i = 0; i < paragraphs.length; i++) ...[
          if (i > 0) ...[
            const TextSpan(text: '\n'),
            TextSpan(text: '\n', style: gapStyle),
          ],
          TextSpan(text: paragraphs[i]),
        ],
      ],
    );
  }

  /// Breaks every paragraph into lines and works out the spacing that carries
  /// each line (bar a paragraph's last) exactly to [maxWidth].
  ///
  /// The breaks are chosen for the whole paragraph at once (the Knuth–Plass
  /// idea): of every way to break it, the one whose lines need the smallest
  /// adjustments. Each line then reaches the edge by opening up within
  /// [_kMaxExtraLetterSpacing] / [_kMaxExtraWordSpacing] or tightening within
  /// [_kMaxShrinkLetterSpacing] / [_kMaxShrinkWordSpacing]. Breaking word by
  /// word instead left a line well short whenever a long word came next.
  ///
  /// Static (given the [style] and whether the copy is [centred]) so that
  /// [ArticleText.balancedHeight] measures with exactly the same breaks.
  static List<_ArticleLine> _balancedLines(
    List<String> paragraphs,
    double maxWidth,
    TextDirection direction,
    TextScaler scaler,
    TextStyle style,
    bool centred, [
    Map<String, double>? widthCache,
    double limitScale = 1.0,
    bool hyphenate = false,
  ]) {
    // The opening-up limits, raised by [limitScale] only when
    // [_evenBlockLines] cannot set every line to one length within the
    // normal ones. The tightening limits never change (words would touch).
    final maxLetter = _kMaxExtraLetterSpacing * limitScale;
    final maxWord = _kMaxExtraWordSpacing * limitScale;
    const shrinkLetter = _kMaxShrinkLetterSpacing;
    const shrinkWord = _kMaxShrinkWordSpacing;
    // Measured at the phone's text size, as the lines are drawn: measuring
    // at 1.0 let lines run past the edge with a larger system font.
    double layoutWidth(String s) => (TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout()).width;
    // [widthCache]: one cache across the measures [_evenBlockLines] tries.
    double measure(String s) => widthCache == null
        ? layoutWidth(s)
        : widthCache.putIfAbsent(s, () => layoutWidth(s));
    // A hair of slack so rounding can never push a line past the edge.
    final target = maxWidth - 0.5;
    final space = measure('x x') - measure('xx');

    final lines = <_ArticleLine>[];
    final hyphenWidth = hyphenate ? measure('-') : 0.0;
    for (var p = 0; p < paragraphs.length; p++) {
      // The pieces lines are built from: whole words, or — with [hyphenate]
      // — the parts a long word may be split into ([_hyphenParts]).
      // wordEnd[k]: tokens[k] ends a word (a space follows it). Without
      // [hyphenate] every token is a whole word, as it always was.
      final tokens = <String>[];
      final wordEnd = <bool>[];
      for (final word in paragraphs[p].split(' ')) {
        final parts = hyphenate ? _hyphenParts(word) : [word];
        for (var k = 0; k < parts.length; k++) {
          tokens.add(parts[k]);
          wordEnd.add(k == parts.length - 1);
        }
      }
      final n = tokens.length;
      final widths = [for (final t in tokens) measure(t)];

      // A line ending at token j splits a word when that token does not end
      // one; a hyphen is then added, unless the part already ends in one
      // ("buyer-" of "buyer-first").
      bool splitsWord(int j) => !wordEnd[j - 1];
      bool addsHyphen(int j) => splitsWord(j) && !tokens[j - 1].endsWith('-');
      String lineText(int i, int j) {
        final b = StringBuffer();
        for (var k = i; k < j; k++) {
          b.write(tokens[k]);
          if (k < j - 1 && wordEnd[k]) b.write(' ');
        }
        if (addsHyphen(j)) b.write('-');
        return b.toString();
      }

      // Cost of setting tokens [i, j) on one line: the squared share of the
      // allowed adjustment it needs. A line that needs more than the limits
      // allow is still possible (it is then only partly filled) but costs
      // heavily, so it is chosen only when nothing better exists. A split
      // word adds [_kHyphenPenalty].
      double lineCost(int i, int j) {
        var natural = addsHyphen(j) ? hyphenWidth : 0.0;
        var chars = addsHyphen(j) ? 1 : 0;
        var spaces = 0;
        for (var k = i; k < j; k++) {
          natural += widths[k];
          chars += tokens[k].length;
          if (k < j - 1 && wordEnd[k]) spaces++;
        }
        natural += space * spaces;
        chars += spaces;
        final split = splitsWord(j) ? _kHyphenPenalty : 0.0;
        final delta = target - natural;
        final isLast = j == n;
        if (delta < 0) {
          final shrink = chars * shrinkLetter + spaces * shrinkWord;
          final ratio = shrink > 0 ? -delta / shrink : double.infinity;
          // Too wide even when tightened: only a lone word may do that.
          if (ratio > 1) return j - i == 1 ? 1e6 : double.infinity;
          return ratio * ratio + split;
        }
        if (isLast) return 0; // A paragraph's last line is never stretched.
        final stretch = chars * maxLetter + spaces * maxWord;
        final ratio = stretch > 0 ? delta / stretch : 1e3;
        return (ratio <= 1 ? ratio * ratio : 1e3 * ratio * ratio) + split;
      }

      // best[j] = lowest total cost of setting words [0, j).
      final best = List<double>.filled(n + 1, double.infinity);
      final from = List<int>.filled(n + 1, 0);
      best[0] = 0;
      for (var j = 1; j <= n; j++) {
        for (var i = j - 1; i >= 0; i--) {
          if (best[i] == double.infinity) continue;
          final cost = lineCost(i, j);
          if (cost == double.infinity) break; // Longer lines only get wider.
          final total = best[i] + cost;
          if (total < best[j]) {
            best[j] = total;
            from[j] = i;
          }
        }
      }
      final breaks = <int>[];
      for (var j = n; j > 0; j = from[j]) {
        breaks.add(j);
      }
      final spans = <(int, int)>[];
      var start = 0;
      for (final end in breaks.reversed) {
        spans.add((start, end));
        start = end;
      }

      for (var i = 0; i < spans.length; i++) {
        final (lineStart, lineEnd) = spans[i];
        final text = lineText(lineStart, lineEnd);
        final spaces = ' '.allMatches(text).length;
        final isLast = i == spans.length - 1;
        final delta = target - measure(text);
        final fits =
            delta + text.length * shrinkLetter + spaces * shrinkWord >= 0;
        // Letters and spaces take the same share of their limits, so every
        // line keeps the same texture (no airy line next to a tight one).
        var letter = 0.0;
        var word = 0.0;
        final capacity = text.length * maxLetter + spaces * maxWord;
        // Centred copy: a line the limits cannot carry to the edge keeps its
        // natural spacing and is centred, instead of being opened up and
        // still falling short (wider gaps for nothing).
        final centredShort = centred && delta > capacity;
        if (fits && delta > 0 && !isLast && !centredShort) {
          final share = (delta / capacity).clamp(0.0, 1.0);
          letter = share * maxLetter;
          word = spaces > 0 ? share * maxWord : 0;
        } else if (fits && delta < 0) {
          // Tighten (any line, the last included) just enough to fit.
          final capacity = text.length * shrinkLetter + spaces * shrinkWord;
          final share = (-delta / capacity).clamp(0.0, 1.0);
          letter = -share * shrinkLetter;
          word = spaces > 0 ? -share * shrinkWord : 0;
        }
        lines.add(
          _ArticleLine(
            text: text,
            rest: lineText(lineStart, n),
            letterSpacing: letter,
            wordSpacing: word,
            paragraph: p,
            fits: fits,
            // Set to the measure: tightened to it, or opened up to it within
            // the limits.
            full: !isLast && fits && delta <= capacity,
            splitsWord: splitsWord(lineEnd),
          ),
        );
      }
    }
    return lines;
  }

  /// [ArticleText.evenBlock]: the widest measure, from [maxWidth] down to
  /// [_kEvenBlockMinShare] of it, at which every line but each paragraph's
  /// last reaches the measure within the spacing limits, so all of them
  /// share one length. When none does even at the largest raise, the copy
  /// keeps the normal spacing: the measure (at the normal limits) with the
  /// fewest short lines. Returns the lines and the measure — the block's
  /// width, which the lines start against.
  ///
  /// With [hyphenation], whole words are tried first (every limit, every
  /// measure); only when they cannot give equal lines may a long word be
  /// split ([_hyphenParts]) — the last resort, at the normal limits first.
  static ({List<_ArticleLine> lines, double measure, bool even})
  _evenBlockLines(
    List<String> paragraphs,
    double maxWidth,
    TextDirection direction,
    TextScaler scaler,
    TextStyle style, {
    bool hyphenation = true,
  }) {
    final cache = <String, double>{};
    // Every line set out at one measure and spacing; null when one of its
    // words would have to wrap inside the measure.
    List<_ArticleLine>? layOut(double measure, double scale, bool split) {
      final lines = _balancedLines(
        paragraphs,
        measure,
        direction,
        scaler,
        style,
        true,
        cache,
        scale,
        split,
      );
      // Never narrower than a word: it would have to wrap mid-word.
      if (measure < maxWidth && lines.any((l) => !l.fits)) return null;
      return lines;
    }

    int shortLines(List<_ArticleLine> lines) {
      var short = 0;
      for (var i = 0; i < lines.length; i++) {
        final paragraphEnd =
            i == lines.length - 1 ||
            lines[i + 1].paragraph != lines[i].paragraph;
        if (!paragraphEnd && !lines[i].full) short++;
      }
      return short;
    }

    // Whole words: the normal limits first, raised a step at a time only
    // when no measure in range sets every line to one length — so the
    // spacing stays as small as equal lines allow. Meanwhile keep the
    // fallback: normal spacing, fewest short lines, widest measure.
    List<_ArticleLine>? best;
    var bestMeasure = maxWidth;
    var fewestShort = -1;
    for (final scale in _kEvenBlockLimitScales) {
      for (
        var measure = maxWidth;
        measure >= maxWidth * _kEvenBlockMinShare;
        measure -= 1
      ) {
        final lines = layOut(measure, scale, false);
        if (lines == null) continue;
        final short = shortLines(lines);
        if (short == 0) return (lines: lines, measure: measure, even: true);
        if (scale == 1.0 && (best == null || short < fewestShort)) {
          best = lines;
          bestMeasure = measure;
          fewestShort = short;
        }
      }
    }

    // Last resort: split long words — the layout with the fewest splits,
    // then the smallest spacing, then the widest measure.
    if (hyphenation) {
      List<_ArticleLine>? split;
      var splitMeasure = maxWidth;
      var fewestSplits = -1;
      search:
      for (final scale in _kEvenBlockLimitScales) {
        for (
          var measure = maxWidth;
          measure >= maxWidth * _kEvenBlockMinShare;
          measure -= 1
        ) {
          final lines = layOut(measure, scale, true);
          if (lines == null || shortLines(lines) != 0) continue;
          final splits = lines.where((l) => l.splitsWord).length;
          if (split == null || splits < fewestSplits) {
            split = lines;
            splitMeasure = measure;
            fewestSplits = splits;
            // Whole words could not do it: one split is the least there is.
            if (splits <= 1) break search;
          }
        }
      }
      if (split != null) {
        return (lines: split, measure: splitMeasure, even: true);
      }
    }
    return (
      lines:
          best ??
          _balancedLines(paragraphs, maxWidth, direction, scaler, style, true),
      measure: bestMeasure,
      even: false,
    );
  }

  /// The lines a [balancedJustify] layout draws, and the measure they are
  /// set to: [_evenBlockLines] for an [ArticleText.evenBlock] centred block,
  /// else [_balancedLines] at the full width.
  static ({List<_ArticleLine> lines, double measure}) _layoutLines(
    List<String> paragraphs,
    double maxWidth,
    TextDirection direction,
    TextScaler scaler,
    TextStyle style,
    bool centred,
    bool evenBlock,
  ) {
    if (evenBlock && centred) {
      final even = _evenBlockLines(
        paragraphs,
        maxWidth,
        direction,
        scaler,
        style,
      );
      return (lines: even.lines, measure: even.measure);
    }
    return (
      lines: _balancedLines(
        paragraphs,
        maxWidth,
        direction,
        scaler,
        style,
        centred,
      ),
      measure: maxWidth,
    );
  }

  /// The link draws as before; its tap area is 48dp tall (12 above, the
  /// 21dp link, 15 below), as small text is hard to hit.
  Widget _readMoreToggle() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _expanded = !_expanded),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 12, 0, 15),
        child: Container(
          padding: const EdgeInsets.only(bottom: 2),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: widget.linkColor.withValues(alpha: 0.4),
              ),
            ),
          ),
          child: Text(
            _expanded ? 'Read less' : 'Read more',
            style: GoogleFonts.inter(
              color: widget.linkColor,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBalanced(String text, TextDirection direction) {
    final paragraphs = text.split('\n\n');
    final lineHeight =
        (widget.style.fontSize ?? 14) * (widget.style.height ?? 1.0);
    final gap = widget.paragraphGap ?? lineHeight;
    final baseLetter = widget.style.letterSpacing ?? 0;
    final baseWord = widget.style.wordSpacing ?? 0;
    final centred = widget.textAlign == TextAlign.center;

    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final key = Object.hash(
          text,
          constraints.maxWidth,
          widget.style,
          direction,
          widget.textAlign,
          scaler,
          widget.evenBlock,
        );
        if (key != _linesKey) {
          final layout = _layoutLines(
            paragraphs,
            constraints.maxWidth,
            direction,
            scaler,
            widget.style,
            centred,
            widget.evenBlock,
          );
          _lines = layout.lines;
          _measure = layout.measure;
          _linesKey = key;
        }
        final lines = _lines;
        final overflows = lines.length > widget.collapsedLines;
        final shown = (_expanded || !overflows)
            ? lines.length
            : widget.collapsedLines;

        final children = <Widget>[];
        for (var i = 0; i < shown; i++) {
          final line = lines[i];
          if (i > 0 && line.paragraph != lines[i - 1].paragraph) {
            children.add(SizedBox(height: gap));
          }
          final truncated = !_expanded && overflows && i == shown - 1;
          children.add(
            !line.fits
                ? Text(line.text, style: widget.style)
                : truncated
                // The collapsed view's last line: natural spacing, cut with
                // an ellipsis like the plain layout.
                ? Text(
                    line.rest,
                    style: widget.style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : Text(
                    line.text,
                    style: widget.style.copyWith(
                      letterSpacing: baseLetter + line.letterSpacing,
                      wordSpacing: baseWord + line.wordSpacing,
                    ),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                  ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Read as one passage by screen readers, not line by line.
            Semantics(
              label: text.replaceAll('\n\n', '\n'),
              child: ExcludeSemantics(
                // Centred copy: full width, so a short last line is centred
                // under the full ones. An even block: the block (its
                // measure wide) centred, every line — the last too —
                // starting at its start. Start-aligned copy is unchanged.
                child: SizedBox(
                  width: centred ? constraints.maxWidth : null,
                  child: centred && widget.evenBlock
                      ? Center(
                          child: SizedBox(
                            width: _measure,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: children,
                            ),
                          ),
                        )
                      : Column(
                          crossAxisAlignment: centred
                              ? CrossAxisAlignment.center
                              : CrossAxisAlignment.start,
                          children: children,
                        ),
                ),
              ),
            ),
            // The toggle's own 12 on top replaces the old 12 gap.
            if (overflows) _readMoreToggle(),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = _normalizeArticle(widget.text);
    if (text.isEmpty) return const SizedBox.shrink();

    final direction = Directionality.of(context);
    if (widget.balancedJustify) return _buildBalanced(text, direction);

    final span = _articleSpan(text);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Does the copy exceed the collapsed height at this width?
        final painter = TextPainter(
          text: span,
          maxLines: widget.collapsedLines,
          textAlign: widget.textAlign,
          textDirection: direction,
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              span,
              textAlign: widget.textAlign,
              maxLines: _expanded ? null : widget.collapsedLines,
              overflow: _expanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
            ),
            // The toggle's own 12 on top replaces the old 12 gap.
            if (overflows) _readMoreToggle(),
          ],
        );
      },
    );
  }
}

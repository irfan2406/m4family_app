import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/article_text.dart';

/// Community > About the community: both edges aligned without the wide word
/// gaps plain justify opened on a phone ("Rooted   in   the"), and a tight
/// gap between paragraphs. [ArticleText.balancedJustify] breaks the lines
/// itself and nudges each one to the edge with small letter / word spacing.
const _text =
    'Rooted in the heritage and evolving skyline of Mazgaon, the M4 Mazgaon '
    'Community brings together a growing portfolio of thoughtfully designed '
    'residences, delivered homes and future landmarks.\n\n'
    'Our journey in the neighbourhood began with Ocean View — delivered with '
    'Occupation Certificate in approximately 24 months, bringing together '
    'contemporary residences, expansive sea views and a lifestyle designed '
    'around South Mumbai living.';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    double width = 411,
    int collapsedLines = 100,
    TextAlign textAlign = TextAlign.start,
    double textScale = 1.0,
    bool evenBlock = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 1600);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Align(
              alignment: Alignment.topLeft,
              child: ArticleText(
                text: _text,
                style: const TextStyle(fontSize: 14, height: 1.55),
                linkColor: Colors.green,
                collapsedLines: collapsedLines,
                textAlign: textAlign,
                evenBlock: evenBlock,
                balancedJustify: true,
                paragraphGap: 4,
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Text> lines(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .where((t) => t.data != 'Read more' && t.data != 'Read less')
      .toList();

  /// How [line] ends before [next] in [text]: a word split with an added
  /// hyphen ("con-" / "nections": [split] is "connections", no space), a
  /// word with its own hyphen ("buyer-" / "first": no space, nothing
  /// added), or an ordinary space between words.
  ({String? split, bool space}) lineBreak(
    String line,
    String next,
    String text,
  ) {
    if (!line.endsWith('-')) return (split: null, space: true);
    final head = line.substring(0, line.length - 1).split(' ').last;
    final tail = next.split(' ').first.replaceAll(RegExp(r"[,.;]+$"), '');
    if (text.contains('$head-$tail')) return (split: null, space: false);
    return (split: head + tail, space: false);
  }

  double widthOf(WidgetTester tester, Text t) => tester
      .renderObject<RenderParagraph>(
        find.descendant(of: find.byWidget(t), matching: find.byType(RichText)),
      )
      .getMaxIntrinsicWidth(double.infinity);

  for (final width in [320.0, 360.0, 411.0]) {
    testWidgets('${width.toInt()}dp: every word, no line past the edge', (
      tester,
    ) async {
      await pump(tester, width: width);
      final shown = lines(tester);
      final maxWidth = width - 48;

      // Nothing is lost or reordered by breaking the lines ourselves.
      final words = shown.map((t) => t.data!).join(' ').split(' ');
      expect(words.join(' '), _text.replaceAll('\n\n', ' '));

      for (final line in shown) {
        expect(
          widthOf(tester, line),
          lessThanOrEqualTo(maxWidth + 0.5),
          reason: '"${line.data}" runs past the edge',
        );
        // Word gaps stay close to normal: never the wide gaps of justify.
        expect(line.style?.wordSpacing ?? 0, lessThanOrEqualTo(2.5));
        expect(line.style?.letterSpacing ?? 0, lessThanOrEqualTo(0.4));
      }
      expect(tester.takeException(), isNull);
    });
  }

  // A larger system font: lines are measured at that size too, so none is
  // drawn past the edge (they were measured at 1.0 and ran over).
  for (final scale in [1.3, 1.5]) {
    testWidgets('360dp @ ${scale}x font: no line past the edge', (
      tester,
    ) async {
      await pump(tester, width: 360, textScale: scale);
      final shown = lines(tester);
      final words = shown.map((t) => t.data!).join(' ').split(' ');
      expect(words.join(' '), _text.replaceAll('\n\n', ' '));
      for (final line in shown) {
        expect(
          widthOf(tester, line),
          lessThanOrEqualTo(360 - 48 + 0.5),
          reason: '"${line.data}" runs past the edge',
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  // evenBlock (the Who We Are pillar cards): every line but the last starts
  // and ends at the same place. This needs real letter widths — the test
  // font draws every letter as a whole square, so no line could be nudged
  // by the few points the spacing limits allow — so it runs in Roboto, which
  // ships with Flutter (bin/cache/artifacts/material_fonts).
  group('evenBlock, real font', () {
    const pillars = [
      'Integrity is our identity, transparency is our reality. We '
          'communicate with clarity that delivers confidence.',
      'We value time and maintain its sanctity by delivering not just '
          'on-time but ahead of agreed timelines.',
      'Building human connections founded in authenticity, crafting '
          'buyer-first experiences that lead to lasting relationships.',
      'We do not claim trust; we build it, one home at a time. Honoring '
          'our commitments and pursuing excellence.',
    ];
    var loaded = false;
    setUpAll(() async {
      // Walk up from the test runner (…/bin/cache/artifacts/engine/…) to
      // Flutter's artifacts folder.
      var dir = File(Platform.resolvedExecutable).parent;
      for (var i = 0; i < 6 && !loaded; i++, dir = dir.parent) {
        final ttf = File(
          '${dir.path}${Platform.pathSeparator}material_fonts'
          '${Platform.pathSeparator}roboto-regular.ttf',
        );
        if (ttf.existsSync()) {
          final bytes = ttf.readAsBytesSync();
          final loader = FontLoader('RealRoboto')
            ..addFont(Future.value(ByteData.sublistView(bytes)));
          await loader.load();
          loaded = true;
        }
      }
    });

    // The card text width on a 360, 393 and 411dp phone.
    // Every card ends evenly at every width, within small spacing (at most
    // 2x the normal limits). Whole words first; only where they cannot
    // ("Touch": "Building human" is half a line, "Building human
    // connections" wider than the card) is a long word split, at a safe
    // point and as few times as possible.
    for (final width in [106.0, 122.5, 131.5]) {
      for (var p = 0; p < pillars.length; p++) {
        testWidgets('pillar $p at ${width}px: starts together, ends even', (
          tester,
        ) async {
          if (!loaded) {
            markTestSkipped('Roboto not found next to the test runner');
            return;
          }
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    child: ArticleText(
                      text: pillars[p],
                      style: const TextStyle(
                        fontFamily: 'RealRoboto',
                        fontSize: 11,
                        height: 1.5,
                      ),
                      linkColor: Colors.green,
                      collapsedLines: 100,
                      textAlign: TextAlign.center,
                      balancedJustify: true,
                      evenBlock: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          final shown = lines(tester);
          // Nothing lost or reordered: the lines, a split word joined back
          // (the hyphen it got dropped), give the text again.
          final joined = StringBuffer();
          final splits = <String>[];
          for (var i = 0; i < shown.length; i++) {
            final line = shown[i].data!;
            if (i + 1 == shown.length) {
              joined.write(line);
              break;
            }
            final cut = lineBreak(line, shown[i + 1].data!, pillars[p]);
            if (cut.split != null) {
              splits.add(cut.split!);
              // A split is only ever inside a real word of the text.
              expect(
                pillars[p].split(RegExp(r'[\s,.;]+')),
                contains(cut.split),
              );
              joined.write(line.substring(0, line.length - 1));
            } else {
              joined.write(line);
            }
            if (cut.space) joined.write(' ');
          }
          expect(joined.toString(), pillars[p]);
          // Timely Delivery and Trust never need one; Touch needs one on a
          // 393 or 411dp phone; never more than two.
          if (p == 1 || p == 3) expect(splits, isEmpty);
          if (p == 2 && width > 106) expect(splits, hasLength(1));
          expect(splits.length, lessThanOrEqualTo(2));

          final box = tester.getRect(find.byType(ArticleText));
          final inner = shown.take(shown.length - 1).toList();
          // Every line — the last too — starts at the same place, inside
          // the column.
          final left = tester.getRect(find.byWidget(shown.first)).left;
          for (final t in shown) {
            final r = tester.getRect(find.byWidget(t));
            expect(r.left, closeTo(left, 1), reason: t.data);
            expect(
              left + widthOf(tester, t),
              lessThanOrEqualTo(box.right + 0.5),
            );
          }
          for (final t in inner) {
            // One length, and the block centred in the column.
            final w = widthOf(tester, t);
            expect(w, closeTo(widthOf(tester, inner.first), 1), reason: t.data);
            expect((left + w / 2 - box.center.dx).abs(), lessThan(1));
            expect(t.style?.wordSpacing ?? 0, lessThanOrEqualTo(2.5 * 2));
            expect(t.style?.letterSpacing ?? 0, lessThanOrEqualTo(0.4 * 2));
          }
          if (p == 1 || p == 3) {
            for (final t in shown) {
              expect(t.style?.wordSpacing ?? 0, lessThanOrEqualTo(2.5));
              expect(t.style?.letterSpacing ?? 0, lessThanOrEqualTo(0.4));
            }
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    // The Who We Are cards pick their side padding with evenBlockIsEven: on
    // a 411dp phone "Touch" cannot end evenly in the 131.5px left by 20px
    // padding, and can in the 147.5px left by 12px.
    const style = TextStyle(
      fontFamily: 'RealRoboto',
      fontSize: 11,
      height: 1.5,
    );
    test('evenBlockIsEven: Touch needs the extra room, the rest do not', () {
      if (!loaded) {
        markTestSkipped('Roboto not found next to the test runner');
        return;
      }
      // Whole words only (how the cards choose their side padding).
      bool even(String t, double w) => ArticleText.evenBlockIsEven(
        t,
        style: style,
        maxWidth: w,
        allowHyphens: false,
      );
      expect(even(pillars[2], 131.5), isFalse);
      expect(even(pillars[2], 147.5), isTrue);
      // With a split word as the last resort, it is even at 131.5 too.
      expect(
        ArticleText.evenBlockIsEven(pillars[2], style: style, maxWidth: 131.5),
        isTrue,
      );
      for (final p in [0, 1, 3]) {
        expect(even(pillars[p], 131.5), isTrue, reason: pillars[p]);
        expect(even(pillars[p], 147.5), isTrue, reason: pillars[p]);
      }
    });

    testWidgets('Touch at 147.5px: starts and ends together, close spacing', (
      tester,
    ) async {
      if (!loaded) {
        markTestSkipped('Roboto not found next to the test runner');
        return;
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 147.5,
                child: ArticleText(
                  text: pillars[2],
                  style: style,
                  linkColor: Colors.green,
                  collapsedLines: 100,
                  textAlign: TextAlign.center,
                  balancedJustify: true,
                  evenBlock: true,
                ),
              ),
            ),
          ),
        ),
      );
      final shown = lines(tester);
      final left = tester.getRect(find.byWidget(shown.first)).left;
      final inner = shown.take(shown.length - 1).toList();
      for (final t in shown) {
        expect(
          tester.getRect(find.byWidget(t)).left,
          closeTo(left, 1),
          reason: t.data,
        );
        // No extra space: within the normal limits.
        expect(t.style?.wordSpacing ?? 0, lessThanOrEqualTo(2.5));
        expect(t.style?.letterSpacing ?? 0, lessThanOrEqualTo(0.4));
      }
      for (final t in inner) {
        expect(
          widthOf(tester, t),
          closeTo(widthOf(tester, inner.first), 1),
          reason: t.data,
        );
      }
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a paragraph ends on its natural spacing', (tester) async {
    await pump(tester);
    final ends = lines(tester).where(
      (t) => t.data!.endsWith('landmarks.') || t.data!.endsWith('living.'),
    );
    expect(ends, hasLength(2));
    for (final end in ends) {
      // A last line is never stretched (it may only be tightened to fit).
      expect(end.style?.wordSpacing ?? 0, lessThanOrEqualTo(0));
      expect(end.style?.letterSpacing ?? 0, lessThanOrEqualTo(0));
    }
  });

  testWidgets('the paragraph gap is the tight one asked for', (tester) async {
    await pump(tester);
    final gaps = tester
        .widgetList<SizedBox>(find.byType(SizedBox))
        .where((b) => b.height == 4);
    expect(gaps, hasLength(1), reason: 'one gap between the two paragraphs');
  });

  testWidgets('Read more still collapses and expands', (tester) async {
    await pump(tester, collapsedLines: 4);
    expect(lines(tester), hasLength(4));
    expect(find.text('Read more'), findsOneWidget);

    await tester.tap(find.text('Read more'));
    await tester.pump();
    expect(lines(tester).length, greaterThan(4));
    expect(find.text('Read less'), findsOneWidget);
  });
  for (final align in [TextAlign.start, TextAlign.center]) {
    testWidgets('${align.name}: where a short last line sits', (tester) async {
      await pump(tester, textAlign: align);
      final last = lines(tester).last;
      expect(last.data, endsWith('living.'));
      final line = tester.getRect(find.byWidget(last));
      final box = tester.getRect(find.byType(ArticleText));
      expect(line.width, lessThan(box.width - 20), reason: 'a short line');
      if (align == TextAlign.center) {
        // Centred copy (e.g. a centred caption): in the middle.
        expect((line.center.dx - box.center.dx).abs(), lessThan(1));
        // Every line reaches the edge, or keeps its natural spacing: never
        // opened up and still short (wider gaps for nothing).
        for (final l in lines(tester)) {
          final full = widthOf(tester, l) >= box.width - 1.5;
          final natural =
              (l.style?.wordSpacing ?? 0) <= 0 &&
              (l.style?.letterSpacing ?? 0) <= 0;
          expect(full || natural, isTrue, reason: '"${l.data}"');
        }
      } else {
        // Everything else is unchanged: at the start.
        expect(line.left, box.left);
      }
      expect(tester.takeException(), isNull);
    });
  }
}

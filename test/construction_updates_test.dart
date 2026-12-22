import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/presentation/widgets/construction_updates.dart';

/// CONSTRUCTION PROGRESS, month by month: one card per phase per month.
void main() {
  // The backend stamps the upload time into every file name.
  String upload(DateTime t) =>
      '/uploads/media/med-${t.millisecondsSinceEpoch}-123.png';

  group('which month a progress photo belongs to', () {
    test('an explicit month field wins', () {
      expect(
        constructionPhotoMonth({
          'url': upload(DateTime(2026, 10, 21)),
          'month': '2026-01',
        }),
        DateTime(2026, 1),
      );
    });

    test('a month written in the caption', () {
      for (final caption in [
        'January 2026',
        'Jan 2026 – slab casting',
        '01/2026',
        '2026-01',
        'JAN-26',
      ]) {
        expect(
          constructionPhotoMonth({
            'url': upload(DateTime(2026, 10, 21)),
            'caption': caption,
          }),
          DateTime(2026, 1),
          reason: caption,
        );
      }
    });

    test('otherwise the upload time in the file name', () {
      // SKAI's live Demolition photo, uploaded 21 Oct 2026.
      expect(
        constructionPhotoMonth({
          'url': '/uploads/media/med-1792566253109-5109868.png',
          'caption': '',
        }),
        DateTime(2026, 10),
      );
    });

    test('nothing to go on: no month', () {
      expect(constructionPhotoMonth({'url': 'https://x.test/a.jpg'}), isNull);
    });
  });

  group('cards', () {
    test('one phase with photos from three months makes three cards, '
        'newest month first', () {
      final months = constructionMonths([
        {
          'phaseName': 'STRUCTURAL',
          'phaseOrder': 1,
          'images': [
            {'url': upload(DateTime(2025, 12, 3))},
            {'url': upload(DateTime(2026, 1, 9))},
            {'url': upload(DateTime(2026, 1, 20))},
            {'url': upload(DateTime(2026, 2, 14))},
          ],
        },
      ]);
      expect(months.map((m) => m.month), [
        DateTime(2026, 2),
        DateTime(2026, 1),
        DateTime(2025, 12),
      ]);
      // January's two photos share one card, newest first.
      expect(months[1].images, [
        upload(DateTime(2026, 1, 20)),
        upload(DateTime(2026, 1, 9)),
      ]);
    });

    test('cards are ordered newest month first, across phases', () {
      final months = constructionMonths([
        {
          'phaseName': 'MEAP',
          'phaseOrder': 3,
          'images': [
            {'url': upload(DateTime(2026, 10, 2))},
          ],
        },
        {
          'phaseName': 'DEMOLITION',
          'phaseOrder': 1,
          'images': [
            {'url': upload(DateTime(2026, 10, 21))},
            {'url': upload(DateTime(2026, 9, 5))},
          ],
        },
        {
          'phaseName': 'FOUNDATION',
          'phaseOrder': 2,
          'images': [
            {'url': upload(DateTime(2025, 6, 9))},
          ],
        },
      ]);
      // Newest month first regardless of phase; a same-month tie keeps the
      // phases in their incoming order.
      expect(
        months.map(
          (m) => '${m.phase['phaseName']} ${m.month!.year}-${m.month!.month}',
        ),
        [
          'MEAP 2026-10',
          'DEMOLITION 2026-10',
          'DEMOLITION 2026-9',
          'FOUNDATION 2025-6',
        ],
      );
    });

    test('a phase with no photo still gets its card, dated by its update', () {
      final months = constructionMonths([
        {
          'phaseName': 'MEP',
          'images': [],
          'updatedAt': '2026-10-01T12:24:05.856Z',
        },
      ]);
      expect(months.single.images, isEmpty);
      expect(months.single.month, DateTime(2026, 10));
    });

    test('a stand-in phase the app built itself is never dated', () {
      final months = constructionMonths([
        {
          'phaseName': 'Foundation',
          'undated': true,
          'images': [upload(DateTime(2026, 3, 1))],
        },
      ]);
      expect(months.single.month, isNull);
      expect(months.single.images, hasLength(1));
    });

    test('empty "coming soon" cards sort after cards with photos', () {
      final months = constructionMonths([
        {
          // Newest month, but no photo yet.
          'phaseName': 'STRUCTURAL',
          'phaseOrder': 1,
          'images': [],
          'updatedAt': '2026-12-01T00:00:00.000Z',
        },
        {
          'phaseName': 'DEMOLITION',
          'phaseOrder': 2,
          'images': [
            {'url': upload(DateTime(2026, 10, 2))},
          ],
        },
      ]);
      // The photo card comes first even though the empty card's month (Dec) is
      // newer than the photo card's (Oct).
      expect(months.map((m) => m.images.isEmpty), [false, true]);
      expect(months.first.month, DateTime(2026, 10));
      expect(months.last.month, DateTime(2026, 12));
    });
  });

  group('the line under the ring (web parity)', () {
    // Clédor's live Site and Foundation photos for November 2026, in the
    // order the progress API sends them (no upload time in these names).
    final cledorNov = {
      'phaseName': 'Site and Foundation',
      'phaseOrder': 1,
      'status': 'In Progress',
      'images': [
        {
          'url': '/uploads/media/Untitled-design-2.jpg',
          'caption': 'Pile Foundation',
          'month': '2026-11',
        },
        {
          'url': '/uploads/media/Untitled-design-4.jpg',
          'caption': 'Piling Foundation Casting',
          'month': '2026-11',
        },
        {
          'url': '/uploads/media/Untitled-design-5.jpg',
          'caption': 'Pile Cap',
          'month': '2026-11',
        },
      ],
    };

    test('the caption of the photo on the card', () {
      final m = constructionMonths([cledorNov]).single;
      expect(m.images.first, '/uploads/media/Untitled-design-2.jpg');
      expect(m.captions, [
        'Pile Foundation',
        'Piling Foundation Casting',
        'Pile Cap',
      ]);
      expect(m.footnote, 'Pile Foundation');
    });

    test('captions stay with their photos when sorted newest first', () {
      final m = constructionMonths([
        {
          'phaseName': 'STRUCTURAL',
          'images': [
            {'url': upload(DateTime(2026, 1, 9)), 'caption': 'Older'},
            {'url': upload(DateTime(2026, 1, 20)), 'caption': 'Newer'},
          ],
        },
      ]).single;
      expect(m.images.first, upload(DateTime(2026, 1, 20)));
      expect(m.captions, ['Newer', 'Older']);
      expect(m.footnote, 'Newer');
    });

    test("the month's update note wins over the caption", () {
      final m = constructionMonths([
        {
          ...cledorNov,
          'updates': [
            {'month': '2026-10', 'note': 'Not this month'},
            {'month': '2026-11', 'progressPercent': 12, 'note': ' Piling done '},
          ],
        },
      ]).single;
      expect(m.footnote, 'Piling done');
    });

    test('an empty note falls back to the caption', () {
      final m = constructionMonths([
        {
          ...cledorNov,
          'updates': [
            {'month': '2026-11', 'note': '  '},
          ],
        },
      ]).single;
      expect(m.footnote, 'Pile Foundation');
    });

    test('no note and no caption: no line', () {
      final m = constructionMonths([
        {
          'phaseName': 'MEP',
          'images': [
            {'url': upload(DateTime(2026, 10, 2)), 'caption': ''},
            upload(DateTime(2026, 10, 1)),
          ],
        },
      ]).single;
      expect(m.footnote, isEmpty);
    });

    for (final width in [320.0, 400.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('shown under the ring at ${width.toInt()} px, '
            'text x$scale, without overflow', (tester) async {
          GoogleFonts.config.allowRuntimeFetching = false;
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = Size(width, 1000);
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 1000),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: ConstructionUpdates(
                      projectTitle: 'Clédor',
                      phases: [
                        {
                          ...cledorNov,
                          'images': const [
                            {
                              'url': '/uploads/media/a.jpg',
                              'caption':
                                  '4th Slab – Reinforcement Steel Binding & '
                                  'Bent-Up Bar Installation over the full '
                                  'podium deck, north and south wings',
                              'month': '2026-11',
                            },
                          ],
                        },
                        const {
                          // A card without any caption shares the height.
                          'phaseName': 'MEP',
                          'phaseOrder': 3,
                          'images': [],
                          'updatedAt': '2026-12-01T10:00:00.000Z',
                        },
                      ],
                      resolveUrl: (raw) => 'http://localhost$raw',
                      onOpenGallery: (_, __) {},
                    ),
                  ),
                ),
              ),
            ),
          );

          final line = find.textContaining('4th Slab');
          expect(line, findsOneWidget);
          final text = tester.widget<Text>(line);
          expect(text.maxLines, 2);
          expect(text.overflow, TextOverflow.ellipsis);
          // Under the phase ring.
          expect(
            tester.getTopLeft(line).dy,
            greaterThan(tester.getBottomLeft(find.text('SITE AND FOUNDATION')).dy),
          );
          // The next card (no caption) lays out in the same height.
          await tester.tap(find.byIcon(LucideIcons.chevronRight));
          await tester.pumpAndSettle();
          expect(find.text('DECEMBER 2026'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  testWidgets('the year rail shows only the chosen year', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ConstructionUpdates(
              projectTitle: 'Clédor',
              phases: [
                {
                  'phaseName': 'STRUCTURAL',
                  'status': 'In Progress',
                  'progressPercent': 40,
                  'images': [
                    {'url': upload(DateTime(2025, 11, 5))},
                    {'url': upload(DateTime(2026, 1, 9))},
                  ],
                },
              ],
              resolveUrl: (raw) => 'http://localhost$raw',
              onOpenGallery: (_, __) {},
            ),
          ),
        ),
      ),
    );

    // Opens on the first card (the newest month).
    expect(find.text('2025'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    expect(find.text('JANUARY 2026'), findsOneWidget);
    expect(find.text('Clédor'), findsWidgets);
    // No gallery icon on the photo.
    expect(find.byIcon(LucideIcons.image), findsNothing);

    // Only 2026 is shown: one card, so no arrows to slide into 2025.
    expect(find.text('NOVEMBER 2025'), findsNothing);
    expect(find.byIcon(LucideIcons.chevronLeft), findsNothing);

    // 2025 shows only 2025.
    await tester.tap(find.text('2025'));
    await tester.pumpAndSettle();
    expect(find.text('NOVEMBER 2025'), findsOneWidget);
    expect(find.text('JANUARY 2026'), findsNothing);

    // And 2026 only 2026 again.
    await tester.tap(find.text('2026'));
    await tester.pumpAndSettle();
    expect(find.text('JANUARY 2026'), findsOneWidget);
    expect(find.text('NOVEMBER 2025'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('swipes, arrows and dots stay inside the chosen year', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ConstructionUpdates(
              projectTitle: 'Clédor',
              phases: [
                {
                  'phaseName': 'STRUCTURAL',
                  'status': 'In Progress',
                  'progressPercent': 40,
                  'images': [
                    {'url': upload(DateTime(2025, 10, 5))},
                    {'url': upload(DateTime(2025, 12, 5))},
                    {'url': upload(DateTime(2026, 9, 9))},
                    {'url': upload(DateTime(2026, 11, 9))},
                    {'url': upload(DateTime(2026, 12, 9))},
                  ],
                },
              ],
              resolveUrl: (raw) => 'http://localhost$raw',
              onOpenGallery: (_, __) {},
            ),
          ),
        ),
      ),
    );

    // Which month headings are in the row at all (built pages).
    Set<String> headings() => {
      for (final m in [
        'OCTOBER 2025',
        'DECEMBER 2025',
        'SEPTEMBER 2026',
        'NOVEMBER 2026',
        'DECEMBER 2026',
      ])
        if (find.text(m, skipOffstage: false).evaluate().isNotEmpty) m,
    };
    // One dot per card of the chosen year.
    int dots() => tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .length;

    // Opens on 2026, newest first, three cards.
    expect(find.text('DECEMBER 2026'), findsOneWidget);
    expect(dots(), 3);

    // The arrows walk 2026 only and stop at its oldest month.
    await tester.tap(find.byIcon(LucideIcons.chevronRight));
    await tester.pumpAndSettle();
    expect(find.text('NOVEMBER 2026'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronRight));
    await tester.pumpAndSettle();
    expect(find.text('SEPTEMBER 2026'), findsOneWidget);
    await tester.tap(find.byIcon(LucideIcons.chevronRight));
    await tester.pumpAndSettle();
    expect(find.text('SEPTEMBER 2026'), findsOneWidget);
    // A swipe past the end does not reach 2025 either.
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('SEPTEMBER 2026'), findsOneWidget);
    expect(headings().where((h) => h.endsWith('2025')), isEmpty);

    // 2025: its two cards only, starting at its newest.
    await tester.tap(find.text('2025'));
    await tester.pumpAndSettle();
    expect(find.text('DECEMBER 2025'), findsOneWidget);
    expect(dots(), 2);
    expect(headings().where((h) => h.endsWith('2026')), isEmpty);
    await tester.tap(find.byIcon(LucideIcons.chevronRight));
    await tester.pumpAndSettle();
    expect(find.text('OCTOBER 2025'), findsOneWidget);

    // Back to 2026: starts again at its newest month.
    await tester.tap(find.text('2026'));
    await tester.pumpAndSettle();
    expect(find.text('DECEMBER 2026'), findsOneWidget);
    expect(dots(), 3);
    expect(headings().where((h) => h.endsWith('2025')), isEmpty);
    expect(tester.takeException(), isNull);
  });
}

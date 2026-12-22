import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/utils/media_url.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/about/about_screen.dart';
import 'package:m4_mobile/presentation/widgets/article_text.dart';
import 'package:m4_mobile/presentation/widgets/guest_main_shell.dart';

/// About M4 (testing point 8): GET /api/cms/about-us, fresh on every open.
/// `media` = [main banner, living room, kitchen], each an uploaded path
/// (loaded from the media bucket), "removed" (hidden) or empty (the app's
/// default picture). `pillars[].icon` is an icon name or an uploaded picture.
const _bucket = 'https://pub-5a1384bd1cd04b29bc2523807d384a92.r2.dev/m4/';

class _FakeApi extends ApiClient {
  _FakeApi(this.page, {this.tabIcons})
    : super(baseUrl: 'http://api.example.com');

  Map<String, dynamic> page;

  /// The config's `aboutTabIcons` (the step icons); null = none saved.
  Map<String, dynamic>? tabIcons;
  int calls = 0;
  int configCalls = 0;

  /// Every enquiry the page sent.
  final leads = <Map<String, dynamic>>[];

  @override
  Future<Response> submitLead(Map<String, dynamic> data) async {
    leads.add(data);
    return Response(
      requestOptions: RequestOptions(path: '/api/leads'),
      statusCode: 201,
      data: const {'status': true},
    );
  }

  @override
  Future<Response> getPublicConfig() async {
    configCalls++;
    return Response(
      requestOptions: RequestOptions(path: '/api/config'),
      statusCode: 200,
      data: {
        'status': true,
        'data': {if (tabIcons != null) 'aboutTabIcons': tabIcons},
      },
    );
  }

  @override
  Future<Response> getCmsPage(
    String slug, {
    String portal = 'guest',
    String? ifNoneMatch,
  }) async {
    calls++;
    return Response(
      requestOptions: RequestOptions(path: '/api/cms/$slug'),
      statusCode: 200,
      data: {'status': true, 'data': page},
    );
  }
}

Map<String, dynamic> _page(List<dynamic> media, {List<dynamic>? pillars}) => {
  'title': 'About M4',
  'media': media,
  'pillars':
      pillars ??
      [
        {'title': 'TRANSPARENCY', 'desc': 'd', 'icon': 'ShieldCheck'},
        {'title': 'TIMELY DELIVERY', 'desc': 'd', 'icon': 'Eye'},
        {'title': 'TOUCH', 'desc': 'd', 'icon': 'Milestone'},
        {'title': 'TRUST', 'desc': 'd', 'icon': 'Heart'},
      ],
};

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  test('uploads load straight from the media bucket', () {
    expect(directUploadUrl('/uploads/media/med-1.jpg'), '${_bucket}med-1.jpg');
    expect(directUploadUrl('/uploads/other/x.jpg'), isEmpty);
    expect(directUploadUrl('removed'), isEmpty);
    expect(directUploadUrl(''), isEmpty);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    _FakeApi api, {
    bool embedded = true,
    double width = 411,
    double textScale = 1.0,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 3000);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp(home: AboutScreen(embedded: embedded)),
      ),
    );
    await settle(tester);
  }

  Future<void> openStep(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).first);
    await settle(tester);
  }

  List<String> networkUrls(WidgetTester tester) => tester
      .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
      .map((w) => w.imageUrl)
      .toList();

  /// Body copy is laid out line by line (even edges), so it is matched on
  /// the paragraph handed to ArticleText rather than on one Text widget.
  bool shows(WidgetTester tester, String s) => tester
      .widgetList<ArticleText>(find.byType(ArticleText))
      .any((w) => w.text.contains(s));

  bool hasAsset(WidgetTester tester, String name) => tester
      .widgetList<Image>(find.byType(Image))
      .any(
        (w) =>
            w.image is AssetImage && (w.image as AssetImage).assetName == name,
      );

  group('main banner (media[0])', () {
    testWidgets('an upload is shown, from the media bucket', (tester) async {
      await pump(tester, _FakeApi(_page(['/uploads/media/banner.jpg'])));
      expect(networkUrls(tester), contains('${_bucket}banner.jpg'));
      expect(find.text('OUR STORY'), findsOneWidget);
    });

    testWidgets('"removed" hides it', (tester) async {
      await pump(tester, _FakeApi(_page(['removed'])));
      expect(networkUrls(tester), isEmpty);
      expect(find.text('M4'), findsNothing, reason: 'no banner, no panel');
      expect(find.text('OUR STORY'), findsOneWidget);
    });

    testWidgets('empty shows the app default', (tester) async {
      await pump(tester, _FakeApi(_page([''])));
      expect(networkUrls(tester), isEmpty);
      expect(find.text('M4'), findsOneWidget, reason: 'the branded panel');
    });
  });

  group('living room (media[1]) and kitchen (media[2])', () {
    testWidgets('both uploads shown side by side', (tester) async {
      await pump(
        tester,
        _FakeApi(
          _page([
            '',
            '/uploads/media/living.jpg',
            '/uploads/media/kitchen.jpg',
          ]),
        ),
      );
      await openStep(tester, 'CUSTOM VIEWS');
      final urls = networkUrls(tester);
      expect(urls, contains('${_bucket}living.jpg'));
      expect(urls, contains('${_bucket}kitchen.jpg'));
      final living = tester.getRect(
        find.byWidgetPredicate(
          (w) =>
              w is CachedNetworkImage && w.imageUrl == '${_bucket}living.jpg',
        ),
      );
      final kitchen = tester.getRect(
        find.byWidgetPredicate(
          (w) =>
              w is CachedNetworkImage && w.imageUrl == '${_bucket}kitchen.jpg',
        ),
      );
      expect(living.top, kitchen.top);
      expect(living.right, lessThan(kitchen.left));
    });

    testWidgets('empty: the defaults; "removed": hidden', (tester) async {
      // The live record: living room uploaded, kitchen removed.
      await pump(tester, _FakeApi(_page(['', '', 'removed'])));
      await openStep(tester, 'CUSTOM VIEWS');
      expect(networkUrls(tester), isEmpty);
      expect(hasAsset(tester, 'assets/custom_view_1.png'), isTrue);
      // The kitchen was removed, so only the living room's default shows.
      expect(find.text('M4'), findsNothing);
    });

    testWidgets('an empty kitchen shows the branded default', (tester) async {
      await pump(tester, _FakeApi(_page(['', 'removed', ''])));
      await openStep(tester, 'CUSTOM VIEWS');
      expect(hasAsset(tester, 'assets/custom_view_1.png'), isFalse);
      expect(find.text('M4'), findsOneWidget);
    });

    testWidgets('both removed: no pictures at all', (tester) async {
      await pump(tester, _FakeApi(_page(['', 'removed', 'removed'])));
      await openStep(tester, 'CUSTOM VIEWS');
      expect(networkUrls(tester), isEmpty);
      expect(hasAsset(tester, 'assets/custom_view_1.png'), isFalse);
      expect(find.text('M4'), findsNothing);
    });
  });

  group('pillar icons', () {
    testWidgets('names map to icons', (tester) async {
      await pump(tester, _FakeApi(_page([''])));
      await openStep(tester, '4 PILLARS');
      expect(find.byIcon(LucideIcons.heart), findsOneWidget);
      expect(find.byIcon(LucideIcons.milestone), findsWidgets);
    });

    testWidgets('an uploaded picture, removed and empty', (tester) async {
      await pump(
        tester,
        _FakeApi(
          _page(
            [''],
            pillars: [
              {'title': 'A', 'desc': 'd', 'icon': '/uploads/media/i.png'},
              {'title': 'B', 'desc': 'd', 'icon': 'removed'},
              {'title': 'C', 'desc': 'd', 'icon': ''},
              {'title': 'D', 'desc': 'd', 'icon': 'Heart'},
            ],
          ),
        ),
      );
      await openStep(tester, '4 PILLARS');
      expect(networkUrls(tester), contains('${_bucket}i.png'));
      // C is empty -> its default (the 3rd pillar's milestone icon).
      final tiles = tester
          .widgetList<Icon>(find.byType(Icon))
          .map((i) => i.icon)
          .toList();
      expect(tiles, contains(LucideIcons.heart));
      expect(
        find.byIcon(LucideIcons.helpCircle),
        findsNothing,
        reason: 'no unknown-icon "?" for a path or a blank',
      );
    });
  });

  group('step icons (config aboutTabIcons)', () {
    testWidgets('uploads, icon names and defaults, as on the web', (
      tester,
    ) async {
      await pump(
        tester,
        _FakeApi(
          _page(['']),
          tabIcons: {
            'about': '/uploads/media/about.png',
            'journey': 'Heart',
            'pillars': '',
            'philosophy': '/uploads/media/philosophy.png',
            'custom': 'NoSuchIcon',
          },
        ),
      );
      expect(
        networkUrls(tester),
        containsAll(['${_bucket}about.png', '${_bucket}philosophy.png']),
      );
      // Uploads replace the default icons.
      expect(find.byIcon(LucideIcons.users), findsNothing);
      expect(find.byIcon(LucideIcons.eye), findsNothing);
      // A known name is that icon; empty or unknown keeps the default.
      expect(find.byIcon(LucideIcons.heart), findsOneWidget);
      expect(find.byIcon(LucideIcons.milestone), findsNothing);
      expect(find.byIcon(LucideIcons.shieldCheck), findsOneWidget);
      expect(find.byIcon(LucideIcons.compass), findsOneWidget);
    });

    testWidgets('none saved: the five default icons', (tester) async {
      await pump(tester, _FakeApi(_page([''])));
      for (final icon in [
        LucideIcons.users,
        LucideIcons.milestone,
        LucideIcons.shieldCheck,
        LucideIcons.eye,
        LucideIcons.compass,
      ]) {
        expect(find.byIcon(icon), findsOneWidget);
      }
    });

    testWidgets('re-read on every open of the tab', (tester) async {
      final api = _FakeApi(
        _page(['']),
        tabIcons: {'about': '/uploads/media/old-icon.png'},
      );
      await pump(tester, api);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AboutScreen)),
      );
      container.read(guestNavigationProvider.notifier).state = 2;
      await settle(tester);
      container.read(guestNavigationProvider.notifier).state = 0;
      await settle(tester);
      final calls = api.configCalls;

      api.tabIcons = {'about': '/uploads/media/new-icon.png'};
      container.read(guestNavigationProvider.notifier).state = 2;
      await settle(tester);

      expect(api.configCalls, greaterThan(calls));
      expect(networkUrls(tester), contains('${_bucket}new-icon.png'));
      expect(networkUrls(tester), isNot(contains('${_bucket}old-icon.png')));
    });
  });

  group('OUR STORY (storyParagraphs)', () {
    testWidgets('the admin story, each paragraph in quotes', (tester) async {
      await pump(
        tester,
        _FakeApi({
          ..._page(['']),
          'storyParagraphs': [
            'At M4 Group, we believe.\n\n',
            '  Second   one. ',
          ],
        }),
      );
      expect(shows(tester, '"At M4 Group, we believe."'), isTrue);
      expect(shows(tester, '"Second one."'), isTrue);
      expect(shows(tester, 'over a decade'), isFalse);
    });

    testWidgets('none saved: the app default story', (tester) async {
      await pump(
        tester,
        _FakeApi({
          ..._page(['']),
          'storyParagraphs': <String>[],
        }),
      );
      expect(shows(tester, 'over a decade'), isTrue);
    });
  });

  group('Custom Views text (customViewsText)', () {
    testWidgets('the admin text', (tester) async {
      await pump(
        tester,
        _FakeApi({
          ..._page(['']),
          'customViewsText': 'Custom View is a  service.\n',
        }),
      );
      await openStep(tester, 'CUSTOM VIEWS');
      expect(shows(tester, '"Custom View is a service."'), isTrue);
      // The step and the card heading carry the same name.
      expect(find.text('CUSTOM VIEWS'), findsNWidgets(2));
      expect(find.text('CUSTOMER VIEWS'), findsNothing);
      expect(shows(tester, 'luxury is deeply personal'), isFalse);
    });

    testWidgets('none saved: the app default text', (tester) async {
      await pump(
        tester,
        _FakeApi({
          ..._page(['']),
          'customViewsText': '',
        }),
      );
      await openStep(tester, 'CUSTOM VIEWS');
      expect(shows(tester, 'luxury is deeply personal'), isTrue);
    });
  });

  group('Custom Views headings and buttons (customViewsLabels)', () {
    const defaults = [
      'INTERACTIVE LIVING',
      'YOUR DESIGN JOURNEY',
      'PERSONALISE EVERY DETAIL',
      'ENQUIRE FOR CUSTOM VIEWS',
    ];

    testWidgets("the admin's, a visitor's button", (tester) async {
      await pump(
        tester,
        _FakeApi({
          ..._page(['']),
          'customViewsLabels': {
            'heading': 'Living, your way',
            'quoteTitle': 'In our words',
            'intro': 'Design it  before we build it.\n',
            'cardTitle': 'Start today',
            'cardSubtitle': 'Every corner',
            'cardText': 'Pick your finishes.',
            'enquireButton': 'Ask us',
            'openButton': 'Open it',
          },
        }),
      );
      await openStep(tester, 'CUSTOM VIEWS');
      for (final s in [
        'LIVING, YOUR WAY',
        'IN OUR WORDS',
        'START TODAY',
        'EVERY CORNER',
        'PICK YOUR FINISHES.',
        'ASK US',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(shows(tester, 'DESIGN IT BEFORE WE BUILD IT.'), isTrue);
      expect(find.text('OPEN IT'), findsNothing); // signed-in users only
      for (final s in defaults) {
        expect(find.text(s), findsNothing, reason: s);
      }
    });

    for (final (name, labels) in [
      ('missing', null),
      ('empty', {'heading': '', 'cardTitle': ' ', 'enquireButton': null}),
      ('not a map', 'x'),
    ]) {
      testWidgets('$name: the app text', (tester) async {
        await pump(
          tester,
          _FakeApi({
            ..._page(['']),
            'customViewsLabels': ?labels,
          }),
        );
        await openStep(tester, 'CUSTOM VIEWS');
        for (final s in defaults) {
          expect(find.text(s), findsOneWidget, reason: s);
        }
        expect(shows(tester, 'EXPERIENCE THE FUTURE OF HOME'), isTrue);
      });
    }

    testWidgets('an enquiry is filed under Custom Views', (tester) async {
      final api = _FakeApi(_page(['']));
      await pump(tester, api);
      await openStep(tester, 'CUSTOM VIEWS');
      await tester.ensureVisible(find.text('ENQUIRE FOR CUSTOM VIEWS'));
      await tester.tap(find.text('ENQUIRE FOR CUSTOM VIEWS'));
      await settle(tester);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Asha Rao');
      await tester.enterText(fields.at(1), '9876543210');
      await tester.enterText(fields.at(2), 'asha@example.com');
      await tester.tap(find.text('SEND REQUEST'));
      await settle(tester);
      expect(api.leads, [
        {
          'name': 'Asha Rao',
          'phone': '9876543210',
          'email': 'asha@example.com',
          'interest': 'Custom Views',
          'source': 'App - Custom Views',
        },
      ]);
      await tester.pump(const Duration(seconds: 6)); // the toast's timer
    });
  });

  group('philosophy section icons', () {
    testWidgets('an upload, a known name (Eye) and an unknown one', (
      tester,
    ) async {
      await pump(
        tester,
        _FakeApi({
          ..._page(['']),
          'sections': [
            {
              'title': 'Our Philosophy',
              'icon': '/uploads/media/sprout.png',
              'content': 'c',
            },
            {'title': 'Our Vision', 'icon': 'Eye', 'content': 'c'},
            {'title': 'Our Mission', 'icon': 'Nope', 'content': 'c'},
          ],
        }),
      );
      await openStep(tester, 'PHILOSOPHY');
      expect(networkUrls(tester), contains('${_bucket}sprout.png'));
      // The uploaded picture is drawn in the same green as the named icons.
      final sprout = tester
          .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .firstWhere((w) => w.imageUrl == '${_bucket}sprout.png');
      expect(sprout.color, const Color(0xFF155A4F));
      expect(sprout.colorBlendMode, BlendMode.srcIn);
      // Eye: the step strip, the section header and Our Vision (it showed
      // the people icon before). Users: the strip and the unknown name.
      expect(find.byIcon(LucideIcons.eye), findsNWidgets(3));
      expect(find.byIcon(LucideIcons.users), findsNWidgets(2));
    });
  });

  group('4 pillars cards', () {
    // The live descriptions (102–122 characters), one with the leading space
    // and trailing line break the admin saved.
    const descs = [
      'Integrity is our identity, transparency is our reality. We '
          'communicate with clarity that delivers confidence.\n',
      'We value time and maintain its sanctity by delivering not just '
          'on-time but ahead of agreed timelines.\n',
      ' Building human connections founded in authenticity, crafting '
          'buyer-first experiences that lead to lasting relationships.\n',
      'We do not claim trust; we build it, one home at a time. Honoring '
          'our commitments and pursuing excellence.',
    ];
    final page = {
      ..._page(['']),
      'pillars': [
        for (final (i, t) in [
          'TRANSPARENCY',
          'TIMELY DELIVERY',
          'TOUCH',
          'TRUST',
        ].indexed)
          {'title': t, 'desc': descs[i], 'icon': 'ShieldCheck'},
      ],
    };

    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3, 1.5]) {
        testWidgets('${width.toInt()}dp @ ${scale}x: whole text, cards fit', (
          tester,
        ) async {
          await pump(tester, _FakeApi(page), width: width, textScale: scale);
          await openStep(tester, '4 PILLARS');
          // No card overflows (a RenderFlex overflow is reported here).
          expect(tester.takeException(), isNull);
          // Every description in full: no three-line cut with "…".
          for (final d in descs) {
            expect(shows(tester, d.trim()), isTrue, reason: d);
          }
          expect(find.textContaining('…'), findsNothing);
        });
      }
    }
  });

  group('even paragraph edges', () {
    testWidgets('every step: even body copy, no Read more', (tester) async {
      await pump(
        tester,
        _FakeApi({
          ..._page(['']),
          'milestones': [
            {
              'year': '2011',
              'title': 'Foundation',
              'desc': 'Our journey began.',
            },
          ],
          'sections': [
            {
              'title': 'Our Mission',
              'icon': 'Target',
              'content': 'Line one\nLine two\n\nAfter a gap',
            },
          ],
        }),
      );
      expect(shows(tester, 'over a decade'), isTrue);
      for (final step in [
        'JOURNEY',
        '4 PILLARS',
        'PHILOSOPHY',
        'CUSTOM VIEWS',
      ]) {
        await openStep(tester, step);
        expect(tester.takeException(), isNull, reason: step);
        expect(find.text('Read more'), findsNothing, reason: step);
        if (step == 'JOURNEY') {
          expect(shows(tester, 'Our journey began.'), isTrue);
        }
        if (step == 'PHILOSOPHY') {
          // The admin's line breaks stay: each line its own paragraph, and
          // the blank line still separates the next block.
          final texts = tester
              .widgetList<ArticleText>(find.byType(ArticleText))
              .map((w) => w.text)
              .toList();
          expect(texts, containsAll(['LINE ONE\n\nLINE TWO', 'AFTER A GAP']));
        }
        if (step == 'CUSTOM VIEWS') {
          expect(shows(tester, 'EXPERIENCE THE FUTURE'), isTrue);
        }
      }
    });
  });

  group('fresh on every open', () {
    testWidgets('the guest About tab re-reads when opened again', (
      tester,
    ) async {
      final api = _FakeApi(_page(['/uploads/media/old.jpg']));
      await pump(tester, api);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AboutScreen)),
      );
      container.read(guestNavigationProvider.notifier).state = 2;
      await settle(tester);
      container.read(guestNavigationProvider.notifier).state = 0;
      await settle(tester);
      final calls = api.calls;

      api.page = _page(['/uploads/media/new.jpg']);
      container.read(guestNavigationProvider.notifier).state = 2;
      await settle(tester);

      expect(api.calls, calls + 1);
      expect(networkUrls(tester), contains('${_bucket}new.jpg'));
    });

    testWidgets('opened from a menu: loads on open', (tester) async {
      final api = _FakeApi(_page(['/uploads/media/a.jpg']));
      await pump(tester, api, embedded: false);
      expect(api.calls, 1);
    });
  });
}

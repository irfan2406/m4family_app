import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/services/push_notifications.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/live_sync_provider.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_portfolio_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/my_property_screen.dart';
import 'package:m4_mobile/presentation/widgets/flat_documents.dart';
import 'package:m4_mobile/presentation/widgets/live_sync_scope.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';
import 'package:m4_mobile/presentation/widgets/push_notifications_scope.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Backend (29 Dec 2026): the admin can add documents to a flat (allotment
/// letter, agreement, receipts). Owners see them on that flat's card in My
/// Properties: `documents` ({name, url, uploadedAt}, newest first) on each
/// row of GET /api/user/bookings (customer) and each holding of GET
/// /api/investor/holdings (investor). "Documents (10)", the 2 newest, "View
/// all 10 documents" → a scrolling list with full names and dates; tap a name
/// to open, a download icon; "No docs" when empty. My Properties reloads on
/// the bookings / documents live-update topics.

Map<String, dynamic> _doc(int i, {String ext = 'pdf'}) => {
  'name': 'Doc $i',
  'url': '/uploads/documents/doc-$i.$ext',
  // Newest first: Doc 1 on 27 Dec, Doc 2 on 26 Dec…
  'uploadedAt': '2026-12-${(28 - i).toString().padLeft(2, '0')}T10:00:00.000Z',
};

List<Map<String, dynamic>> _docs(int n) => [
  for (var i = 1; i <= n; i++) _doc(i),
];

Response _ok(Object? data) => Response(
  requestOptions: RequestOptions(path: '/'),
  statusCode: 200,
  data: {'status': true, 'data': data},
);

class _CustomerApi extends ApiClient {
  _CustomerApi(this.bookings) : super(baseUrl: 'http://localhost');

  List<Map<String, dynamic>> bookings;
  var calls = 0;

  @override
  Future<Response> getUserBookings() async {
    calls++;
    return _ok(bookings);
  }
}

class _InvestorApi extends ApiClient {
  _InvestorApi(this.holdings) : super(baseUrl: 'http://localhost');

  List<Map<String, dynamic>> holdings;
  var calls = 0;

  /// When set, the next answer waits for it (to look at the page meanwhile).
  Completer<void>? gate;

  @override
  Future<Response> getInvestorHoldings() async {
    calls++;
    final wait = gate;
    if (wait != null) await wait.future;
    return _ok({'holdings': holdings, 'summary': <String, Object>{}});
  }
}

/// Counts how often the notification list is fetched.
class _NotificationsApi extends ApiClient {
  _NotificationsApi() : super(baseUrl: 'http://localhost');

  var notificationReads = 0;

  @override
  Future<Response> getNotifications() async {
    notificationReads++;
    return _ok(const []);
  }
}

class _FakeLauncher extends UrlLauncherPlatform {
  final launched = <(String, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add((url, options.mode));
    return true;
  }
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic>? user) {
    state = AuthState(
      status: user == null ? AuthStatus.initial : AuthStatus.authenticated,
      user: user,
      role: user?['role']?.toString(),
      bootstrapped: true,
    );
  }
}

/// The server behind the live-update checker: the five public lists answer
/// with a fixed ETag; `/api/sync/version` with [personal].
class _SyncServer implements HttpClientAdapter {
  /// The personal times; without `bookings` the answer is the one an expired
  /// or invalid token gets.
  Map<String, Object?> personal = {};
  int syncStatus = 200;
  final requests = <String>[];

  /// The If-None-Match sent with each /api/sync/version request, and how many
  /// were answered with an empty 304.
  final syncTags = <String?>[];
  var notModified = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    requests.add(path);
    const json = {
      'content-type': ['application/json'],
    };
    if (path == '/api/sync/version') {
      final sent = options.headers['If-None-Match']?.toString();
      syncTags.add(sent);
      if (syncStatus == 503) {
        return ResponseBody.fromString(
          jsonEncode({
            'status': false,
            'code': 'SYNC_UNAVAILABLE',
            'message': 'Sync is not available right now',
          }),
          503,
          headers: json,
        );
      }
      final body = jsonEncode({
        'status': syncStatus == 200,
        'message': 'Last changes',
        'data': {'catalog': '2026-12-29T06:45:48.946Z', ...personal},
      });
      final etag = 'W/"${body.hashCode}"';
      if (syncStatus == 200 && sent == etag) {
        notModified++;
        return ResponseBody.fromString('', 304);
      }
      return ResponseBody.fromString(
        body,
        syncStatus,
        headers: {
          ...json,
          'etag': [etag],
        },
      );
    }
    final etag = '"$path"';
    if (options.headers['If-None-Match'] == etag) {
      return ResponseBody.fromString('', 304);
    }
    return ResponseBody.fromString(
      jsonEncode({'status': true, 'data': const []}),
      200,
      headers: {
        ...json,
        'etag': [etag],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    // Every request waits for the app's name and version, looked up once.
    PackageInfo.setMockInitialValues(
      appName: 'M4',
      packageName: 'm4',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
  });
  tearDown(FlatDocumentActions.reset);

  Future<void> settle(WidgetTester t, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    t.takeException(); // the wide test font
  }

  /// Records the documents tapped and downloaded.
  ({List<String> opened, List<String> downloaded}) recordTaps() {
    final opened = <String>[];
    final downloaded = <String>[];
    FlatDocumentActions.open = (_, doc) async => opened.add(doc.name);
    FlatDocumentActions.download = (_, doc) async => downloaded.add(doc.name);
    return (opened: opened, downloaded: downloaded);
  }

  group('the documents data', () {
    test('name, url and date as sent, newest first kept', () {
      final docs = FlatDocument.listFrom(_docs(3));
      expect(docs.map((d) => d.name), ['Doc 1', 'Doc 2', 'Doc 3']);
      expect(docs.first.url, '/uploads/documents/doc-1.pdf');
      expect(docs.first.uploadedAt, '2026-12-27T10:00:00.000Z');
    });

    test('nothing usable gives no documents', () {
      expect(FlatDocument.listFrom(null), isEmpty);
      expect(FlatDocument.listFrom(const []), isEmpty);
      expect(FlatDocument.listFrom('x'), isEmpty);
      expect(
        FlatDocument.listFrom([
          {'name': '', 'url': ''},
        ]),
        isEmpty,
      );
    });

    test('a nameless document is named after its file', () {
      final d = FlatDocument.listFrom([
        {'url': '/uploads/documents/Allotment%20Letter.pdf'},
      ]).single;
      expect(d.name, 'Allotment Letter.pdf');
    });

    test('file type, picture or not, saved name', () {
      final pdf = FlatDocument.listFrom([_doc(1)]).single;
      expect(pdf.extension, 'pdf');
      expect(pdf.isPicture, isFalse);
      expect(pdf.fileName, 'Doc 1.pdf');

      final jpg = FlatDocument.listFrom([_doc(2, ext: 'JPG')]).single;
      expect(jpg.isPicture, isTrue);

      const named = FlatDocument(
        name: 'Receipt #4/2026.pdf',
        url: '/uploads/documents/doc-9.pdf',
      );
      expect(named.fileName, 'Receipt 42026.pdf');

      const noType = FlatDocument(name: 'Agreement', url: '/uploads/doc-77');
      expect(noType.extension, '');
      expect(noType.fileName, 'Agreement');
    });

    test('a very long name is cut for the saved file, keeping its type', () {
      const long = FlatDocument(
        name:
            'Agreement for Sale between M4 Group and the Owner of Flat 1203, Tower A, Skai, Mazgaon, signed and registered on 15 December 2026 (final copy)',
        url: '/uploads/documents/agreement.pdf',
      );
      expect(long.fileName.endsWith('.pdf'), isTrue);
      expect(
        long.fileName.length,
        lessThanOrEqualTo(FlatDocument.maxFileNameLength + 4),
      );
      expect(long.fileName.startsWith('Agreement for Sale between M4'), isTrue);
      // A name that already ends in its type gets it once.
      const typed = FlatDocument(name: 'Receipt.PDF', url: '/u/r.pdf');
      expect(typed.fileName, 'Receipt.pdf');
    });

    test('the same document twice is equal (no needless reloads)', () {
      expect(FlatDocument.listFrom(_docs(2)), FlatDocument.listFrom(_docs(2)));
      expect(
        FlatDocument.listFrom([_doc(1)]).single ==
            FlatDocument.listFrom([_doc(2)]).single,
        isFalse,
      );
    });

    test('the date is the India date', () {
      const lateNight = FlatDocument(
        name: 'a',
        url: '/a.pdf',
        uploadedAt: '2026-12-28T20:00:00.000Z', // 29 Dec, 1:30 am in India
      );
      expect(lateNight.dateText, '29 Dec 2026');
      const bare = FlatDocument(name: 'a', url: '/a', uploadedAt: '2026-12-05');
      expect(bare.dateText, '5 Dec 2026');
      const none = FlatDocument(name: 'a', url: '/a');
      expect(none.dateText, isNull);
    });

    test('a SYNC push names its topics as text', () {
      expect(syncTopicsFromPush('bookings,documents'), {
        SyncTopic.bookings,
        SyncTopic.documents,
      });
      expect(syncTopicsFromPush(' catalog , custom-views,tracker'), {
        SyncTopic.catalog,
      });
      expect(syncTopicsFromPush(null), isEmpty);
      expect(SyncTopic.documents.isPersonal, isTrue);
      expect(SyncTopic.catalog.isPersonal, isFalse);
    });
  });

  group('the Documents section', () {
    Future<void> show(
      WidgetTester t,
      int n, {
      bool caps = false,
      ApiClient? api,
      List<Map<String, dynamic>>? raw,
    }) async {
      t.view.devicePixelRatio = 1.0;
      t.view.physicalSize = const Size(411, 900);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(
              api ?? ApiClient(baseUrl: 'http://localhost'),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(20),
                child: FlatDocumentsSection(
                  documents: FlatDocument.listFrom(raw ?? _docs(n)),
                  ink: Colors.black,
                  accent: Colors.teal,
                  caps: caps,
                  sheetSubtitle: 'Skai · Unit 1203',
                ),
              ),
            ),
          ),
        ),
      );
      await settle(t);
    }

    testWidgets('no documents: "No docs"', (t) async {
      await show(t, 0);
      expect(find.text('No docs'), findsOneWidget);
      expect(find.byType(FlatDocumentRow), findsNothing);
      expect(find.textContaining('View all'), findsNothing);
    });

    testWidgets('one: just it, no View all', (t) async {
      await show(t, 1);
      expect(find.text('Documents (1)'), findsOneWidget);
      expect(find.byType(FlatDocumentRow), findsOneWidget);
      expect(find.text('Doc 1'), findsOneWidget);
      expect(find.textContaining('View all'), findsNothing);
      expect(find.text('No docs'), findsNothing);
    });

    testWidgets('a very long name: one line on the card, whole in the list', (
      t,
    ) async {
      await show(
        t,
        0,
        raw: [
          {
            'name':
                'Agreement for Sale between M4 Group and the Owner of Flat 1203, Tower A, Skai, Mazgaon, signed and registered on 15 December 2026 (final copy)',
            'url': '/uploads/documents/agreement.pdf',
            'uploadedAt': '2026-12-27T10:00:00.000Z',
          },
          _doc(2),
          _doc(3),
        ],
      );
      expect(t.takeException(), isNull);
      final onCard = find.text(
        'Agreement for Sale between M4 Group and the Owner of Flat 1203, Tower A, Skai, Mazgaon, signed and registered on 15 December 2026 (final copy)',
      );
      expect(t.widget<Text>(onCard).maxLines, 1);
      expect(t.widget<Text>(onCard).overflow, TextOverflow.ellipsis);
      // Still room for the download button beside it.
      expect(
        t.getRect(onCard).right,
        lessThan(t.getRect(find.byIcon(LucideIcons.download).first).left),
      );
      expect(t.getSize(onCard).height, lessThan(24));

      await t.tap(find.text('View all 3 documents'));
      await settle(t);
      final inList = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(
          'Agreement for Sale between M4 Group and the Owner of Flat 1203, Tower A, Skai, Mazgaon, signed and registered on 15 December 2026 (final copy)',
        ),
      );
      expect(t.widget<Text>(inList).maxLines, isNull);
      // Wrapped over several lines, not cut.
      expect(t.getSize(inList).height, greaterThan(40));
      expect(t.takeException(), isNull);
    });

    testWidgets('a document without a date shows no date', (t) async {
      await show(
        t,
        0,
        raw: [
          _doc(1),
          {'name': 'Undated Receipt', 'url': '/uploads/documents/r.pdf'},
          {'name': 'Bad Date', 'url': '/u/b.pdf', 'uploadedAt': 'soon'},
        ],
      );
      await t.tap(find.text('View all 3 documents'));
      await settle(t);
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('27 Dec 2026')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Undated Receipt')),
        findsOneWidget,
      );
      // Only the first document has a date line.
      expect(
        find.descendant(
          of: find.descendant(
            of: sheet,
            matching: find.byType(FlatDocumentRow),
          ),
          matching: find.textContaining(RegExp(r'\d{4}$')),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('two: both listed, no View all', (t) async {
      await show(t, 2);
      expect(find.text('Documents (2)'), findsOneWidget);
      expect(find.text('Doc 1'), findsOneWidget);
      expect(find.text('Doc 2'), findsOneWidget);
      expect(find.textContaining('View all'), findsNothing);
      expect(find.text('No docs'), findsNothing);
    });

    testWidgets('ten: the 2 newest, then View all 10 documents', (t) async {
      await show(t, 10);
      expect(find.text('Documents (10)'), findsOneWidget);
      expect(find.byType(FlatDocumentRow), findsNWidgets(2));
      expect(find.text('Doc 1'), findsOneWidget);
      expect(find.text('Doc 2'), findsOneWidget);
      expect(find.text('Doc 3'), findsNothing);
      expect(find.text('View all 10 documents'), findsOneWidget);
      // One line each on the card.
      final name = t.widget<Text>(find.text('Doc 1'));
      expect(name.maxLines, 1);
    });

    testWidgets('View all: every document, full name and date, scrolling', (
      t,
    ) async {
      await show(t, 10);
      await t.tap(find.text('View all 10 documents'));
      await settle(t);
      expect(find.text('Skai · Unit 1203'), findsOneWidget);
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Documents (10)')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('27 Dec 2026')),
        findsOneWidget,
      );
      final list = find.descendant(
        of: sheet,
        matching: find.byType(Scrollable),
      );
      await t.scrollUntilVisible(
        find.descendant(of: sheet, matching: find.text('Doc 10')),
        200,
        scrollable: list.first,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Doc 10')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('18 Dec 2026')),
        findsOneWidget,
      );
      // Full names: not cut to one line.
      final name = t.widget<Text>(
        find.descendant(of: sheet, matching: find.text('Doc 10')),
      );
      expect(name.maxLines, isNull);
      await t.tap(find.byTooltip('Close'));
      await settle(t);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('a name opens it; the icon downloads it', (t) async {
      final taps = recordTaps();
      await show(t, 3);
      await t.tap(find.text('Doc 2'));
      await t.tap(find.bySemanticsLabel('Download Doc 1'));
      await settle(t);
      expect(taps.opened, ['Doc 2']);
      expect(taps.downloaded, ['Doc 1']);

      await t.tap(find.text('View all 3 documents'));
      await settle(t);
      await t.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Doc 3'),
        ),
      );
      await settle(t);
      expect(taps.opened, ['Doc 2', 'Doc 3']);
    });

    testWidgets('in capitals for the customer card', (t) async {
      await show(t, 3, caps: true);
      expect(find.text('DOCUMENTS (3)'), findsOneWidget);
      expect(find.text('VIEW ALL 3 DOCUMENTS'), findsOneWidget);
      expect(find.text('Doc 1'), findsOneWidget); // names as the admin wrote
      await show(t, 0, caps: true);
      expect(find.text('NO DOCS'), findsOneWidget);
    });

    testWidgets('a PDF opens in the phone viewer at its full address', (
      t,
    ) async {
      final launcher = _FakeLauncher();
      final before = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = before);
      await show(t, 1, api: ApiClient(baseUrl: 'https://api.mym4family.com'));
      await t.tap(find.text('Doc 1'));
      await settle(t);
      expect(launcher.launched, [
        (
          'https://api.mym4family.com/uploads/documents/doc-1.pdf',
          PreferredLaunchMode.externalApplication,
        ),
      ]);
    });

    testWidgets('a picture opens full screen inside the app', (t) async {
      final launcher = _FakeLauncher();
      final before = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = before);
      t.view.devicePixelRatio = 1.0;
      t.view.physicalSize = const Size(411, 900);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(
              ApiClient(baseUrl: 'http://localhost'),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: FlatDocumentsSection(
                documents: FlatDocument.listFrom([_doc(1, ext: 'jpg')]),
                ink: Colors.black,
                accent: Colors.teal,
              ),
            ),
          ),
        ),
      );
      await settle(t);
      expect(find.byIcon(LucideIcons.image), findsOneWidget);
      await t.tap(find.text('Doc 1'));
      await settle(t);
      expect(launcher.launched, isEmpty);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byTooltip('Download'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await settle(t);
      expect(find.byType(InteractiveViewer), findsNothing);
    });

    testWidgets('other file types open in the phone, never as a picture', (
      t,
    ) async {
      final launcher = _FakeLauncher();
      final before = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = before);
      await show(
        t,
        0,
        api: ApiClient(baseUrl: 'https://api.mym4family.com'),
        raw: [
          {'name': 'Floor Plan', 'url': '/uploads/documents/plan.docx'},
          {'name': 'Possession Note', 'url': '/uploads/documents/note-77'},
        ],
      );
      expect(find.byIcon(LucideIcons.image), findsNothing);
      expect(find.byIcon(LucideIcons.fileText), findsNWidgets(2));
      await t.tap(find.text('Floor Plan'));
      await settle(t);
      await t.tap(find.text('Possession Note'));
      await settle(t);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(launcher.launched.map((e) => e.$1), [
        'https://api.mym4family.com/uploads/documents/plan.docx',
        'https://api.mym4family.com/uploads/documents/note-77',
      ]);
    });

    testWidgets('a full address is used as sent', (t) async {
      final launcher = _FakeLauncher();
      final before = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = before);
      await show(
        t,
        0,
        api: ApiClient(baseUrl: 'https://api.mym4family.com'),
        raw: [
          {
            'name': 'Letter',
            'url': 'https://pub-x.r2.dev/m4/documents/letter.pdf',
          },
        ],
      );
      await t.tap(find.text('Letter'));
      await settle(t);
      expect(
        launcher.launched.single.$1,
        'https://pub-x.r2.dev/m4/documents/letter.pdf',
      );
    });
  });

  group('customer My Properties', () {
    Map<String, dynamic> booking(
      String id, {
      String status = 'confirmed',
      List<Map<String, dynamic>> documents = const [],
    }) => {
      '_id': id,
      'bookingId': 'BK-$id',
      'status': status,
      'project': {
        'title': 'Skai',
        'location': {'name': 'Mazgaon'},
      },
      'unitNumber': '1203',
      'configuration': '3 BHK',
      'floor': '12',
      'documents': documents,
    };

    Future<ProviderContainer> open(WidgetTester t, _CustomerApi api) async {
      t.view.devicePixelRatio = 1.0;
      t.view.physicalSize = const Size(411, 2400);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: const MaterialApp(home: MyPropertyScreen()),
        ),
      );
      await settle(t, 10);
      return ProviderScope.containerOf(
        t.element(find.byType(MyPropertyScreen)),
      );
    }

    testWidgets('the card lists the documents instead of "3 DOCS"', (t) async {
      final taps = recordTaps();
      await open(t, _CustomerApi([booking('b1', documents: _docs(3))]));
      expect(find.text('3 DOCS'), findsNothing);
      expect(find.text('DOCUMENTS (3)'), findsOneWidget);
      expect(find.text('Doc 1'), findsOneWidget);
      expect(find.text('Doc 2'), findsOneWidget);
      expect(find.text('Doc 3'), findsNothing);
      expect(find.text('VIEW ALL 3 DOCUMENTS'), findsOneWidget);
      // Between the details and CUSTOMISE UNIT.
      final docsY = t.getCenter(find.text('DOCUMENTS (3)')).dy;
      expect(docsY > t.getCenter(find.text('FLOOR')).dy, isTrue);
      expect(docsY < t.getCenter(find.text('CUSTOMISE UNIT')).dy, isTrue);

      await t.tap(find.text('Doc 1'));
      await settle(t);
      expect(taps.opened, ['Doc 1']);

      await t.tap(find.text('VIEW ALL 3 DOCUMENTS'));
      await settle(t);
      expect(find.text('SKAI · UNIT 1203'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Doc 3'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('no documents: NO DOCS; PAY STATUS keeps its place', (t) async {
      await open(t, _CustomerApi([booking('b2', status: 'pending')]));
      expect(find.text('NO DOCS'), findsOneWidget);
      expect(find.text('PAY STATUS'), findsOneWidget);
      // Still the middle third of the row, as before.
      final x = t.getCenter(find.text('PAY STATUS')).dx;
      expect(x, moreOrLessEquals(411 / 2, epsilon: 2));
    });

    testWidgets('reloads when the admin adds a document (live topics)', (
      t,
    ) async {
      final api = _CustomerApi([booking('b1', documents: _docs(1))]);
      final container = await open(t, api);
      expect(find.text('DOCUMENTS (1)'), findsOneWidget);
      expect(api.calls, 1);

      // Something else changed: no reload.
      container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(1, {
        SyncTopic.catalog,
      });
      await settle(t);
      expect(api.calls, 1);

      api.bookings = [booking('b1', documents: _docs(4))];
      container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(2, {
        SyncTopic.documents,
      });
      await settle(t);
      expect(api.calls, 2);
      expect(find.text('DOCUMENTS (4)'), findsOneWidget);

      api.bookings = [booking('b1')];
      container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(3, {
        SyncTopic.bookings,
      });
      await settle(t);
      expect(api.calls, 3);
      expect(find.text('NO DOCS'), findsOneWidget);
    });
  });

  group('a document the admin removes', () {
    Map<String, dynamic> booking(List<Map<String, dynamic>> documents) => {
      '_id': 'b1',
      'bookingId': 'BK-1',
      'status': 'confirmed',
      'project': {'title': 'Skai'},
      'unitNumber': '1203',
      'documents': documents,
    };

    Future<ProviderContainer> open(WidgetTester t, _CustomerApi api) async {
      t.view.devicePixelRatio = 1.0;
      t.view.physicalSize = const Size(411, 2400);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: const MaterialApp(home: MyPropertyScreen()),
        ),
      );
      await settle(t, 10);
      return ProviderScope.containerOf(
        t.element(find.byType(MyPropertyScreen)),
      );
    }

    void documentsChanged(ProviderContainer c, int version) =>
        c.read(liveSyncProvider.notifier).state = LiveSyncEvent(version, const {
          SyncTopic.documents,
        });

    testWidgets('leaves the card', (t) async {
      final api = _CustomerApi([booking(_docs(3))]);
      final container = await open(t, api);
      expect(find.text('Doc 2'), findsOneWidget);
      expect(find.text('VIEW ALL 3 DOCUMENTS'), findsOneWidget);

      api.bookings = [
        booking([_doc(1), _doc(3)]),
      ];
      documentsChanged(container, 1);
      await settle(t);
      expect(find.text('Doc 2'), findsNothing);
      expect(find.text('Doc 3'), findsOneWidget);
      expect(find.text('DOCUMENTS (2)'), findsOneWidget);
      expect(find.textContaining('VIEW ALL'), findsNothing);
    });

    testWidgets('leaves an open View all list too', (t) async {
      final api = _CustomerApi([booking(_docs(4))]);
      final container = await open(t, api);
      await t.tap(find.text('VIEW ALL 4 DOCUMENTS'));
      await settle(t);
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Doc 3')),
        findsOneWidget,
      );

      api.bookings = [
        booking([_doc(1), _doc(2), _doc(4)]),
      ];
      documentsChanged(container, 1);
      await settle(t);
      expect(t.takeException(), isNull);
      expect(
        find.descendant(of: sheet, matching: find.text('Doc 3')),
        findsNothing,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Documents (3)')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Doc 4')),
        findsOneWidget,
      );

      // The last ones go: the open list says so.
      api.bookings = [booking(const [])];
      documentsChanged(container, 2);
      await settle(t);
      expect(
        find.descendant(of: sheet, matching: find.text('No docs')),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Close'));
      await settle(t);
      expect(find.text('NO DOCS'), findsOneWidget);
    });
  });

  group('investor My Properties', () {
    Map<String, dynamic> unit(
      String id, {
      List<Map<String, dynamic>> documents = const [],
    }) => {
      'kind': 'unit',
      'status': 'Active',
      'project': {
        '_id': 'p-$id',
        'title': 'Skai $id',
        'location': {'name': 'Mazgaon'},
      },
      'unit': {
        'unitNumber': '12$id',
        'floor': '12',
        'configuration': '3 BHK',
        'carpetArea': 1200,
      },
      'purchaseDate': '2026-12-15',
      'documents': documents,
    };
    final stake = {
      'kind': 'stake',
      'status': 'Active',
      'project': {'_id': 'p-s', 'title': 'Aurum'},
      'squareFeet': 500,
    };

    Future<(GoRouter, ProviderContainer)> open(
      WidgetTester t,
      _InvestorApi api,
    ) async {
      t.view.devicePixelRatio = 1.0;
      t.view.physicalSize = const Size(411, 2600);
      addTearDown(t.view.reset);
      final router = GoRouter(
        initialLocation: '/investor/portfolio',
        routes: [
          GoRoute(
            path: '/investor/portfolio',
            builder: (_, _) => const InvestorPortfolioScreen(),
          ),
          GoRoute(
            path: '/investor/projects/:id',
            builder: (_, s) =>
                Scaffold(body: Text('property ${s.pathParameters['id']}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await settle(t, 10);
      return (
        router,
        ProviderScope.containerOf(
          t.element(find.byType(InvestorPortfolioScreen)),
        ),
      );
    }

    testWidgets('unit cards list their documents; a stake has none', (t) async {
      await open(
        t,
        _InvestorApi([unit('1', documents: _docs(3)), unit('2'), stake]),
      );
      expect(find.text('Documents (3)'), findsOneWidget);
      expect(find.text('Doc 1'), findsOneWidget);
      expect(find.text('Doc 2'), findsOneWidget);
      expect(find.text('Doc 3'), findsNothing);
      expect(find.text('View all 3 documents'), findsOneWidget);
      // On the heading's line, not a button of its own: the cards stay small.
      expect(
        t.getCenter(find.text('View all 3 documents')).dy,
        moreOrLessEquals(
          t.getCenter(find.text('Documents (3)')).dy,
          epsilon: 1,
        ),
      );
      expect(find.byType(OutlinedButton), findsNothing);
      // At the right edge, in line with the download buttons.
      expect(
        t
            .getRect(
              find.ancestor(
                of: find.text('View all 3 documents'),
                matching: find.byType(MinTapArea),
              ),
            )
            .right,
        moreOrLessEquals(
          t.getRect(find.byType(FlatDocumentRow).first).right,
          epsilon: 1,
        ),
      );
      // Large text: nothing cut off or spilling over.
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pump();
      expect(t.takeException(), isNull);
      t.platformDispatcher.clearTextScaleFactorTestValue();
      await t.pump();
      // The second flat has none: "No docs" beside its status, no list. The
      // stake shows neither.
      expect(find.textContaining('Documents ('), findsOneWidget);
      expect(find.byType(FlatDocumentRow), findsNWidgets(2));
      expect(find.byType(NoDocumentsTag), findsOneWidget);
      expect(find.text('No docs'), findsOneWidget);
      final tag = t.getCenter(find.byType(NoDocumentsTag));
      final pills = find.text('ALLOTTED');
      expect(pills, findsNWidgets(2));
      expect(tag.dy, moreOrLessEquals(t.getCenter(pills.at(1)).dy, epsilon: 1));
      expect(tag.dx > t.getCenter(pills.at(1)).dx, isTrue);
    });

    testWidgets('"No docs" never makes a card taller', (t) async {
      // The tag sits on the status line and is never taller than the pill,
      // so three cards still fit on one screen (investor_my_properties_test).
      await open(t, _InvestorApi([unit('1')]));
      final pill = t.getRect(
        find
            .ancestor(
              of: find.text('ALLOTTED'),
              matching: find.byType(Container),
            )
            .first,
      );
      final tag = t.getRect(find.byType(NoDocumentsTag));
      expect(tag.height, lessThanOrEqualTo(pill.height + 0.5));
      expect(tag.center.dy, moreOrLessEquals(pill.center.dy, epsilon: 1));
      expect(tag.left, greaterThan(pill.right));
      expect(find.textContaining('Documents'), findsNothing);
      expect(find.byType(FlatDocumentRow), findsNothing);

      // Large text: still one line, nothing cut off.
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pump();
      expect(t.takeException(), isNull);
      final big = t.getRect(find.byType(NoDocumentsTag));
      final bigPill = t.getRect(
        find
            .ancestor(
              of: find.text('ALLOTTED'),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(big.center.dy, moreOrLessEquals(bigPill.center.dy, epsilon: 1));
    });

    testWidgets('a tap on a document opens it, not the property', (t) async {
      final taps = recordTaps();
      await open(t, _InvestorApi([unit('1', documents: _docs(3))]));
      await t.tap(find.text('Doc 2'));
      await settle(t);
      expect(taps.opened, ['Doc 2']);
      expect(find.byType(InvestorPortfolioScreen), findsOneWidget);
      expect(find.textContaining('property '), findsNothing);

      // The heading area doesn't open the property either.
      await t.tap(find.text('Documents (3)'));
      await settle(t);
      expect(find.textContaining('property '), findsNothing);

      await t.tap(find.text('View all 3 documents'));
      await settle(t);
      expect(find.text('Skai 1 · Unit 121'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await settle(t);

      // The rest of the card still opens it.
      await t.tap(find.text('SKAI 1'));
      await settle(t);
      expect(find.text('property p-1'), findsOneWidget);
    });

    testWidgets('one document: listed, no View all', (t) async {
      await open(t, _InvestorApi([unit('1', documents: _docs(1))]));
      expect(find.text('Documents (1)'), findsOneWidget);
      expect(find.byType(FlatDocumentRow), findsOneWidget);
      expect(find.textContaining('View all'), findsNothing);
      expect(find.byType(NoDocumentsTag), findsNothing);
    });

    testWidgets('the last document removed: the open list and card follow', (
      t,
    ) async {
      final api = _InvestorApi([unit('1', documents: _docs(3))]);
      final (_, container) = await open(t, api);
      await t.tap(find.text('View all 3 documents'));
      await settle(t);
      final sheet = find.byType(BottomSheet);

      api.holdings = [unit('1')];
      container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(1, {
        SyncTopic.documents,
      });
      await settle(t);
      expect(t.takeException(), isNull);
      expect(
        find.descendant(of: sheet, matching: find.text('No docs')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Doc 1')),
        findsNothing,
      );
      await t.tap(find.byTooltip('Close'));
      await settle(t);
      expect(find.byType(FlatDocumentRow), findsNothing);
      expect(find.byType(NoDocumentsTag), findsOneWidget);

      // And back: the admin adds one again.
      api.holdings = [unit('1', documents: _docs(1))];
      container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(2, {
        SyncTopic.documents,
      });
      await settle(t);
      expect(find.text('Documents (1)'), findsOneWidget);
      expect(find.byType(NoDocumentsTag), findsNothing);
    });

    testWidgets('reloads in place on the live topics, no spinner', (t) async {
      final api = _InvestorApi([unit('1', documents: _docs(1))]);
      final (_, container) = await open(t, api);
      expect(find.text('Documents (1)'), findsOneWidget);

      api.holdings = [unit('1', documents: _docs(5))];
      api.gate = Completer<void>();
      container.read(liveSyncProvider.notifier).state = const LiveSyncEvent(1, {
        SyncTopic.documents,
      });
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      // While it loads, the cards stay.
      expect(api.calls, 2);
      expect(find.text('Documents (1)'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      api.gate!.complete();
      api.gate = null;
      await settle(t);
      expect(find.text('Documents (5)'), findsOneWidget);
      expect(find.text('View all 5 documents'), findsOneWidget);
    });
  });

  group('live topics from the server', () {
    Future<void> wait(WidgetTester t, int rounds) async {
      for (var i = 0; i < rounds; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await t.pump(const Duration(milliseconds: 500));
      }
    }

    Future<(ProviderContainer, List<Set<SyncTopic>>, ApiClient)> open(
      WidgetTester t,
      _SyncServer server, {
      Map<String, dynamic>? user = const {'_id': 'u1', 'role': 'user'},
    }) async {
      final api = ApiClient(baseUrl: 'http://api.example.com');
      api.dio.httpClientAdapter = server;
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            authProvider.overrideWith((ref) => _FixedAuth(api, user)),
          ],
          child: const LiveSyncScope(child: SizedBox()),
        ),
      );
      final container = ProviderScope.containerOf(
        t.element(find.byType(SizedBox)),
      );
      final events = <Set<SyncTopic>>[];
      container.listen<LiveSyncEvent>(
        liveSyncProvider,
        (_, next) => events.add(next.topics),
      );
      await wait(t, 3); // the first round only records the baseline
      return (container, events, api);
    }

    testWidgets('signed in: a new documents time reloads My Properties', (
      t,
    ) async {
      final server = _SyncServer()
        ..personal = {
          'bookings': '2026-12-20T10:00:00.000Z',
          'documents': '2026-12-20T10:00:00.000Z',
        };
      final (_, events, _) = await open(t, server);
      expect(server.requests, contains('/api/sync/version'));
      expect(events, isEmpty);

      server.personal = {
        ...server.personal,
        'documents': '2026-12-29T11:00:00.000Z',
      };
      await wait(t, 22); // the next round (every 10 s)
      expect(events, [
        {SyncTopic.documents},
      ]);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('the first document ever counts as a change', (t) async {
      final server = _SyncServer()
        ..personal = {'bookings': '2026-12-20T10:00:00.000Z'};
      final (_, events, _) = await open(t, server);
      server.personal = {
        ...server.personal,
        'documents': '2026-12-29T11:00:00.000Z',
      };
      await wait(t, 22);
      expect(events, [
        {SyncTopic.documents},
      ]);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('signed out: the personal address is never asked', (t) async {
      final server = _SyncServer();
      await open(t, server, user: null);
      await wait(t, 22);
      expect(server.requests, isNot(contains('/api/sync/version')));
      expect(server.requests, contains('/api/catalog/projects'));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a 401 there signs no one out', (t) async {
      final server = _SyncServer()..syncStatus = 401;
      final (_, events, api) = await open(t, server);
      final expired = <String>[];
      api.onSessionExpired = expired.add;
      await wait(t, 22);
      expect(events, isEmpty);
      expect(expired, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a SYNC push reloads at once, before the next round', (
      t,
    ) async {
      final server = _SyncServer()
        ..personal = {
          'bookings': '2026-12-20T10:00:00.000Z',
          'documents': '2026-12-20T10:00:00.000Z',
        };
      final (container, events, _) = await open(t, server);
      server.requests.clear();

      // The push arrives; the server's time may not show it yet.
      container.read(syncPushProvider.notifier).state = const LiveSyncEvent(1, {
        SyncTopic.documents,
        SyncTopic.bookings,
      });
      await wait(t, 2); // well under the 10 s round
      expect(server.requests, contains('/api/sync/version'));
      expect(events, [
        {SyncTopic.documents, SyncTopic.bookings},
      ]);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a push about a public list still goes by its ETag', (t) async {
      final server = _SyncServer();
      final (container, events, _) = await open(t, server);
      container.read(syncPushProvider.notifier).state = const LiveSyncEvent(1, {
        SyncTopic.catalog,
      });
      await wait(t, 2);
      // Unchanged ETag: nothing to reload.
      expect(events, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    const times = {
      'bookings': '2026-12-20T10:00:00.000Z',
      'payments': '2026-12-20T10:00:00.000Z',
      'documents': '2026-12-20T10:00:00.000Z',
    };

    testWidgets('an unchanged answer comes back as an empty 304', (t) async {
      final server = _SyncServer()..personal = {...times};
      final (_, events, _) = await open(t, server);
      await wait(t, 22); // the next round
      // The ETag of the first answer went back, and nothing was resent.
      expect(server.syncTags.first, isNull);
      expect(server.syncTags.skip(1), everyElement(startsWith('W/"')));
      expect(server.notModified, greaterThan(0));
      expect(events, isEmpty);

      // A change gives a new answer (200) and a reload.
      server.personal = {...times, 'documents': '2026-12-29T11:00:00.000Z'};
      await wait(t, 22);
      expect(events, [
        {SyncTopic.documents},
      ]);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('an expired sign-in (no bookings in the answer) is no change', (
      t,
    ) async {
      final server = _SyncServer()..personal = {...times};
      final (_, events, _) = await open(t, server);

      // The token stops working: still 200, without the personal times.
      server.personal = {};
      await wait(t, 22);
      expect(events, isEmpty);

      // It works again, nothing changed meanwhile: still no reload.
      server.personal = {...times};
      await wait(t, 22);
      expect(events, isEmpty);

      // A real change is still noticed.
      server.personal = {...times, 'bookings': '2026-12-29T11:00:00.000Z'};
      await wait(t, 22);
      expect(events, [
        {SyncTopic.bookings},
      ]);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('503 SYNC_UNAVAILABLE: My Properties loads its lists itself', (
      t,
    ) async {
      final server = _SyncServer()..personal = {...times};
      final (_, events, _) = await open(t, server);
      server.syncStatus = 503;
      await wait(t, 22);
      expect(events, isNotEmpty);
      expect(events.first, {SyncTopic.bookings, SyncTopic.documents});

      // Back to normal: no more reloads while nothing changes.
      server.syncStatus = 200;
      await wait(t, 22);
      events.clear();
      await wait(t, 22);
      expect(events, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('503 while signed out: nothing to reload', (t) async {
      final server = _SyncServer()..syncStatus = 503;
      final (_, events, _) = await open(t, server, user: null);
      await wait(t, 22);
      expect(events, isEmpty);
      expect(server.syncTags, isEmpty);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('nothing is checked while the app is in the background', (
      t,
    ) async {
      addTearDown(
        () =>
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      final server = _SyncServer()..personal = {...times};
      final (container, events, _) = await open(t, server);

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      server.requests.clear();
      await wait(t, 44); // 22 s: two rounds' worth
      expect(server.requests, isEmpty);

      // A push while hidden waits for the app to come back.
      container.read(syncPushProvider.notifier).state = const LiveSyncEvent(1, {
        SyncTopic.documents,
      });
      await wait(t, 4);
      expect(server.requests, isEmpty);
      expect(events, isEmpty);

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(t, 2); // at once, not after 10 s
      expect(server.requests, contains('/api/sync/version'));
      expect(events, [
        {SyncTopic.documents},
      ]);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('SYNC push topics', () {
    test('split at the commas; unknown topics are skipped', () {
      // The backend's example for a flat with a booking.
      expect(syncTopicsFromPush('bookings,payments,custom-views,documents'), {
        SyncTopic.bookings,
        SyncTopic.documents,
      });
      expect(syncTopicsFromPush('documents'), {SyncTopic.documents});
      expect(syncTopicsFromPush('catalog,content,referrals,tracker'), {
        SyncTopic.catalog,
        SyncTopic.content,
      });
    });

    const user = {'_id': 'u1', 'role': 'user'};
    Map<String, dynamic> push(String topics, [String? userId]) => {
      'type': 'SYNC',
      'topics': topics,
      'userId': ?userId,
    };

    test("another person's topics are dropped, public ones kept", () {
      expect(syncTopicsForUser(push('bookings,documents', 'u1'), user), {
        SyncTopic.bookings,
        SyncTopic.documents,
      });
      expect(
        syncTopicsForUser(push('bookings,documents', 'someone-else'), user),
        isEmpty,
      );
      expect(
        syncTopicsForUser(push('catalog,documents', 'someone-else'), user),
        {SyncTopic.catalog},
      );
      // No userId: not about one person.
      expect(syncTopicsForUser(push('documents'), user), {SyncTopic.documents});
      // The account's id as "id".
      expect(syncTopicsForUser(push('documents', 'i9'), const {'id': 'i9'}), {
        SyncTopic.documents,
      });
      // Signed out: decided later (no personal checks then).
      expect(syncTopicsForUser(push('documents', 'u1'), null), {
        SyncTopic.documents,
      });
    });
  });

  group('SYNC push through the push handler', () {
    Future<(ProviderContainer, _NotificationsApi)> open(WidgetTester t) async {
      final api = _NotificationsApi();
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('home')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            authProvider.overrideWith(
              (ref) => _FixedAuth(api, const {'_id': 'u1', 'role': 'user'}),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => PushNotificationsScope(
              router: router,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(t.element(find.text('home')));
      return (container, api);
    }

    testWidgets(
      "the user's own push reaches the check; no notification fetch",
      (t) async {
        final (container, api) = await open(t);
        final reads = api.notificationReads;
        PushNotifications.debugForeground({
          'type': 'SYNC',
          'topics': 'bookings,payments,custom-views,documents',
          'userId': 'u1',
        });
        await t.pump();
        final event = container.read(syncPushProvider);
        expect(event.version, 1);
        expect(event.topics, {SyncTopic.bookings, SyncTopic.documents});
        expect(api.notificationReads, reads);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets("another person's push is ignored", (t) async {
      final (container, api) = await open(t);
      final reads = api.notificationReads;
      PushNotifications.debugForeground({
        'type': 'SYNC',
        'topics': 'bookings,documents',
        'userId': 'someone-else',
      });
      await t.pump();
      expect(container.read(syncPushProvider).version, 0);

      // Their push with a public topic too: only that one counts.
      PushNotifications.debugForeground({
        'type': 'SYNC',
        'topics': 'catalog,documents',
        'userId': 'someone-else',
      });
      await t.pump();
      expect(container.read(syncPushProvider).topics, {SyncTopic.catalog});
      expect(api.notificationReads, reads);
    });
  });
}

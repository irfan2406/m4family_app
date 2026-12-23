import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/notification_provider.dart';
import 'package:m4_mobile/presentation/screens/notifications/notification_list_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opening a notification reads it (it stayed unread before), its pop-up
/// closes with DONE (the partner's said ACKNOWLEDGE), and the Notifications
/// page of every portal draws its icons in the brand green, never gold.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  final read = <String>[];

  Response _ok(dynamic data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getNotifications() async => _ok([
    {
      '_id': 'n1',
      'title': 'Offer',
      'message': 'Booking Rate Offer',
      'type': 'Announcement',
      'read': false,
      'createdAt': '2026-12-23T05:00:00.000Z',
    },
    {
      '_id': 'n2',
      'title': 'Old news',
      'message': 'Already read',
      'type': 'Announcement',
      'read': true,
      'createdAt': '2026-03-14T05:00:00.000Z',
    },
    // One of each other type (all read), for their icons.
    for (final (id, type) in [
      ('n3', 'success'),
      ('n4', 'alert'),
      ('n5', 'promotion'),
    ])
      {
        '_id': id,
        'title': 'Type $type',
        'message': 'A $type notification',
        'type': type,
        'read': true,
        'createdAt': '2026-03-10T05:00:00.000Z',
      },
  ]);

  @override
  Future<Response> markNotificationAsRead(String id) async {
    read.add(id);
    return _ok(null);
  }
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, String role) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: {'_id': 'u1', 'role': role},
      bootstrapped: true,
    );
  }
}

/// The old gold and its soft and deep shades.
const _golds = [Color(0xFFC5A35B), Color(0xFFD8BE86), Color(0xFFA8863F)];

/// Every colour drawn on screen that is (a shade of) the old gold, at any
/// opacity.
List<String> _goldOnScreen(WidgetTester tester) {
  bool isGold(Color? c) =>
      c != null &&
      _golds.any(
        (g) =>
            (c.r * 255).round() == (g.r * 255).round() &&
            (c.g * 255).round() == (g.g * 255).round() &&
            (c.b * 255).round() == (g.b * 255).round(),
      );
  final found = <String>[];
  // Every widget (find.byType(Widget) would match none: exact types only).
  for (final e in find.byWidgetPredicate((_) => true).evaluate()) {
    final w = e.widget;
    if (w is Icon && isGold(w.color)) found.add('icon ${w.icon}');
    if (w is Text && isGold(w.style?.color)) found.add('text ${w.data}');
    if (w is Container) {
      final d = w.decoration;
      if (d is BoxDecoration) {
        if (isGold(d.color)) found.add('box');
        final b = d.border;
        if (b is Border && isGold(b.top.color)) found.add('border');
      }
    }
  }
  return found;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    _FakeApi api,
    String role, {
    bool dark = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const NotificationListScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _FixedAuth(api, role)),
        ],
        child: MaterialApp.router(
          theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(NotificationListScreen)),
    );
  }

  bool isRead(ProviderContainer c, String id) => c
      .read(notificationProvider)
      .notifications
      .firstWhere((n) => n.id == id)
      .read;

  for (final role in ['cp', 'customer', 'investor']) {
    testWidgets('$role: opening a notification reads it; pop-up says DONE', (
      tester,
    ) async {
      final api = _FakeApi();
      final c = await pump(tester, api, role);
      expect(isRead(c, 'n1'), isFalse);
      expect(find.text('MARK ALL'), findsOneWidget);

      await tester.tap(find.text('OFFER'));
      await settle(tester);

      // The pop-up is open, and the notification is read already.
      expect(find.text('Booking Rate Offer'), findsWidgets);
      expect(find.text('DONE'), findsOneWidget);
      expect(find.text('ACKNOWLEDGE'), findsNothing);
      expect(api.read, ['n1']);
      expect(isRead(c, 'n1'), isTrue);

      await tester.tap(find.text('DONE'));
      await settle(tester);
      expect(find.text('DONE'), findsNothing);
      // Nothing unread is left, so the "mark all" pill goes away.
      expect(find.text('MARK ALL'), findsNothing);

      // Opening a read one again asks the server nothing more.
      await tester.tap(find.text('OLD NEWS'));
      await settle(tester);
      expect(api.read, ['n1']);
    });
  }

  // Brand green: deep green on cream, the light green in dark mode.
  for (final dark in [false, true]) {
    for (final role in ['cp', 'customer', 'investor']) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('$role Notifications ($mode): icons green, no gold', (
        tester,
      ) async {
        final api = _FakeApi();
        await pump(tester, api, role, dark: dark);
        final green = dark ? M4Theme.taglineAccent : M4Theme.deepGreen;
        expect(_goldOnScreen(tester), isEmpty, reason: 'list');
        for (final icon in [
          LucideIcons.bell,
          LucideIcons.checkCircle,
          LucideIcons.alertTriangle,
          LucideIcons.percent,
        ]) {
          final found = find.byIcon(icon);
          expect(found, findsWidgets, reason: '$icon on the list');
          expect(tester.widget<Icon>(found.first).color, green);
        }

        await tester.tap(find.text('OFFER'));
        await settle(tester);
        expect(_goldOnScreen(tester), isEmpty, reason: 'pop-up');
        final popupBell = tester.widget<Icon>(
          find.byIcon(LucideIcons.bell).last,
        );
        expect(popupBell.size, 36);
        expect(popupBell.color, green);
        final done = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
        final scheme =
            (dark ? M4Theme.darkTheme : M4Theme.lightTheme).colorScheme;
        expect(done.style?.backgroundColor?.resolve({}), scheme.onSurface);
      });
    }
  }
}

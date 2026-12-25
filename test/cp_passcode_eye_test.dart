import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_profile_settings_screen.dart';

/// Partner Settings › CHANGE ACCESS PASSCODE › UPDATE SECURITY PASSCODE.
/// The CURRENT, NEW and CONFIRM fields only ever showed dots, so a partner
/// could not check what they typed. Each now has an eye button to show or
/// hide it, like the partner login and Change Password pages.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://localhost');

  final changes = <String>[];

  @override
  Future<Response> getCurrentUser() async => Response(
    requestOptions: RequestOptions(path: '/api/auth/me'),
    statusCode: 200,
    data: {
      'status': true,
      'data': {'_id': 'u1', 'role': 'cp', 'firstName': 'Ravi'},
    },
  );

  @override
  Future<Response> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    changes.add(newPassword);
    return Response(
      requestOptions: RequestOptions(path: '/api/auth/change-password'),
      statusCode: 200,
      data: {'status': true},
    );
  }
}

class _SignedIn extends AuthNotifier {
  _SignedIn(super.api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: const {'_id': 'u1', 'role': 'cp', 'firstName': 'Ravi'},
      bootstrapped: true,
    );
  }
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

  Future<void> settle(WidgetTester t, [int frames = 4]) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<_FakeApi> openDialog(WidgetTester t) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(411, 1400);
    addTearDown(t.view.reset);
    final previous = FlutterError.onError;
    FlutterError.onError = (_) {}; // harness-only font / image errors
    addTearDown(() => FlutterError.onError = previous);
    final api = _FakeApi();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _SignedIn(api)),
        ],
        child: const MaterialApp(home: CpProfileSettingsScreen()),
      ),
    );
    await settle(t);
    final tile = find.text('CHANGE ACCESS PASSCODE');
    await t.ensureVisible(tile);
    await t.tap(tile);
    await settle(t);
    expect(find.text('UPDATE SECURITY PASSCODE'), findsOneWidget);
    return api;
  }

  Future<void> fill(WidgetTester t, String next) async {
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await t.enterText(fields.at(0), '123456');
    await t.enterText(fields.at(1), next);
    await t.enterText(fields.at(2), next);
    await t.tap(find.text('CONFIRM').last);
    await settle(t);
  }

  Finder fields() => find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(TextField),
  );

  bool hidden(WidgetTester t, int i) =>
      t.widget<TextField>(fields().at(i)).obscureText;

  Finder eye(int i) =>
      find.descendant(of: fields().at(i), matching: find.byType(IconButton));

  testWidgets('all three start hidden, each with an eye button', (t) async {
    await openDialog(t);
    expect(fields(), findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      expect(hidden(t, i), isTrue, reason: 'field $i');
      expect(eye(i), findsOneWidget, reason: 'field $i');
    }
    expect(find.byIcon(LucideIcons.eye), findsNWidgets(3));
    expect(find.byIcon(LucideIcons.eyeOff), findsNothing);
    expect(find.byTooltip('Show passcode'), findsNWidgets(3));
    await settle(t, 2);
  });

  for (final i in [0, 1, 2]) {
    testWidgets('the eye shows and hides field $i only', (t) async {
      await openDialog(t);
      await t.enterText(fields().at(i), '246810');
      await t.tap(eye(i));
      await t.pump();
      expect(hidden(t, i), isFalse);
      expect(
        find.descendant(of: eye(i), matching: find.byIcon(LucideIcons.eyeOff)),
        findsOneWidget,
      );
      expect(find.byTooltip('Hide passcode'), findsOneWidget);
      for (final other in [0, 1, 2].where((o) => o != i)) {
        expect(hidden(t, other), isTrue, reason: 'field $other');
      }
      // What was typed is kept.
      expect(t.widget<TextField>(fields().at(i)).controller!.text, '246810');
      await t.tap(eye(i));
      await t.pump();
      expect(hidden(t, i), isTrue);
      await settle(t, 2);
    });
  }

  testWidgets('stays shown while the keyboard opens and closes', (t) async {
    await openDialog(t);
    await t.tap(eye(1));
    await t.pump();
    expect(hidden(t, 1), isFalse);
    t.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(t.view.resetViewInsets);
    await settle(t, 2);
    expect(hidden(t, 1), isFalse);
    t.view.resetViewInsets();
    await settle(t, 2);
    expect(hidden(t, 1), isFalse);
    expect(hidden(t, 0), isTrue);
  });

  testWidgets('the code stays in the middle of the box', (t) async {
    await openDialog(t);
    for (var i = 0; i < 3; i++) {
      final box = t.getRect(fields().at(i));
      final text = t.getRect(
        find.descendant(
          of: fields().at(i),
          matching: find.byType(EditableText),
        ),
      );
      expect(
        (text.center.dx - box.center.dx).abs(),
        lessThan(1),
        reason: 'field $i',
      );
    }
    await settle(t, 2);
  });

  testWidgets('a shown passcode is still sent as typed', (t) async {
    final api = await openDialog(t);
    await t.enterText(fields().at(0), '123456');
    await t.enterText(fields().at(1), '654321');
    await t.enterText(fields().at(2), '654321');
    for (var i = 0; i < 3; i++) {
      await t.tap(eye(i));
      await t.pump();
    }
    await t.tap(find.text('CONFIRM').last);
    await settle(t);
    expect(api.changes, ['654321']);
    await settle(t, 14);
  });

  testWidgets('opened again: hidden again', (t) async {
    await openDialog(t);
    await t.tap(eye(0));
    await t.pump();
    await t.tap(find.text('CANCEL'));
    await settle(t);
    final tile = find.text('CHANGE ACCESS PASSCODE');
    await t.tap(tile);
    await settle(t);
    for (var i = 0; i < 3; i++) {
      expect(hidden(t, i), isTrue, reason: 'field $i');
    }
  });
}

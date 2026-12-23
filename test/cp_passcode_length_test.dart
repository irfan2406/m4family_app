import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_profile_settings_screen.dart';

/// Partner Settings › Change Access Passcode. PATCH /api/auth/change-password
/// needs at least 6 characters; the form let 4 through, and the server then
/// refused it. It now stops anything shorter than 6 itself.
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

  for (final short in ['1234', '12345']) {
    testWidgets('${short.length} digits are stopped here', (t) async {
      final api = await openDialog(t);
      await fill(t, short);
      expect(api.changes, isEmpty);
      expect(find.text('Passcode must be at least 6 digits'), findsOneWidget);
      await settle(t, 14);
    });
  }

  testWidgets('6 digits are sent', (t) async {
    final api = await openDialog(t);
    await fill(t, '654321');
    expect(api.changes, ['654321']);
    await settle(t, 14);
  });
}

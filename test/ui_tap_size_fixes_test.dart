import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_screen.dart';
import 'package:m4_mobile/presentation/screens/support/support_screen.dart';
import 'package:m4_mobile/presentation/widgets/m4_bottom_nav.dart';
import 'package:m4_mobile/presentation/widgets/min_tap_area.dart';

/// Dec 22 size check (customer portal): small buttons, and pages that broke
/// on a 320dp-wide phone. These pin the fixes.
class _FixedAuth extends AuthNotifier {
  _FixedAuth(super.api, Map<String, dynamic> user) {
    state = AuthState(user: user, bootstrapped: true);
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

  void smallPhone(WidgetTester tester) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
  }

  testWidgets('MinTapArea: a 16dp icon takes taps on a 48 x 48 area', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MinTapArea(
              label: 'Copy',
              onTap: () => taps++,
              child: const Icon(Icons.copy, size: 16),
            ),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(MinTapArea));
    expect(box.size, const Size(48, 48));
    // The drawing itself stays 16, in the middle.
    expect(tester.getSize(find.byType(Icon)), const Size(16, 16));
    expect(tester.getCenter(find.byType(Icon)), box.center);
    // A tap near the corner, well outside the 16dp icon, still counts.
    await tester.tapAt(box.topLeft + const Offset(3, 3));
    expect(taps, 1);
  });

  testWidgets('Profile fits a 320dp phone with a long name and email', (
    tester,
  ) async {
    smallPhone(tester);
    final api = ApiClient(baseUrl: 'http://localhost');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith(
            (ref) => _FixedAuth(api, {
              '_id': 'u1',
              'role': 'user',
              'fullName': 'Abhimanyu Venkataraman Subramaniam',
              'email': 'a.very.long.customer.address@example-domain.com',
              'phone': '+91 00000 00000',
              'dob': '1990-09-30T00:00:00.000Z',
            }),
          ),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    // Was "RIGHT OVERFLOWED BY 16 PIXELS".
    expect(tester.takeException(), isNull);
  });

  testWidgets('Support Hub fits a 320dp phone', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'http://localhost'),
          ),
        ],
        child: const MaterialApp(home: SupportScreen()),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('WhatsApp Support'), findsOneWidget);
    expect(find.text('Schedule Visit'), findsOneWidget);
  });

  test('every bottom-bar glyph has a screen-reader name', () {
    expect(m4NavLabelFor(LucideIcons.home), 'Home');
    expect(m4NavLabelFor(LucideIcons.compass), 'Properties');
    expect(m4NavLabelFor(LucideIcons.info), 'Who we are');
    expect(m4NavLabelFor(LucideIcons.messageSquare), 'Support');
    expect(m4NavLabelFor(LucideIcons.user), 'Profile');
    expect(m4NavLabelFor(LucideIcons.barChart3), 'Tracker');
    expect(m4NavLabelFor(LucideIcons.briefcase), 'Careers');
    expect(m4NavLabelFor(LucideIcons.headphones), 'Contact us');
    expect(m4NavLabelFor(LucideIcons.star), isNull);
  });

  testWidgets('the bottom bar reads out tab names', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: M4BottomNav(
            icons: const [
              LucideIcons.home,
              LucideIcons.compass,
              LucideIcons.user,
            ],
            currentIndex: 0,
            onTap: (_) {},
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Home'), findsOneWidget);
    expect(find.bySemanticsLabel('Properties'), findsOneWidget);
    expect(find.bySemanticsLabel('Profile'), findsOneWidget);
    handle.dispose();
  });
}

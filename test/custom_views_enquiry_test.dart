import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/custom_views/guest_custom_views_screen.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_enquiry.dart';
import 'package:m4_mobile/presentation/widgets/custom_views_showcase.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Backend, 24 Dec 2026: the guest Custom Views screen gets the website's
/// page button (customization_cta_text). The link "/custom-views" opens the
/// enquiry form (name, phone required, email optional) sent to POST
/// /api/leads with interest "Custom Views" and source "App - Custom Views";
/// any other link opens. The button stays when customization_is_visible is
/// false.
class _FakeApi extends ApiClient {
  _FakeApi({this.config = const {}}) : super(baseUrl: 'http://localhost');

  final Map<String, dynamic> config;
  final List<Map<String, dynamic>> leads = [];
  Object? leadReply = const {'status': true, 'data': {}};
  Object? leadError;

  Response _ok(Object? data) => Response(
    requestOptions: RequestOptions(path: '/'),
    statusCode: 200,
    data: {'status': true, 'data': data},
  );

  @override
  Future<Response> getPublicConfig() async => _ok({
    'customization_hero_title': 'Exquisite selection only for discerning few',
    'customization_description': 'Experience the pinnacle of luxury.',
    'customization_cta_text': 'Start Customising',
    'customization_cta_link': '/custom-views',
    ...config,
  });

  @override
  Future<Response> getContent(
    String type, {
    String role = 'guest',
    String? projectId,
  }) async => _ok(
    type == 'showcase'
        ? const [
            {'title': 'Living', 'thumbnail': '/uploads/media/living.jpg'},
          ]
        : const [],
  );

  @override
  Future<Response> submitLead(Map<String, dynamic> data) async {
    leads.add(data);
    if (leadError != null) throw leadError!;
    return Response(
      requestOptions: RequestOptions(path: '/api/leads'),
      statusCode: 200,
      data: leadReply,
    );
  }
}

class _FakeLauncher extends UrlLauncherPlatform {
  final launched = <(String, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add((url, options.mode));
    return true;
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeLauncher launcher;
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });
  setUp(() {
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
  });

  Future<void> settle(WidgetTester tester, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    _FakeApi api, {
    double width = 411,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: GuestCustomViewsScreen()),
      ),
    );
    await settle(tester);
  }

  final button = find.byType(CustomViewsCtaButton);

  Future<void> openForm(WidgetTester tester) async {
    await tester.tap(button);
    await settle(tester, 4);
    expect(find.text('ENQUIRE PERSONALISATION'), findsOneWidget);
  }

  Future<void> fill(
    WidgetTester tester, {
    String name = '',
    String phone = '',
    String email = '',
  }) async {
    final fields = find.descendant(
      of: find.byType(CustomViewsEnquiryDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), name);
    await tester.enterText(fields.at(1), phone);
    await tester.enterText(fields.at(2), email);
    await tester.pump();
  }

  Future<void> send(WidgetTester tester) async {
    await tester.ensureVisible(find.text('SEND REQUEST'));
    await tester.tap(find.text('SEND REQUEST'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('the link rule (website)', () {
    test('"/custom-views" or no link opens the form', () {
      for (final link in [
        '',
        '  ',
        '/custom-views',
        'custom-views',
        '/custom-views/',
        '/guest/custom-views',
        '/CP/Custom-Views',
        'investor/custom-views/',
      ]) {
        expect(ctaOpensEnquiry(link), isTrue, reason: link);
      }
      for (final link in [
        '/projects',
        '/custom-views/abc',
        '/my/custom-views',
        'https://mym4family.com/custom-views',
        'https://wa.me/919930850993',
      ]) {
        expect(ctaOpensEnquiry(link), isFalse, reason: link);
      }
    });

    test('where any other link goes', () {
      expect(
        ctaLinkUri('/projects')!.toString(),
        'https://mym4family.com/projects',
      );
      expect(
        ctaLinkUri('https://example.com/a?b=1')!.toString(),
        'https://example.com/a?b=1',
      );
      expect(
        ctaLinkUri('www.m4group.in')!.toString(),
        'https://www.m4group.in',
      );
      expect(ctaLinkUri('tel:+919930850993')!.scheme, 'tel');
      expect(ctaLinkUri(''), isNull);
    });
  });

  group('guest Custom Views button', () {
    testWidgets('admin text, under the text, 32 above the pictures', (
      tester,
    ) async {
      await pump(tester, _FakeApi());
      expect(button, findsOneWidget);
      expect(find.text('START CUSTOMISING'), findsOneWidget);
      final text = tester.getBottomLeft(
        find.text('Experience the pinnacle of luxury.'),
      );
      final b = tester.getRect(button);
      expect(b.top - text.dy, 32);
      expect(b.height, 48);
      expect(b.center.dx, closeTo(411 / 2, 0.5));
      final picture = tester.getTopLeft(find.byType(ShowcasePicture).first);
      expect(picture.dy - b.bottom, 32);
    });

    testWidgets('no button when the admin text is empty or missing', (
      tester,
    ) async {
      await pump(
        tester,
        _FakeApi(config: const {'customization_cta_text': ''}),
      );
      expect(button, findsNothing);
      final text = tester.getBottomLeft(
        find.text('Experience the pinnacle of luxury.'),
      );
      final picture = tester.getTopLeft(find.byType(ShowcasePicture).first);
      expect(picture.dy - text.dy, 32);
    });

    testWidgets('the button stays when the title and text are hidden', (
      tester,
    ) async {
      await pump(
        tester,
        _FakeApi(config: const {'customization_is_visible': false}),
      );
      expect(find.text('Experience the pinnacle of luxury.'), findsNothing);
      expect(
        find.text('EXQUISITE SELECTION ONLY FOR DISCERNING FEW'),
        findsNothing,
      );
      expect(button, findsOneWidget);
      final header = tester.getBottomLeft(find.byType(AppBar)).dy;
      final b = tester.getRect(button);
      expect(b.top - header, 40);
      expect(b.center.dx, closeTo(411 / 2, 0.5));
      final picture = tester.getTopLeft(find.byType(ShowcasePicture).first);
      expect(picture.dy - b.bottom, 32);
      await openForm(tester);
    });

    testWidgets('hidden text and no button: pictures 40 under the header', (
      tester,
    ) async {
      await pump(
        tester,
        _FakeApi(
          config: const {
            'customization_is_visible': false,
            'customization_cta_text': '',
          },
        ),
      );
      expect(button, findsNothing);
      final header = tester.getBottomLeft(find.byType(AppBar)).dy;
      final picture = tester.getTopLeft(find.byType(ShowcasePicture).first);
      expect(picture.dy - header, 40);
    });

    testWidgets('a long admin text stays on one line at 320 wide', (
      tester,
    ) async {
      await pump(
        tester,
        _FakeApi(
          config: const {
            'customization_cta_text':
                'Book your private personalisation consultation today',
          },
        ),
        width: 320,
      );
      expect(tester.takeException(), isNull);
      final b = tester.getRect(button);
      expect(b.left, greaterThanOrEqualTo(25));
      expect(b.right, lessThanOrEqualTo(320 - 25));
    });

    testWidgets('any other link opens instead of the form', (tester) async {
      await pump(
        tester,
        _FakeApi(
          config: const {'customization_cta_link': 'https://example.com/cv'},
        ),
      );
      await tester.tap(button);
      await settle(tester, 2);
      expect(find.text('ENQUIRE PERSONALISATION'), findsNothing);
      expect(launcher.launched.single.$1, 'https://example.com/cv');
      expect(
        launcher.launched.single.$2,
        PreferredLaunchMode.externalApplication,
      );
    });

    testWidgets('a website page link opens on the website', (tester) async {
      await pump(
        tester,
        _FakeApi(config: const {'customization_cta_link': '/projects'}),
      );
      await tester.tap(button);
      await settle(tester, 2);
      expect(find.text('ENQUIRE PERSONALISATION'), findsNothing);
      expect(launcher.launched.single.$1, 'https://mym4family.com/projects');
    });

    testWidgets('no link at all opens the form', (tester) async {
      await pump(
        tester,
        _FakeApi(config: const {'customization_cta_link': ''}),
      );
      await openForm(tester);
      expect(launcher.launched, isEmpty);
    });
  });

  group('the enquiry form', () {
    testWidgets('shows the website fields', (tester) async {
      await pump(tester, _FakeApi());
      await openForm(tester);
      for (final text in [
        'FULL NAME',
        'PHONE NUMBER',
        'EMAIL ADDRESS (OPTIONAL)',
        'Your Name',
        'Mobile Number',
        'Email Address',
        'SEND REQUEST',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    testWidgets('name and phone are required', (tester) async {
      final api = _FakeApi();
      await pump(tester, api);
      await openForm(tester);
      await send(tester);
      expect(
        find.text('Name and Phone are required for consultation.'),
        findsOneWidget,
      );
      await fill(tester, name: 'Asha Rao');
      await send(tester);
      expect(
        find.text('Name and Phone are required for consultation.'),
        findsWidgets,
      );
      expect(api.leads, isEmpty);
      expect(find.text('ENQUIRE PERSONALISATION'), findsOneWidget);
      await settle(tester);
    });

    testWidgets('a short phone or a bad email is refused', (tester) async {
      final api = _FakeApi();
      await pump(tester, api);
      await openForm(tester);
      await fill(tester, name: 'Asha Rao', phone: '98765');
      await send(tester);
      expect(
        find.text('Please enter a valid 10-digit phone number'),
        findsOneWidget,
      );
      await settle(tester);
      await fill(tester, name: 'Asha Rao', phone: '9876543210', email: 'asha@');
      await send(tester);
      expect(api.leads, isEmpty);
      expect(find.text('ENQUIRE PERSONALISATION'), findsOneWidget);
      await settle(tester);
    });

    testWidgets('sends the lead to /api/leads and closes', (tester) async {
      final api = _FakeApi();
      await pump(tester, api);
      await openForm(tester);
      await fill(tester, name: 'Asha Rao', phone: '9876543210');
      await send(tester);
      expect(api.leads, [
        {
          'name': 'Asha Rao',
          'phone': '9876543210',
          'email': '',
          'interest': 'Custom Views',
          'source': 'App - Custom Views',
          'message':
              'Requested an interior design consultation from the Custom '
              'Views page.',
        },
      ]);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Consultation request received! We will contact you soon.'),
        findsOneWidget,
      );
      await settle(tester);
      expect(find.text('ENQUIRE PERSONALISATION'), findsNothing);
    });

    testWidgets('an email, when given, is sent too', (tester) async {
      final api = _FakeApi();
      await pump(tester, api);
      await openForm(tester);
      await fill(
        tester,
        name: 'Asha Rao',
        phone: '9876543210',
        email: 'asha@example.com',
      );
      await send(tester);
      expect(api.leads.single['email'], 'asha@example.com');
      await settle(tester);
    });

    testWidgets('a refusal shows the server reason and keeps the form', (
      tester,
    ) async {
      final api = _FakeApi()
        ..leadReply = const {
          'status': false,
          'message': 'You have already sent this enquiry.',
        };
      await pump(tester, api);
      await openForm(tester);
      await fill(tester, name: 'Asha Rao', phone: '9876543210');
      await send(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('You have already sent this enquiry.'), findsOneWidget);
      expect(find.text('ENQUIRE PERSONALISATION'), findsOneWidget);
      expect(find.text('SEND REQUEST'), findsOneWidget);
    });

    testWidgets('a failed request shows the server message', (tester) async {
      final api = _FakeApi()
        ..leadError = DioException(
          requestOptions: RequestOptions(path: '/api/leads'),
          type: DioExceptionType.badResponse,
          response: Response(
            requestOptions: RequestOptions(path: '/api/leads'),
            statusCode: 400,
            data: const {'status': false, 'message': 'Invalid phone number'},
          ),
        );
      await pump(tester, api);
      await openForm(tester);
      await fill(tester, name: 'Asha Rao', phone: '9876543210');
      await send(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Invalid phone number'), findsOneWidget);
      expect(find.text('ENQUIRE PERSONALISATION'), findsOneWidget);
    });

    testWidgets('the close button shuts it without sending', (tester) async {
      final api = _FakeApi();
      await pump(tester, api);
      await openForm(tester);
      await tester.tap(find.byTooltip('Close'));
      await settle(tester, 3);
      expect(find.text('ENQUIRE PERSONALISATION'), findsNothing);
      expect(api.leads, isEmpty);
    });
  });
}

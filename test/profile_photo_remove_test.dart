import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_profile_settings_screen.dart';
import 'package:m4_mobile/presentation/screens/investor/investor_profile_details_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_screen.dart';
import 'package:m4_mobile/presentation/screens/profile/profile_settings_screen.dart';
import 'package:m4_mobile/presentation/widgets/profile_photo_actions.dart';

/// Every portal can now REMOVE its profile photo, not only change it
/// (customer Profile Settings, partner Settings, investor My Profile).
/// The camera button offers CHANGE PHOTO / REMOVE PHOTO when there is a
/// photo; REMOVE asks once more, then PATCH /api/auth/me {"avatarUrl": ""}
/// and a fresh GET /api/auth/me to confirm it is gone.
const _photo = '/uploads/media/med-avatar.jpg';

class _FakeApi extends ApiClient {
  _FakeApi({required this.role, this.avatar = _photo})
    : super(baseUrl: 'http://localhost');

  final String role;
  String avatar;
  final patches = <Map<String, dynamic>>[];
  int reads = 0;

  /// The server answers OK to an empty avatarUrl but keeps the photo.
  bool ignoresEmpty = false;

  /// The PATCH reply lists the account without its photo field.
  bool replyWithoutPhoto = false;

  /// GET /api/auth/me cannot reach the server.
  bool offline = false;

  /// Replaces PATCH /api/auth/me's answer altogether.
  Response Function(Map<String, dynamic> data)? reply;

  Map<String, dynamic> get user => {
    '_id': 'u1',
    'role': role,
    'firstName': 'Shiva',
    'lastName': 'Chaurasiya',
    'email': 'shiva@example.com',
    'phone': '9832456782',
    'avatarUrl': avatar,
  };

  @override
  Future<Response> getCurrentUser() async {
    reads++;
    if (offline) {
      throw DioException(
        requestOptions: RequestOptions(path: '/api/auth/me'),
        type: DioExceptionType.connectionError,
      );
    }
    return _answer(200, {'status': true, 'data': user});
  }

  @override
  Future<Response> updateMe(Map<String, dynamic> data) async {
    patches.add(data);
    if (reply != null) return reply!(data);
    if (data.containsKey('avatarUrl') && !ignoresEmpty) {
      avatar = data['avatarUrl'] as String;
    }
    final shown = Map<String, dynamic>.from(user);
    if (replyWithoutPhoto) shown.remove('avatarUrl');
    return _answer(200, {
      'status': true,
      'message': 'Profile updated',
      'data': shown,
    });
  }
}

class _SignedIn extends AuthNotifier {
  _SignedIn(_FakeApi api) : super(api) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: api.user,
      bootstrapped: true,
    );
  }
}

Response _answer(int code, Map<String, dynamic> body) => Response(
  requestOptions: RequestOptions(path: '/api/auth/me'),
  statusCode: code,
  data: body,
);

/// Test-only noise: fonts are not bundled here and pictures cannot load.
/// Everything else still fails the test.
bool _harnessNoise(FlutterErrorDetails d) {
  final text = '${d.exception}';
  return text.contains('google_fonts') ||
      text.contains('GoogleFonts') ||
      text.contains('allowRuntimeFetching') ||
      d.library == 'image resource service';
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final pickerCalls = <String>[];
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
    // The phone's gallery: closed without picking.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/image_picker'),
      (call) async {
        pickerCalls.add(call.method);
        return null;
      },
    );
  });

  group('the server call', () {
    Future<(ProviderContainer, _FakeApi, BuildContext)> start(
      WidgetTester t,
    ) async {
      final api = _FakeApi(role: 'customer');
      late BuildContext captured;
      final c = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => _SignedIn(api)),
        ],
      );
      addTearDown(c.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      return (c, api, captured);
    }

    String? sessionPhoto(ProviderContainer c) =>
        c.read(authProvider).user?['avatarUrl']?.toString();

    test('hasProfilePhoto: empty or blank is no photo', () {
      expect(hasProfilePhoto(null), isFalse);
      expect(hasProfilePhoto(''), isFalse);
      expect(hasProfilePhoto('   '), isFalse);
      expect(hasProfilePhoto(_photo), isTrue);
    });

    testWidgets('sends an empty avatarUrl, then re-reads the account', (
      t,
    ) async {
      final (c, api, context) = await start(t);
      expect(await removeProfilePhoto(context), isNull);
      expect(api.patches, [
        {'avatarUrl': ''},
      ]);
      expect(api.reads, 1);
      expect(hasProfilePhoto(sessionPhoto(c)), isFalse);
      // The rest of the account is untouched.
      expect(c.read(authProvider).user!['firstName'], 'Shiva');
    });

    testWidgets('the reply still has the photo: not removed', (t) async {
      final (c, api, context) = await start(t);
      api.ignoresEmpty = true;
      expect(await removeProfilePhoto(context), kProfilePhotoRemoveFailed);
      expect(sessionPhoto(c), _photo);
    });

    testWidgets('the reply leaves the photo out: the fresh read decides', (
      t,
    ) async {
      final (c, api, context) = await start(t);
      api
        ..ignoresEmpty = true
        ..replyWithoutPhoto = true;
      expect(await removeProfilePhoto(context), kProfilePhotoRemoveFailed);
      expect(api.reads, 1);
      // Back on screen, as the server still has it.
      expect(sessionPhoto(c), _photo);
    });

    testWidgets('the reply leaves the photo out, the server cleared it', (
      t,
    ) async {
      final (c, api, context) = await start(t);
      api.replyWithoutPhoto = true;
      expect(await removeProfilePhoto(context), isNull);
      expect(hasProfilePhoto(sessionPhoto(c)), isFalse);
    });

    testWidgets('the older "avatar" name still set: not removed', (t) async {
      final (c, api, context) = await start(t);
      api.reply = (_) => _answer(200, {
        'status': true,
        'data': {...api.user, 'avatarUrl': '', 'avatar': _photo},
      });
      expect(await removeProfilePhoto(context), kProfilePhotoRemoveFailed);
      expect(sessionPhoto(c), _photo);
    });

    testWidgets('offline after the change: stays removed', (t) async {
      final (c, api, context) = await start(t);
      api.offline = true;
      expect(await removeProfilePhoto(context), isNull);
      expect(api.reads, 1);
      expect(hasProfilePhoto(sessionPhoto(c)), isFalse);
    });

    testWidgets('a refusal shows the server\'s own words', (t) async {
      final (c, api, context) = await start(t);
      api.reply = (_) =>
          _answer(200, {'status': false, 'message': 'Photo is required'});
      expect(await removeProfilePhoto(context), 'Photo is required');
      expect(api.reads, 0);
      expect(sessionPhoto(c), _photo);
    });

    testWidgets('a 400 error shows the server\'s own words', (t) async {
      final (c, api, context) = await start(t);
      api.reply = (_) => throw DioException(
        requestOptions: RequestOptions(path: '/api/auth/me'),
        type: DioExceptionType.badResponse,
        response: _answer(400, {
          'status': false,
          'message': 'avatarUrl must be a URL',
        }),
      );
      expect(await removeProfilePhoto(context), 'avatarUrl must be a URL');
      expect(sessionPhoto(c), _photo);
    });
  });

  // Each portal's page, and whether the camera needs the pencil (edit) first.
  final portals = <String, (String, Widget, bool)>{
    'customer Profile Settings': (
      'customer',
      const ProfileSettingsScreen(),
      false,
    ),
    'partner Settings': ('cp', const CpProfileSettingsScreen(), false),
    'investor My Profile': (
      'investor',
      const InvestorProfileDetailsScreen(),
      true,
    ),
  };

  Future<void> settle(WidgetTester t, [int frames = 4]) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  // The customer Profile tab treated any address as a photo, so an emptied
  // one drew a blank tile. The partner and investor tabs already did this.
  group('customer Profile tab', () {
    Future<void> show(WidgetTester t, String avatar) async {
      t.view.devicePixelRatio = 1.0;
      t.view.physicalSize = const Size(411, 1600);
      addTearDown(t.view.reset);
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        if (!_harnessNoise(details)) previous?.call(details);
      };
      addTearDown(() => FlutterError.onError = previous);
      final api = _FakeApi(role: 'user', avatar: avatar);
      final router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const ProfileScreen())],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            authProvider.overrideWith((ref) => _SignedIn(api)),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await settle(t, 8);
    }

    bool showsPhoto(WidgetTester t) =>
        t.widgetList<Container>(find.byType(Container)).any((c) {
          final d = c.decoration;
          return d is BoxDecoration &&
              d.image?.image is CachedNetworkImageProvider;
        });

    testWidgets('a removed photo (empty address) shows the person icon', (
      t,
    ) async {
      await show(t, '');
      expect(showsPhoto(t), isFalse);
      expect(find.byIcon(LucideIcons.user), findsWidgets);
    });

    testWidgets('a photo still shows', (t) async {
      await show(t, _photo);
      expect(showsPhoto(t), isTrue);
    });
  });

  for (final entry in portals.entries) {
    final (role, screen, needsEdit) = entry.value;

    Future<_FakeApi> open(WidgetTester t, {String avatar = _photo}) async {
      pickerCalls.clear();
      t.view.devicePixelRatio = 1.0;
      t.view.physicalSize = const Size(411, 1800);
      addTearDown(t.view.reset);
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        if (!_harnessNoise(details)) previous?.call(details);
      };
      addTearDown(() => FlutterError.onError = previous);
      final api = _FakeApi(role: role, avatar: avatar);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            authProvider.overrideWith((ref) => _SignedIn(api)),
          ],
          child: MaterialApp(home: screen),
        ),
      );
      await settle(t, 8);
      if (needsEdit) {
        await t.tap(find.byIcon(LucideIcons.edit2));
        await settle(t);
      }
      return api;
    }

    Future<void> tapCamera(WidgetTester t) async {
      final camera = find.byIcon(LucideIcons.camera);
      await t.ensureVisible(camera);
      await t.tap(camera);
      await settle(t);
    }

    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );

    Future<void> chooseRemove(WidgetTester t, String button) async {
      await t.tap(find.text('Remove photo'));
      await settle(t);
      expect(find.text('Remove profile photo?'), findsOneWidget);
      await t.tap(inDialog(button));
      await settle(t);
    }

    // Lets the toast and its timer finish before the page goes.
    Future<void> finish(WidgetTester t) => settle(t, 40);

    Finder photo() => find.byType(CachedNetworkImage);

    group(entry.key, () {
      testWidgets('with a photo: CHANGE PHOTO or REMOVE PHOTO', (t) async {
        await open(t);
        expect(photo(), findsOneWidget);
        await tapCamera(t);
        expect(find.text('PROFILE PHOTO'), findsOneWidget);
        expect(find.text('Change photo'), findsOneWidget);
        expect(find.text('Remove photo'), findsOneWidget);
        // CHANGE PHOTO opens the gallery, as the button did before.
        await t.tap(find.text('Change photo'));
        await settle(t);
        expect(find.text('PROFILE PHOTO'), findsNothing);
        expect(pickerCalls, ['pickImage']);
        await finish(t);
      });

      testWidgets('REMOVE PHOTO, confirmed: removed on the server and here', (
        t,
      ) async {
        final api = await open(t);
        await tapCamera(t);
        await chooseRemove(t, 'Remove');
        expect(api.patches, [
          {'avatarUrl': ''},
        ]);
        expect(find.text(kProfilePhotoRemoved), findsOneWidget);
        expect(photo(), findsNothing);
        await finish(t);
        // With no photo the camera button goes straight to the gallery.
        await tapCamera(t);
        expect(find.text('Remove photo'), findsNothing);
        expect(pickerCalls, ['pickImage']);
        await finish(t);
      });

      testWidgets('Cancel keeps the photo and sends nothing', (t) async {
        final api = await open(t);
        await tapCamera(t);
        await chooseRemove(t, 'Cancel');
        expect(find.text('Remove profile photo?'), findsNothing);
        expect(api.patches, isEmpty);
        expect(photo(), findsOneWidget);
        await finish(t);
      });

      testWidgets('refused by the server: the photo stays, the reason shows', (
        t,
      ) async {
        final api = await open(t);
        api.reply = (_) =>
            _answer(200, {'status': false, 'message': 'Photo is required'});
        await tapCamera(t);
        await chooseRemove(t, 'Remove');
        expect(find.text('Photo is required'), findsOneWidget);
        expect(find.text(kProfilePhotoRemoved), findsNothing);
        expect(photo(), findsOneWidget);
        await finish(t);
      });

      testWidgets('no photo: the camera opens the gallery, no panel', (
        t,
      ) async {
        await open(t, avatar: '');
        expect(photo(), findsNothing);
        await tapCamera(t);
        expect(find.text('PROFILE PHOTO'), findsNothing);
        expect(pickerCalls, ['pickImage']);
        await finish(t);
      });
    });
  }
}

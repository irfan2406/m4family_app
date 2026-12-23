// Every toast in the app is on screen for 1.5 s and then goes away by itself.
//
// Before, the time differed per toast (Flutter's 4 s default, 3 s, 6 s, 30 s)
// and a toast with a button ("Saved · OPEN") never went away: Flutter keeps a
// SnackBar with an action on screen until it is tapped. Now the app's root
// messenger (M4ScaffoldMessenger, main.dart) gives every SnackBar the same
// time, and the overlay toasts (showTopToast, the property booking form) fade
// out at 1.5 s.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:m4_mobile/core/utils/app_toast.dart';
import 'package:m4_mobile/core/utils/toast_timing.dart';
import 'package:m4_mobile/presentation/widgets/shell_back.dart';
import 'package:m4_mobile/presentation/widgets/top_toast.dart';

/// A page whose button runs [onTap] with the page's context.
Widget _page(void Function(BuildContext context) onTap) => MaterialApp(
  builder: (context, child) => M4ScaffoldMessenger(child: child!),
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => onTap(context),
          child: const Text('SHOW'),
        ),
      ),
    ),
  ),
);

/// Pumps [time] in 16 ms frames, as a 60 Hz phone draws them, so animations
/// and timers run as on a phone.
Future<void> _wait(WidgetTester tester, Duration time) async {
  const frame = Duration(milliseconds: 16);
  for (var t = Duration.zero; t < time; t += frame) {
    await tester.pump(frame);
  }
}

void main() {
  test('one time for every toast: 1.5 s, 3 s with a button', () {
    expect(kToastDuration, const Duration(milliseconds: 1500));
    expect(kToastWithButtonDuration, const Duration(seconds: 3));
    expect(ShellBackScope.exitWindow, kToastDuration);
  });

  test('timedSnackBar keeps every setting except the time', () {
    final original = SnackBar(
      key: const ValueKey('k'),
      content: const Text('hi'),
      backgroundColor: const Color(0xFF163A2C),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      duration: const Duration(seconds: 30),
      showCloseIcon: true,
    );
    final timed = timedSnackBar(original);
    expect(timed.key, original.key);
    expect(timed.content, original.content);
    expect(timed.backgroundColor, original.backgroundColor);
    expect(timed.behavior, original.behavior);
    expect(timed.shape, original.shape);
    expect(timed.showCloseIcon, isTrue);
    // 250 ms slide in + 1 s + 250 ms slide out = 1.5 s on screen.
    expect(timed.duration, const Duration(milliseconds: 1000));
    expect(timed.persist, isFalse);

    final withButton = timedSnackBar(
      SnackBar(
        content: const Text('Saved'),
        action: SnackBarAction(label: 'OPEN', onPressed: () {}),
      ),
    );
    expect(withButton.duration, const Duration(milliseconds: 2500));
    expect(withButton.persist, isFalse);
  });

  testWidgets('a SnackBar (Flutter default 4 s) is gone after 1.5 s', (
    tester,
  ) async {
    await tester.pumpWidget(
      _page(
        (c) => ScaffoldMessenger.of(
          c,
        ).showSnackBar(const SnackBar(content: Text('Visit scheduled'))),
      ),
    );
    await tester.tap(find.text('SHOW'));
    await _wait(tester, const Duration(milliseconds: 1200));
    expect(find.text('Visit scheduled'), findsOneWidget);
    // Gone a frame or two after 1.5 s.
    await _wait(tester, const Duration(milliseconds: 450));
    expect(find.text('Visit scheduled'), findsNothing);
  });

  testWidgets('a SnackBar asking for 30 s is gone after 1.5 s too', (
    tester,
  ) async {
    await tester.pumpWidget(
      _page(
        (c) => ScaffoldMessenger.of(c).showSnackBar(
          const SnackBar(
            content: Text('Downloading…'),
            duration: Duration(seconds: 30),
          ),
        ),
      ),
    );
    await tester.tap(find.text('SHOW'));
    await _wait(tester, const Duration(milliseconds: 1650));
    expect(find.text('Downloading…'), findsNothing);
  });

  testWidgets('a SnackBar with a button goes away by itself after 3 s', (
    tester,
  ) async {
    await tester.pumpWidget(
      _page(
        (c) => ScaffoldMessenger.of(c).showSnackBar(
          SnackBar(
            content: const Text('Saved brochure.pdf'),
            duration: const Duration(seconds: 6),
            action: SnackBarAction(label: 'OPEN', onPressed: () {}),
          ),
        ),
      ),
    );
    await tester.tap(find.text('SHOW'));
    await _wait(tester, const Duration(milliseconds: 2500));
    expect(find.text('OPEN'), findsOneWidget);
    await _wait(tester, const Duration(milliseconds: 650));
    expect(find.text('Saved brochure.pdf'), findsNothing);
  });

  testWidgets('a new toast replaces the old one and gets its own 1.5 s', (
    tester,
  ) async {
    var n = 0;
    await tester.pumpWidget(
      _page((c) {
        n++;
        ScaffoldMessenger.of(c)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Toast $n')));
      }),
    );
    await tester.tap(find.text('SHOW'));
    await _wait(tester, const Duration(milliseconds: 1000));
    await tester.tap(find.text('SHOW'));
    await _wait(tester, const Duration(milliseconds: 600));
    expect(find.text('Toast 1'), findsNothing);
    expect(find.text('Toast 2'), findsOneWidget);
    // Toast 2 waits 250 ms for Toast 1 to slide away, then has its own
    // 1.5 s.
    await _wait(tester, const Duration(milliseconds: 1300));
    expect(find.text('Toast 2'), findsNothing);
  });

  testWidgets('showTopToast fades out and is gone after 1.5 s', (tester) async {
    await tester.pumpWidget(
      _page((c) => showTopToast(c, 'Enquiry sent', success: true)),
    );
    await tester.tap(find.text('SHOW'));
    await _wait(tester, const Duration(milliseconds: 300));
    expect(find.text('Enquiry sent'), findsOneWidget);
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.text('Enquiry sent'),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, 1);
    // Fading out in the last 200 ms.
    await _wait(tester, const Duration(milliseconds: 1100));
    expect(find.text('Enquiry sent'), findsOneWidget);
    expect(fade.opacity.value, lessThan(1));
    await _wait(tester, const Duration(milliseconds: 200));
    expect(find.text('Enquiry sent'), findsNothing);
  });

  testWidgets('a toast closed with its page leaves nothing behind', (
    tester,
  ) async {
    await tester.pumpWidget(_page((c) => showTopToast(c, 'Saved')));
    await tester.tap(find.text('SHOW'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('the red error toast (AppToast) goes after 1.5 s too', (
    tester,
  ) async {
    // AppToast shows through rootScaffoldMessengerKey, which main.dart gives
    // to M4ScaffoldMessenger.
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            M4ScaffoldMessenger(key: rootScaffoldMessengerKey, child: child!),
        home: const Scaffold(body: SizedBox()),
      ),
    );
    AppToast.error('Could not load');
    await tester.pump();
    await _wait(tester, const Duration(milliseconds: 300));
    expect(find.text('Could not load'), findsOneWidget);
    await _wait(tester, const Duration(milliseconds: 1350));
    expect(find.text('Could not load'), findsNothing);
  });

  group('the app is wired for it', () {
    final main = File('lib/main.dart').readAsStringSync();

    test(
      'main.dart: the root messenger is the timed one, around everything',
      () {
        expect(main, isNot(contains('scaffoldMessengerKey:')));
        final builder = main.indexOf('builder: (context, child) {');
        expect(builder, greaterThan(0));
        final messenger = main.indexOf('return M4ScaffoldMessenger(', builder);
        expect(messenger, greaterThan(builder));
        expect(
          main.indexOf('key: rootScaffoldMessengerKey,', messenger),
          greaterThan(messenger),
        );
        // Above every scope of the builder (SessionExpiredScope shows a
        // SnackBar from its own context).
        for (final scope in [
          'MediaQuery(',
          'LiveSyncScope(',
          'PushNotificationsScope(',
          'SessionExpiredScope(',
          'TabletFrame(',
        ]) {
          expect(
            main.indexOf(scope, builder),
            greaterThan(messenger),
            reason: scope,
          );
        }
      },
    );

    final screens = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    test(
      'no screen makes its own ScaffoldMessenger (all toasts are timed)',
      () {
        final own = [
          for (final f in screens)
            if (!f.path
                    .replaceAll(r'\', '/')
                    .endsWith('core/utils/toast_timing.dart') &&
                RegExp(r'\bScaffoldMessenger\(').hasMatch(f.readAsStringSync()))
              f.path,
        ];
        expect(own, isEmpty);
      },
    );

    test('no overlay toast removes itself on its own timer', () {
      final timed = [
        for (final f in screens)
          if (RegExp(
            r'Future\.delayed\([^;]*\)\s*,\s*\(\)\s*\{\s*if \(entry\.mounted\)',
          ).hasMatch(f.readAsStringSync()))
            f.path,
      ];
      expect(timed, isEmpty);
    });
  });
}

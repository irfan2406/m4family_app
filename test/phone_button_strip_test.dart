import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/youtube_embed.dart';

import 'support/fake_webview_platform.dart';

/// The phone's three buttons (‹ ○ |||) get Android's see-through strip, so
/// the page no longer runs straight under them; and no page paints that
/// bottom bar a solid colour that would hide the strip.
void main() {
  test('the app asks Android for the strip behind the three buttons', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('systemNavigationBarContrastEnforced: true'));
    expect(main, isNot(contains('systemNavigationBarContrastEnforced: false')));
    expect(main, contains('systemNavigationBarColor: Colors.transparent'));
  });

  testWidgets(
    'the video page keeps white status icons, leaves the bottom bar',
    (tester) async {
      installFakeWebViewPlatform();
      await tester.pumpWidget(
        const MaterialApp(home: YouTubePlayerPage(videoId: 'abc123def45')),
      );
      await tester.pump();
      // The test web view cannot run the player itself; only the page's
      // bar settings, above the player, matter here.
      tester.takeException();
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find
            .descendant(
              of: find.byType(YouTubePlayerPage),
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .first,
      );
      expect(region.value.statusBarIconBrightness, Brightness.light);
      // SystemUiOverlayStyle.light painted it black, and it stayed black.
      expect(region.value.systemNavigationBarColor, isNull);
      expect(region.value.systemNavigationBarIconBrightness, isNull);
      expect(region.value.systemNavigationBarContrastEnforced, isNull);
    },
  );

  test('no page paints the phone bottom bar', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.replaceAll(r'\', '/').endsWith('lib/main.dart')) continue;
      final text = f.readAsStringSync();
      if (RegExp(
        r'SystemUiOverlayStyle\.(light|dark)\b|systemNavigationBarColor\s*:',
      ).hasMatch(text.replaceAll(RegExp(r'//.*'), ''))) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
  });
}

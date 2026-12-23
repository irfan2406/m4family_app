import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/widgets/tablet_frame.dart';

/// Pumps [TabletFrame] on a screen of [size] dp and returns the MediaQuery
/// the page inside it sees.
Future<MediaQueryData> _pageMedia(
  WidgetTester tester,
  Size size, {
  FakeViewPadding padding = FakeViewPadding.zero,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  late MediaQueryData seen;
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => TabletFrame(child: child!),
      home: Builder(
        builder: (context) {
          seen = MediaQuery.of(context);
          return const Scaffold(body: Text('page'));
        },
      ),
    ),
  );
  return seen;
}

void main() {
  test('phones upright and sideways keep the full screen', () {
    for (final s in const [
      Size(320, 640),
      Size(430, 932),
      Size(932, 430),
      Size(800, 360),
    ]) {
      expect(TabletFrame.appliesTo(s), isFalse, reason: '$s');
    }
  });

  test('tablets and iPads, both ways, get the column', () {
    for (final s in const [
      Size(600, 960),
      Size(1280, 800),
      Size(744, 1133),
      Size(1366, 1024),
      Size(673, 841),
    ]) {
      expect(TabletFrame.appliesTo(s), isTrue, reason: '$s');
    }
  });

  testWidgets('a phone page sees the whole screen', (tester) async {
    final media = await _pageMedia(tester, const Size(393, 852));
    expect(media.size, const Size(393, 852));
    expect(
      find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == TabletFrame.marginColor,
      ),
      findsNothing,
    );
  });

  testWidgets('an iPad page sees a phone-width column, centred', (
    tester,
  ) async {
    final media = await _pageMedia(
      tester,
      const Size(1180, 820),
      padding: const FakeViewPadding(top: 24, bottom: 20, left: 40, right: 40),
    );
    expect(media.size, const Size(TabletFrame.columnWidth, 820));
    // Top and bottom bars still apply; side insets lie in the margins.
    expect(media.padding, const EdgeInsets.only(top: 24, bottom: 20));
    final page = tester.getRect(find.byType(Scaffold));
    expect(page.width, TabletFrame.columnWidth);
    expect(page.center.dx, 1180 / 2);
  });

  testWidgets('tablet status bar icons stay white over the green margins', (
    tester,
  ) async {
    await _pageMedia(
      tester,
      const Size(820, 1180),
      padding: const FakeViewPadding(top: 24),
    );
    final layer = tester.binding.renderViews.first.debugLayer!;
    // Where the system reads the status bar style: its middle.
    final style = layer.find<SystemUiOverlayStyle>(const Offset(410, 12));
    expect(style?.statusBarIconBrightness, Brightness.light);
    expect(style?.statusBarBrightness, Brightness.dark);
  });
}

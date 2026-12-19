import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/main.dart';

/// The screen shown after the opening animation while the saved sign-in is
/// checked must look exactly like the opening screen: the same green (it was
/// black), the logo centred at the same size, no spinner.
void main() {
  testWidgets('waiting screen is the opening green, never black', (t) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: SplashScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(t.takeException(), isNull);

    final scaffold = t.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, const Color(0xFF0C312B));
    expect(scaffold.backgroundColor, isNot(Colors.black));

    // Logo: 220 wide, in the middle of the screen, fully visible at once.
    final logo = find.byType(Image);
    expect(t.getSize(logo).width, 220);
    expect(t.getCenter(logo), const Offset(180, 400));
    expect(find.byType(Opacity), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // The moving line keeps running while it waits.
    await t.pump(const Duration(seconds: 4));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}

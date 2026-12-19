import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/screens/cp/cp_tracker_leads_screen.dart';

/// Lead Details: contact, property, visit, timeline and notes sit together in
/// ONE card with the lead's name and status (they used to be a separate card
/// each).
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> pump(
    WidgetTester t,
    Map<String, dynamic> lead,
    bool dark,
  ) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(360, 900);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: dark ? M4Theme.darkTheme : M4Theme.lightTheme,
        home: CpLeadDetailScreen(lead: lead, accent: const Color(0xFF3E7CB1)),
      ),
    );
    await t.pump();
  }

  /// The bordered cards holding [text].
  Set<Element> cardsOf(WidgetTester t, String text) => find
      .ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border != null,
        ),
      )
      .evaluate()
      .toSet();

  for (final dark in [false, true]) {
    testWidgets('every section is in one card (${dark ? 'dark' : 'light'})', (
      t,
    ) async {
      await pump(t, {
        'name': 'Taher Basta',
        'phone': '9000000001',
        'email': 'asha@example.com',
        'projectName': 'Ocean View',
        'configuration': '2 BHK',
        'visitType': 'Site Visit',
        'visitDate': '2026-12-18T10:00:00.000Z',
        'employeeName': 'Meera',
        'createdAt': '2026-12-17T10:00:00.000Z',
        'leadStatus': 'CLOSED',
        'closedAt': '2026-12-18T12:00:00.000Z',
        'notes': 'Wants a sea view.',
      }, dark);
      expect(t.takeException(), isNull);

      final card = cardsOf(t, 'CONTACT');
      expect(card, hasLength(1));
      for (final s in ['PROPERTY', 'VISIT', 'TIMELINE', 'NOTES']) {
        expect(cardsOf(t, s), card, reason: s);
      }
      // The name and status are in the same card, at its top.
      expect(cardsOf(t, 'TAHER BASTA'), card);
      // The badge has a border of its own: the card is the one around it.
      expect(cardsOf(t, 'CLOSED').containsAll(card), isTrue);
      expect(find.byType(Card), findsNothing);
      expect(
        t.getRect(find.text('TAHER BASTA')).top,
        lessThan(t.getRect(find.text('CONTACT')).top),
      );
      // A line between each pair of parts: name + 5 sections, 5 lines.
      expect(find.byType(Divider), findsNWidgets(5));
    });
  }

  testWidgets('empty sections leave no title and no extra line', (t) async {
    await pump(t, {
      'name': 'Taher Basta',
      'phone': '9000000001',
      'projectName': 'General',
    }, false);
    expect(find.text('CONTACT'), findsOneWidget);
    expect(find.text('PROPERTY'), findsNWidgets(2)); // title + row label
    expect(find.text('VISIT'), findsNothing);
    expect(find.text('NOTES'), findsNothing);
    // Name, contact, property: 2 lines.
    expect(find.byType(Divider), findsNWidgets(2));
    expect(cardsOf(t, 'CONTACT'), cardsOf(t, 'General'));
    expect(cardsOf(t, 'TAHER BASTA'), cardsOf(t, 'General'));
  });
}

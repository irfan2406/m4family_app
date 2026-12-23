import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/data/models/project_filters.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/projects/project_list_screen.dart';

/// CP portal > Properties.
///
/// The CP shell mounts the same ProjectListScreen the guest shell does, only
/// with cpCatalogMode: true — that flag changes the drawer, the header and the
/// detail route, never the data or the status filter. The catalog holds one
/// project, Clédor, with status "Ongoing" (capitalised), and the ONGOING tab
/// reported no matches, so this pins the two things that could cause that:
/// the capitalisation, and CP mode itself.
class _FakeApiClient extends ApiClient {
  _FakeApiClient() : super(baseUrl: 'http://localhost');
}

/// Exactly the row GET /api/catalog/projects returns today.
const _cledor = {
  '_id': '68b1a0f1c2d3e4f5a6b7c8d9',
  'title': 'Clédor',
  'status': 'Ongoing',
  'location': {'name': 'Mazgaon'},
  'createdAt': '2025-08-29T10:00:00.000Z',
};

/// GET /api/catalog/project-filters, shaped like the live answer, with an
/// extra location and type so a filter can hide Clédor.
final _filters = ProjectFilters.fromJson({
  'status': true,
  'data': {
    'groups': [
      {
        'key': 'location',
        'label': 'Location',
        'options': [
          {'id': 'mazgaon', 'name': 'Mazgaon'},
          {'id': 'worli', 'name': 'Worli'},
        ],
      },
      {
        'key': 'configuration',
        'label': 'Configuration',
        'options': [
          {'id': '1 bhk', 'name': '1 BHK'},
          {'id': '2 bhk', 'name': '2 BHK'},
        ],
      },
      {
        'key': 'area',
        'label': 'Area (Sq Ft)',
        'options': [
          {'id': '0-1000', 'name': '< 1000'},
          {'id': '1000-2000', 'name': '1000 - 2000'},
        ],
      },
      {
        'key': 'type',
        'label': 'Property Type',
        'options': [
          {'id': 'residential', 'name': 'Residential'},
          {'id': 'commercial', 'name': 'Commercial'},
        ],
      },
    ],
    'projects': {
      '68b1a0f1c2d3e4f5a6b7c8d9': {
        'location': 'mazgaon',
        'type': 'residential',
        'flats': [
          {'configuration': '1 bhk', 'area': '0-1000'},
        ],
      },
    },
  },
});

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> pump(
    WidgetTester tester, {
    required bool cpMode,
    List<dynamic> catalog = const [_cledor],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 1400);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_FakeApiClient()),
          projectsProvider.overrideWith((ref) async => catalog),
          projectFiltersProvider.overrideWith((ref) async => _filters),
        ],
        child: MaterialApp(home: ProjectListScreen(cpCatalogMode: cpMode)),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('CP mode lists the Ongoing project rather than "no matches"', (
    tester,
  ) async {
    await pump(tester, cpMode: true);
    expect(tester.takeException(), isNull);

    // The CP header is the one from the screenshot.
    expect(find.text('M4 PROPERTIES'), findsOneWidget);
    // "Ongoing" from the API vs the ONGOING tab: the compare is lowercased on
    // both sides, so the capitalisation must not matter.
    expect(find.text('NO ARCHITECTURAL MATCHES'), findsNothing);
    expect(find.textContaining('Clédor', findRichText: true), findsWidgets);
  });

  testWidgets('guest mode lists it too — the flag changes no data', (
    tester,
  ) async {
    await pump(tester, cpMode: false);
    expect(tester.takeException(), isNull);
    expect(find.text('NO ARCHITECTURAL MATCHES'), findsNothing);
  });

  testWidgets('a genuinely empty catalog still shows the empty state', (
    tester,
  ) async {
    await pump(tester, cpMode: true, catalog: const []);
    expect(tester.takeException(), isNull);
    expect(find.text('NO ARCHITECTURAL MATCHES'), findsOneWidget);
  });

  testWidgets('a filter hiding everything says so, and clears', (tester) async {
    // The REFINE SEARCH filters are global StateProviders that outlive the
    // sheet and the tab, so one left on empties every status with no sign of
    // why. This is the case that looked like "properties are not loading".
    late WidgetRef captured;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 1400);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_FakeApiClient()),
          projectsProvider.overrideWith((ref) async => const [_cledor]),
          projectFiltersProvider.overrideWith((ref) async => _filters),
          // Clédor is in Mazgaon, so this hides it.
          selectedProjectFiltersProvider.overrideWith(
            (ref) => const {
              'location': ['worli'],
            },
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            captured = ref;
            return const MaterialApp(
              home: ProjectListScreen(cpCatalogMode: true),
            );
          },
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text('NO ARCHITECTURAL MATCHES'), findsOneWidget);
    expect(
      find.text('Your refine-search filters are hiding every property here.'),
      findsOneWidget,
    );
    expect(find.text('CLEAR FILTERS'), findsOneWidget);

    await tester.tap(find.text('CLEAR FILTERS'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    // The property comes back, and the filter state really was reset.
    expect(find.text('NO ARCHITECTURAL MATCHES'), findsNothing);
    expect(captured.read(selectedProjectFiltersProvider), isEmpty);
  });

  testWidgets('an empty catalog keeps the original wording, no clear button', (
    tester,
  ) async {
    await pump(tester, cpMode: true, catalog: const []);
    expect(find.text('Try expanding your search criteria.'), findsOneWidget);
    expect(find.text('CLEAR FILTERS'), findsNothing);
  });

  testWidgets('a lowercase status from the backend also matches', (
    tester,
  ) async {
    await pump(
      tester,
      cpMode: true,
      catalog: const [
        {
          '_id': '68b1a0f1c2d3e4f5a6b7c8d9',
          'title': 'Clédor',
          'status': 'ongoing',
          'location': {'name': 'Mazgaon'},
        },
      ],
    );
    expect(find.text('NO ARCHITECTURAL MATCHES'), findsNothing);
  });

  testWidgets('REFINE SEARCH has no pricing: the budget filter is gone and the '
      'other four still work', (tester) async {
    await pump(tester, cpMode: true);
    await tester.tap(find.byIcon(LucideIcons.slidersHorizontal));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('REFINE SEARCH'), findsOneWidget);

    // Walk the whole list: it scrolls inside the half-height sheet, so read
    // it section by section.
    final seen = <String>{};
    for (var i = 0; i < 12; i++) {
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        if (t.data != null) seen.add(t.data!);
      }
      await tester.drag(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(ListView),
        ),
        const Offset(0, -120),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(
      seen,
      containsAll([
        'LOCATION',
        'CONFIGURATION',
        'AREA (SQ FT)',
        'PROPERTY TYPE',
        'APPLY SEARCH MATRIX',
      ]),
    );
    expect(
      seen.where(
        (t) =>
            RegExp(r'budget|price|\bcr\b|₹', caseSensitive: false).hasMatch(t),
      ),
      isEmpty,
    );

    // A remaining filter still toggles and still filters the list behind it:
    // Clédor is not a commercial property, so it is hidden.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectListScreen)),
    );
    expect(container.read(filteredProjectsProvider), hasLength(1));
    await tester.tap(find.text('COMMERCIAL'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(selectedProjectFiltersProvider), {
      'type': ['commercial'],
    });
    expect(container.read(filteredProjectsProvider), isEmpty);

    await tester.tap(find.text('APPLY SEARCH MATRIX'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('REFINE SEARCH'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('REFINE SEARCH > CLEAR FILTERS resets all four and stays open', (
    tester,
  ) async {
    await pump(tester, cpMode: true);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectListScreen)),
    );
    final status = container.read(projectFilterProvider);
    await tester.tap(find.byIcon(LucideIcons.slidersHorizontal));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    final clear = find.widgetWithText(OutlinedButton, 'CLEAR FILTERS');
    bool enabled() => tester.widget<OutlinedButton>(clear).onPressed != null;
    expect(clear, findsOneWidget);
    expect(enabled(), isFalse, reason: 'nothing selected yet');

    await tester.tap(find.text('1 BHK'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(selectedProjectFiltersProvider), {
      'configuration': ['1 bhk'],
    });
    container.read(selectedProjectFiltersProvider.notifier).state = {
      ...container.read(selectedProjectFiltersProvider),
      'location': ['mazgaon'],
      'area': ['0-1000'],
      'type': ['commercial'],
    };
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(filteredProjectsProvider), isEmpty);
    expect(enabled(), isTrue);

    await tester.tap(clear);
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(selectedProjectFiltersProvider), isEmpty);
    // The property is back, the status tab is untouched, the sheet is open.
    expect(container.read(filteredProjectsProvider), hasLength(1));
    expect(container.read(projectFilterProvider), status);
    expect(find.text('REFINE SEARCH'), findsOneWidget);
    expect(enabled(), isFalse);

    // A filter can be picked again straight away.
    await tester.tap(find.text('1 BHK'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(selectedProjectFiltersProvider), {
      'configuration': ['1 bhk'],
    });
    expect(tester.takeException(), isNull);
  });
}

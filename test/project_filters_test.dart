import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/data/models/project_filters.dart';

/// REFINE SEARCH matching (backend audit point 3), the website's rule.
///
/// The app used to look for "2 BHK" or "< 1000" in the title and description,
/// so BHK and area found nothing. Now it uses GET /api/catalog/project-filters.
void main() {
  // The live answer on 2026-12-23 (ids shortened), plus one admin group.
  final filters = ProjectFilters.fromJson({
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
            {'id': '3 bhk', 'name': '3 BHK'},
            {
              'id': 'penthouse',
              'name': 'Penthouse',
              'projects': ['ocean'],
            },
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
            {'id': 'mixed use', 'name': 'Mixed Use'},
            {'id': 'residential', 'name': 'Residential'},
          ],
        },
        {
          'key': 'own:sea',
          'label': 'Sea View',
          'options': [
            {
              'id': 'yes',
              'name': 'Sea facing',
              'projects': ['skai'],
            },
          ],
        },
      ],
      'projects': {
        'skai': {
          'location': 'mazgaon',
          'type': 'residential',
          'flats': [
            {'configuration': '1 bhk', 'area': '0-1000'},
            {'configuration': '2 bhk', 'area': '0-1000'},
            {'configuration': null, 'area': '0-1000'},
            {'configuration': '3 bhk', 'area': '1000-2000'},
          ],
        },
        'ocean': {
          'location': 'mazgaon',
          'type': 'residential',
          'flats': [
            {'configuration': null, 'area': '0-1000'},
            {'configuration': null, 'area': '1000-2000'},
          ],
        },
        'cledor': {'location': 'mazgaon', 'type': 'mixed use', 'flats': []},
      },
    },
  });

  List<String> matching(Map<String, List<String>> chosen) => [
    for (final id in ['skai', 'ocean', 'cledor', 'unknown'])
      if (filters.matches(id, chosen)) id,
  ];

  test('reads the groups and facts', () {
    expect(filters.groups.map((g) => g.key), [
      'location',
      'configuration',
      'area',
      'type',
      'own:sea',
    ]);
    expect(filters.groups[2].label, 'Area (Sq Ft)');
    expect(filters.groups[2].options.map((o) => o.name), [
      '< 1000',
      '1000 - 2000',
    ]);
    expect(filters.projects['skai']!.flats, hasLength(4));
    expect(filters.projects['skai']!.flats[2].configuration, isNull);
  });

  test('nothing ticked: everything shows, even unknown properties', () {
    expect(matching(const {}), ['skai', 'ocean', 'cledor', 'unknown']);
    expect(matching(const {'location': []}), [
      'skai',
      'ocean',
      'cledor',
      'unknown',
    ]);
  });

  test('a property the server does not describe never passes a filter', () {
    expect(
      matching(const {
        'location': ['mazgaon'],
      }),
      isNot(contains('unknown')),
    );
  });

  test('BHK alone finds the properties with such a flat', () {
    expect(
      matching(const {
        'configuration': ['2 bhk'],
      }),
      ['skai'],
    );
    expect(
      matching(const {
        'configuration': ['1 bhk', '3 bhk'],
      }),
      ['skai'],
    );
  });

  test('area alone', () {
    expect(
      matching(const {
        'area': ['1000-2000'],
      }),
      ['skai', 'ocean'],
    );
  });

  test('BHK and area must match the SAME flat', () {
    // Skai has a 1 BHK and a 1000-2000 flat, but not a 1000-2000 1 BHK.
    expect(
      matching(const {
        'configuration': ['1 bhk'],
        'area': ['1000-2000'],
      }),
      isEmpty,
    );
    expect(
      matching(const {
        'configuration': ['3 bhk'],
        'area': ['1000-2000'],
      }),
      ['skai'],
    );
  });

  test('location and type', () {
    expect(
      matching(const {
        'type': ['mixed use'],
      }),
      ['cledor'],
    );
    expect(
      matching(const {
        'location': ['worli'],
      }),
      isEmpty,
    );
    expect(
      matching(const {
        'location': ['mazgaon'],
        'type': ['residential'],
      }),
      ['skai', 'ocean'],
    );
  });

  test('a choice with its own list always matches its properties', () {
    // Ocean has no penthouse flat in its facts, but the admin listed it.
    expect(
      matching(const {
        'configuration': ['penthouse'],
      }),
      ['ocean'],
    );
    // The list lifts the configuration condition; area still applies.
    expect(
      matching(const {
        'configuration': ['penthouse'],
        'area': ['1000-2000'],
      }),
      ['ocean'],
    );
    // Ticked with 1 BHK: either may match.
    expect(
      matching(const {
        'configuration': ['penthouse', '1 bhk'],
      }),
      ['skai', 'ocean'],
    );
  });

  test('an admin group matches only through its lists', () {
    expect(
      matching(const {
        'own:sea': ['yes'],
      }),
      ['skai'],
    );
    expect(
      matching(const {
        'own:sea': ['yes'],
        'type': ['mixed use'],
      }),
      isEmpty,
    );
  });

  test('a ticked id the admin has since removed places no condition', () {
    expect(
      matching(const {
        'configuration': ['5 bhk'],
      }),
      ['skai', 'ocean', 'cledor', 'unknown'],
    );
  });

  test('a broken answer gives no filters rather than a crash', () {
    final empty = ProjectFilters.fromJson({'status': true, 'data': null});
    expect(empty.groups, isEmpty);
    expect(
      empty.matches('skai', const {
        'location': ['mazgaon'],
      }),
      isTrue,
    );
    final odd = ProjectFilters.fromJson({
      'data': {
        'groups': [
          'x',
          {'key': ''},
          {
            'key': 'type',
            'options': [
              {'id': ''},
              {'id': 'residential'},
            ],
          },
        ],
        'projects': {'skai': 'x'},
      },
    });
    expect(odd.groups, hasLength(1));
    expect(odd.groups.single.options.single.name, 'residential');
    expect(
      odd.matches('skai', const {
        'type': ['residential'],
      }),
      isFalse,
    );
  });
}

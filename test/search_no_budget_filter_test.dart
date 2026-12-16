import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/presentation/providers/project_provider.dart';
import 'package:m4_mobile/presentation/screens/search/search_screen.dart';

/// Properties carry no pricing, so Search has no budget filter: an old link
/// that still names one must not hide any property. The others keep working.
void main() {
  Future<List<dynamic>> search(Map<String, dynamic> params) {
    final container = ProviderContainer(
      overrides: [
        projectsProvider.overrideWith(
          (ref) async => [
            {
              'title': 'Ocean View',
              'location': {'name': 'Mazgaon'},
              'priceValue': 30000000,
            },
            {
              'title': 'Skai',
              'location': {'name': 'Bandra'},
              'priceValue': 250000000,
            },
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    return container.read(
      searchResultsProvider(SearchQuery.fromParams(params)).future,
    );
  }

  test('a budget in the link is ignored', () async {
    for (final budget in ['< 5 Cr', '5 - 10 Cr', '10 - 20 Cr', '20 Cr +']) {
      expect(await search({'budget': budget}), hasLength(2), reason: budget);
    }
  });

  test('location and text still filter', () async {
    expect(await search({'location': 'Bandra'}), hasLength(1));
    expect(await search({'query': 'ocean'}), hasLength(1));
  });
}

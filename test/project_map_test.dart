import 'package:flutter_test/flutter_test.dart';
import 'package:m4_mobile/core/utils/project_map.dart';

/// Backend audit point 6: the property map used only the area name. The
/// website's rule (copied from its property page): lat/lng, then address,
/// then area (", Mumbai" added), then the M4 office; "View on Maps" opens the
/// admin's mapLink when there is one.
void main() {
  group('map query', () {
    test('lat/lng first', () {
      expect(
        projectMapQuery({
          'lat': 18.9647,
          'lng': '72.8436',
          'address': 'Some Road',
          'location': {'name': 'Mazgaon'},
        }),
        '18.9647,72.8436',
      );
      expect(projectMapQuery({'lat': 19.0, 'lng': 72}), '19,72');
      expect(projectMapQuery({'lat': 0, 'lng': 0}), '0,0');
    });

    test('bad lat/lng are skipped', () {
      for (final p in [
        {'lat': 95, 'lng': 72},
        {'lat': 19, 'lng': 181},
        {'lat': '', 'lng': 72},
        {'lat': 19, 'lng': null},
        {'lat': 'x', 'lng': 72},
        {'lat': 19},
      ]) {
        expect(
          projectMapQuery({...p, 'address': 'Dockyard Road, Mumbai'}),
          'Dockyard Road, Mumbai',
          reason: '$p',
        );
      }
    });

    test('then the address', () {
      expect(
        projectMapQuery({
          'address': '  Dockyard Road  ',
          'location': 'Mazgaon',
        }),
        'Dockyard Road',
      );
    });

    test('then the area, with ", Mumbai" unless it says so', () {
      expect(projectMapQuery({'location': 'Mazgaon'}), 'Mazgaon, Mumbai');
      expect(
        projectMapQuery({
          'location': {'name': 'Mazgaon'},
        }),
        'Mazgaon, Mumbai',
      );
      expect(
        projectMapQuery({'location': 'Mazgaon, Mumbai'}),
        'Mazgaon, Mumbai',
      );
      expect(projectMapQuery({'location': 'Navi MUMBAI'}), 'Navi MUMBAI');
    });

    test('NA, N/A, none and blanks are not given', () {
      for (final v in ['', '  ', 'NA', 'n/a', 'None']) {
        expect(
          projectMapQuery({'address': v, 'location': 'Mazgaon'}),
          'Mazgaon, Mumbai',
          reason: v,
        );
        expect(
          projectMapQuery({'location': v}),
          projectMapDefaultPlace,
          reason: v,
        );
      }
    });

    test('nothing at all: the M4 office (website)', () {
      expect(projectMapQuery(null), projectMapDefaultPlace);
      expect(projectMapQuery(const {}), projectMapDefaultPlace);
      expect(
        projectMapDefaultPlace,
        '604, 6th Floor, M4 Aura Heights, Grant Road, Mumbai - 400007',
      );
    });
  });

  group('View on Maps', () {
    test("the admin's mapLink when there is one", () {
      expect(
        projectMapLink({
          'mapLink': ' https://maps.app.goo.gl/abc ',
          'location': 'Mazgaon',
        }),
        'https://maps.app.goo.gl/abc',
      );
    });

    test('else Google Maps at the same place as the map', () {
      expect(
        projectMapLink({'mapLink': 'NA', 'location': 'Mazgaon'}),
        'https://www.google.com/maps?q=Mazgaon%2C%20Mumbai',
      );
      expect(
        projectMapLink({'lat': 18.96, 'lng': 72.84}),
        'https://www.google.com/maps?q=18.96%2C72.84',
      );
    });
  });
}

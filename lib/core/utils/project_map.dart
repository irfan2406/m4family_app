/// Where a property's map points, by the website's rule (mym4family.com,
/// property page): the admin's lat/lng first, then its address, then the area
/// name (with ", Mumbai" added unless it already says Mumbai), and last the
/// M4 office. A blank, "NA", "N/A" or "none" counts as not given.
library;

/// The M4 office, for a property with no location at all (website).
const String projectMapDefaultPlace =
    '604, 6th Floor, M4 Aura Heights, Grant Road, Mumbai - 400007';

String _given(dynamic value) {
  final text = value is String ? value.trim() : '';
  return text.isEmpty ||
          const {'na', 'n/a', 'none'}.contains(text.toLowerCase())
      ? ''
      : text;
}

/// "lat,lng" when both are numbers in range, else ''.
String _latLng(Map project) {
  final lat = project['lat'];
  final lng = project['lng'];
  if (lat == null || lat == '' || lng == null || lng == '') return '';
  final la = lat is num ? lat : num.tryParse(lat.toString().trim());
  final ln = lng is num ? lng : num.tryParse(lng.toString().trim());
  if (la == null || ln == null || !la.isFinite || !ln.isFinite) return '';
  if (la.abs() > 90 || ln.abs() > 180) return '';
  String text(num n) => n == n.truncate() ? n.toInt().toString() : '$n';
  return '${text(la)},${text(ln)}';
}

/// What the map shows for [project].
String projectMapQuery(dynamic project) {
  if (project is! Map) return projectMapDefaultPlace;
  final location = project['location'];
  final area = _given(location is Map ? location['name'] : location);
  final latLng = _latLng(project);
  if (latLng.isNotEmpty) return latLng;
  final address = _given(project['address']);
  if (address.isNotEmpty) return address;
  if (area.isNotEmpty) {
    return RegExp('mumbai', caseSensitive: false).hasMatch(area)
        ? area
        : '$area, Mumbai';
  }
  return projectMapDefaultPlace;
}

/// What "View on Maps" / "Open in Maps" opens: the admin's mapLink when there
/// is one, else Google Maps at [projectMapQuery].
String projectMapLink(dynamic project) {
  final link = project is Map ? _given(project['mapLink']) : '';
  if (link.isNotEmpty) return link;
  return 'https://www.google.com/maps?q='
      '${Uri.encodeComponent(projectMapQuery(project))}';
}

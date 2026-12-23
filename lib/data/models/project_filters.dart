/// REFINE SEARCH data from GET /api/catalog/project-filters, and the website's
/// matching rule (mym4family.com, the `matches` of its project-filters hook).
///
/// "groups" are the choices to show (the admin can change them); "projects"
/// says, per property id, its location, type and flats.
class ProjectFilterOption {
  const ProjectFilterOption({
    required this.id,
    required this.name,
    this.projects,
  });

  final String id;
  final String name;

  /// Properties that always match this choice, when the admin set a list.
  final List<String>? projects;

  static ProjectFilterOption? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final list = raw['projects'];
    return ProjectFilterOption(
      id: id,
      name: (raw['name'] ?? id).toString(),
      projects: list is List ? [for (final p in list) p.toString()] : null,
    );
  }
}

class ProjectFilterGroup {
  const ProjectFilterGroup({
    required this.key,
    required this.label,
    required this.options,
  });

  /// location, type, configuration, area, or an admin group "own:…".
  final String key;
  final String label;
  final List<ProjectFilterOption> options;

  static ProjectFilterGroup? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final key = raw['key']?.toString() ?? '';
    if (key.isEmpty) return null;
    final options = raw['options'];
    return ProjectFilterGroup(
      key: key,
      label: (raw['label'] ?? key).toString(),
      options: options is List
          ? options
                .map(ProjectFilterOption.fromJson)
                .whereType<ProjectFilterOption>()
                .toList()
          : const [],
    );
  }
}

/// One flat of a property: its configuration (e.g. "2 bhk") and area band
/// (e.g. "0-1000"), as option ids. Either may be null.
class ProjectFlatFacts {
  const ProjectFlatFacts({this.configuration, this.area});
  final String? configuration;
  final String? area;
}

class ProjectFilterFacts {
  const ProjectFilterFacts({this.location, this.type, this.flats = const []});
  final String? location;
  final String? type;
  final List<ProjectFlatFacts> flats;

  static ProjectFilterFacts fromJson(dynamic raw) {
    if (raw is! Map) return const ProjectFilterFacts();
    final flats = raw['flats'];
    return ProjectFilterFacts(
      location: raw['location']?.toString(),
      type: raw['type']?.toString(),
      flats: [
        if (flats is List)
          for (final f in flats)
            if (f is Map)
              ProjectFlatFacts(
                configuration: f['configuration']?.toString(),
                area: f['area']?.toString(),
              ),
      ],
    );
  }
}

class ProjectFilters {
  const ProjectFilters({required this.groups, required this.projects});

  final List<ProjectFilterGroup> groups;
  final Map<String, ProjectFilterFacts> projects;

  /// Reads the response body (`{status, data: {groups, projects}}`), or the
  /// data object itself.
  static ProjectFilters fromJson(dynamic body) {
    final data = body is Map && body['data'] is Map ? body['data'] : body;
    if (data is! Map) {
      return const ProjectFilters(groups: [], projects: {});
    }
    final groups = data['groups'];
    final projects = data['projects'];
    return ProjectFilters(
      groups: groups is List
          ? groups
                .map(ProjectFilterGroup.fromJson)
                .whereType<ProjectFilterGroup>()
                .toList()
          : const [],
      projects: {
        if (projects is Map)
          for (final e in projects.entries)
            e.key.toString(): ProjectFilterFacts.fromJson(e.value),
      },
    );
  }

  /// The ticked options of [key], in the server's order.
  List<ProjectFilterOption> _ticked(
    String key,
    Map<String, List<String>> chosen,
  ) {
    final ids = chosen[key];
    if (ids == null || ids.isEmpty) return const [];
    for (final g in groups) {
      if (g.key == key) {
        return [
          for (final o in g.options)
            if (ids.contains(o.id)) o,
        ];
      }
    }
    return const [];
  }

  /// True when property [projectId] passes the ticked choices [chosen]
  /// (group key → option ids):
  /// - nothing ticked: every property passes;
  /// - a property the server doesn't describe never passes a filter;
  /// - within a group any ticked choice may match, across groups all must;
  /// - a ticked choice whose own "projects" list holds this property matches
  ///   its whole group outright;
  /// - BHK and area must both match the SAME flat;
  /// - an admin group ("own:…") only matches through such lists.
  bool matches(String projectId, Map<String, List<String>> chosen) {
    final active = <String, List<ProjectFilterOption>>{};
    for (final g in groups) {
      final ticked = _ticked(g.key, chosen);
      if (ticked.isNotEmpty) active[g.key] = ticked;
    }
    if (active.isEmpty) return true;
    final facts = projects[projectId];
    if (facts == null) return false;

    // The ids still to check for a group, or null when the group places no
    // condition (nothing ticked, or a ticked choice lists this property).
    List<String>? need(String key) {
      final ticked = active[key];
      if (ticked == null ||
          ticked.any((o) => o.projects?.contains(projectId) ?? false)) {
        return null;
      }
      return [for (final o in ticked) o.id];
    }

    final location = need('location');
    final type = need('type');
    final configuration = need('configuration');
    final area = need('area');

    if (location != null && !location.contains(facts.location ?? '')) {
      return false;
    }
    if (type != null && !type.contains(facts.type ?? '')) return false;
    if ((configuration != null || area != null) &&
        !facts.flats.any(
          (f) =>
              (configuration == null ||
                  configuration.contains(f.configuration ?? '')) &&
              (area == null || area.contains(f.area ?? '')),
        )) {
      return false;
    }
    for (final key in active.keys) {
      if (key.startsWith('own:') && need(key) != null) return false;
    }
    return true;
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';

class SelectionLogsState {
  final List<dynamic> logs;
  // Top-level categoryNames from GET /api/custom-views/my: { "<catId>": "Flooring" }.
  final Map<String, dynamic> categoryNames;
  final bool isLoading;
  final String? error;

  SelectionLogsState({
    this.logs = const [],
    this.categoryNames = const {},
    this.isLoading = false,
    this.error,
  });

  SelectionLogsState copyWith({
    List<dynamic>? logs,
    Map<String, dynamic>? categoryNames,
    bool? isLoading,
    String? error,
  }) {
    return SelectionLogsState(
      logs: logs ?? this.logs,
      categoryNames: categoryNames ?? this.categoryNames,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class SelectionLogsNotifier extends StateNotifier<SelectionLogsState> {
  final Ref _ref;

  SelectionLogsNotifier(this._ref) : super(SelectionLogsState());

  Future<void> fetchLogs() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final apiClient = _ref.read(apiClientProvider);
      final response = await apiClient.getMyCustomViews();

      if (response.data['status'] == true) {
        final cat = response.data['categoryNames'];
        state = state.copyWith(
          logs: response.data['data'] ?? [],
          categoryNames: cat is Map
              ? Map<String, dynamic>.from(cat)
              : const {},
          isLoading: false,
        );
      } else {
        state = state.copyWith(
          isLoading: false,
          error: response.data['message'] ?? 'Failed to load selection logs',
        );
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}

final selectionLogsProvider =
    StateNotifierProvider<SelectionLogsNotifier, SelectionLogsState>((ref) {
      return SelectionLogsNotifier(ref);
    });

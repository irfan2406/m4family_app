import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/data/models/ticket_model.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/support/support_screen.dart';

/// Support Hub › Operational Logs shows each ticket's number the same way as
/// Ticket Logs and the chat header: the server's ticketId, else the id's last
/// 8 characters in capitals. It showed the id's FIRST 8 in small letters, so
/// one ticket had two different numbers (found Dec 24, 2026).
class _FakeApi extends ApiClient {
  _FakeApi(this.tickets) : super(baseUrl: 'http://localhost');
  final List<Map<String, dynamic>> tickets;

  @override
  Future<Response> getTickets() async => Response(
    requestOptions: RequestOptions(path: '/api/tickets'),
    statusCode: 200,
    data: {'status': true, 'data': tickets},
  );
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => null,
    );
  });

  Future<void> open(
    WidgetTester tester,
    List<Map<String, dynamic>> tickets,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 2000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(_FakeApi(tickets))],
        child: const MaterialApp(home: SupportScreen()),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  const id = '6b210c21a43f9e007009076d';

  testWidgets('no ticketId: the last 8 of the id, as in Ticket Logs', (
    tester,
  ) async {
    final ticket = {
      '_id': id,
      'subject': 'EASY',
      'status': 'Open',
      'createdAt': '2026-12-15T09:45:00Z',
    };
    await open(tester, [ticket]);
    final logsNumber = TicketModel.fromJson(ticket).displayId;
    expect(logsNumber, '7009076D');
    expect(find.text(logsNumber), findsOneWidget);
    expect(find.text('6b210c21'), findsNothing, reason: 'the old number');
  });

  test('an empty ticketId counts as none (as in the chat header)', () {
    for (final empty in ['', '   ']) {
      final ticket = TicketModel.fromJson({
        '_id': id,
        'ticketId': empty,
        'subject': 'EASY',
        'createdAt': '2026-12-15T09:45:00Z',
      });
      expect(ticket.displayId, '7009076D', reason: '"$empty"');
    }
  });

  testWidgets("the server's ticketId when it sends one", (tester) async {
    await open(tester, [
      {
        '_id': id,
        'ticketId': 'TICK-6A70AE',
        'subject': 'EASY',
        'status': 'Open',
        'createdAt': '2026-12-15T09:45:00Z',
      },
    ]);
    expect(find.text('TICK-6A70AE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

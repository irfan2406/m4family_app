import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/screens/support/ticket_detail_screen.dart';

/// Ticket chat (customer, investor and partner share it): the date chip shows
/// the day the messages were sent, one chip per day. It showed TODAY's date
/// above every chat, so a ticket from Dec 15 read "Thursday, Dec 24" (found
/// Dec 16 and Dec 24, 2026).
class _FakeApiClient extends ApiClient {
  _FakeApiClient(this.ticket) : super(baseUrl: 'http://api.example.com');
  final Map<String, dynamic> ticket;

  @override
  Future<Response> getTicketDetail(String ticketId) async => Response(
    requestOptions: RequestOptions(path: '/api/tickets/$ticketId'),
    statusCode: 200,
    data: {'status': true, 'data': ticket},
  );
}

Map<String, dynamic> _ticket(List<Map<String, dynamic>> messages) => {
  '_id': '6b210c21000000007009076d',
  'subject': 'EASY',
  'status': 'open',
  'messages': messages,
};

// Midday UTC, so the day is the same in India and in UTC test runs.
const _dec15a = '2026-12-15T09:45:00Z';
const _dec15b = '2026-12-15T09:58:00Z';
const _dec18 = '2026-12-18T06:30:00Z';

String _chip(String iso) => DateFormat(
  'EEEE, MMM d',
).format(DateTime.parse(iso).toLocal()).toUpperCase();

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> open(WidgetTester tester, Map<String, dynamic> ticket) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_FakeApiClient(ticket)),
        ],
        child: MaterialApp(
          home: TicketDetailScreen(
            ticketId: ticket['_id'] as String,
            initialTicket: ticket,
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  final today = DateFormat('EEEE, MMM d').format(DateTime.now()).toUpperCase();

  testWidgets('the day the messages were sent, not today', (tester) async {
    await open(
      tester,
      _ticket([
        {'sender': 'u1', 'text': 'discription', 'timestamp': _dec15a},
        {'sender': 'u1', 'text': 'hi', 'timestamp': _dec15b},
      ]),
    );
    expect(find.text(_chip(_dec15a)), findsOneWidget, reason: 'one per day');
    expect(find.text(today), findsNothing);
    expect(find.text('discription'), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);
  });

  testWidgets('a new chip where a new day starts', (tester) async {
    await open(
      tester,
      _ticket([
        {'sender': 'u1', 'text': 'first', 'timestamp': _dec15a},
        {'sender': 'u1', 'text': 'later', 'timestamp': _dec18},
      ]),
    );
    final first = find.text(_chip(_dec15a));
    final second = find.text(_chip(_dec18));
    expect(first, findsOneWidget);
    expect(second, findsOneWidget);
    // Each chip sits above its own day's message.
    expect(
      tester.getTopLeft(first).dy,
      lessThan(tester.getTopLeft(find.text('first')).dy),
    );
    expect(
      tester.getTopLeft(find.text('first')).dy,
      lessThan(tester.getTopLeft(second).dy),
    );
    expect(
      tester.getTopLeft(second).dy,
      lessThan(tester.getTopLeft(find.text('later')).dy),
    );
  });

  testWidgets('a message with no time gets no made-up date', (tester) async {
    await open(
      tester,
      _ticket([
        {'sender': 'u1', 'text': 'no time'},
      ]),
    );
    expect(find.text('no time'), findsOneWidget);
    expect(find.text(today), findsNothing);
  });
}

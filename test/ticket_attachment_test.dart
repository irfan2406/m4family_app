import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/network/api_client.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:m4_mobile/presentation/providers/support_provider.dart';
import 'package:m4_mobile/presentation/screens/support/create_ticket_screen.dart';

/// Raise a Ticket. POST /api/tickets reads JSON only and takes ONE file, as
/// `attachment` = the `data.fileUrl` of POST /api/upload. The form sent picked
/// files as a multipart body, which the server cannot read, and its file
/// section had been hidden since May. Like the website's New Ticket page it
/// now takes one picture or PDF, uploads it first and sends its address.
class _FakeApi extends ApiClient {
  _FakeApi({this.uploadAnswer, this.uploadFails = false})
    : super(baseUrl: 'http://localhost');

  final Map<String, dynamic>? uploadAnswer;
  final bool uploadFails;
  final uploads = <String>[];
  final tickets = <Map<String, dynamic>>[];

  @override
  Future<Response> uploadFile(String filePath) async {
    uploads.add(filePath);
    if (uploadFails) {
      throw DioException(
        requestOptions: RequestOptions(path: '/api/upload'),
        type: DioExceptionType.connectionError,
      );
    }
    return Response(
      requestOptions: RequestOptions(path: '/api/upload'),
      statusCode: 200,
      data:
          uploadAnswer ??
          {
            'status': true,
            'data': {'fileUrl': '/uploads/media/receipt.pdf'},
          },
    );
  }

  @override
  Future<Response> createTicket(Map<String, dynamic> data) async {
    tickets.add(data);
    return Response(
      requestOptions: RequestOptions(path: '/api/tickets'),
      statusCode: 201,
      data: {'status': true, 'data': {}},
    );
  }

  @override
  Future<Response> getTickets() async => Response(
    requestOptions: RequestOptions(path: '/api/tickets'),
    statusCode: 200,
    data: {'status': true, 'data': []},
  );
}

/// Records what really goes over the wire.
class _RecordingAdapter implements HttpClientAdapter {
  RequestOptions? sent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent = options;
    return ResponseBody.fromString(
      jsonEncode({'status': true, 'data': {}}),
      201,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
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

  ProviderContainer containerFor(_FakeApi api) {
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<bool> raise(ProviderContainer c, {String? attachment}) => c
      .read(supportProvider.notifier)
      .createTicket(
        subject: 'Payment receipt',
        category: 'Billing',
        message: 'Please check.',
        attachment: attachment,
      );

  test('the file is uploaded first and sent as one attachment', () async {
    final api = _FakeApi();
    final c = containerFor(api);
    expect(await raise(c, attachment: '/phone/receipt.pdf'), isTrue);
    expect(api.uploads, ['/phone/receipt.pdf']);
    expect(api.tickets.single, {
      'subject': 'Payment receipt',
      'category': 'Billing',
      'message': 'Please check.',
      'priority': 'Medium',
      'attachment': '/uploads/media/receipt.pdf',
    });
  });

  test('no file: nothing is uploaded and no attachment is sent', () async {
    final api = _FakeApi();
    expect(await raise(containerFor(api)), isTrue);
    expect(api.uploads, isEmpty);
    expect(api.tickets.single.containsKey('attachment'), isFalse);
    expect(api.tickets.single.containsKey('attachments'), isFalse);
  });

  test('a failed upload sends no ticket, in the website words', () async {
    final api = _FakeApi(uploadFails: true);
    final c = containerFor(api);
    expect(await raise(c, attachment: '/phone/receipt.pdf'), isFalse);
    expect(api.tickets, isEmpty);
    expect(
      c.read(supportProvider).error,
      endsWith(
        ". The ticket wasn't sent - try again, or remove the attachment.",
      ),
    );
  });

  test("an upload refused with a message: the server's words", () async {
    final api = _FakeApi(
      uploadAnswer: {'status': false, 'message': 'File too large.'},
    );
    final c = containerFor(api);
    expect(await raise(c, attachment: '/phone/big.pdf'), isFalse);
    expect(api.tickets, isEmpty);
    expect(
      c.read(supportProvider).error,
      "File too large. The ticket wasn't sent - try again, or remove the "
      'attachment.',
    );
  });

  test('POST /api/tickets goes as JSON, never multipart', () async {
    final api = ApiClient(baseUrl: 'http://localhost');
    final adapter = _RecordingAdapter();
    api.dio.httpClientAdapter = adapter;
    await api.createTicket({
      'subject': 'S',
      'message': 'M',
      'attachment': '/uploads/media/receipt.pdf',
    });
    expect(adapter.sent!.path, '/api/tickets');
    expect(adapter.sent!.data, isA<Map>());
    expect(adapter.sent!.data, isNot(isA<FormData>()));
    expect(adapter.sent!.contentType, contains('application/json'));
  });

  testWidgets('the form shows its one-file Attachments section again', (
    t,
  ) async {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = const Size(320, 1600);
    addTearDown(t.view.reset);
    final api = _FakeApi();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          authProvider.overrideWith((ref) => AuthNotifier(api)),
        ],
        child: const MaterialApp(home: CreateTicketScreen()),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    expect(find.text('ATTACHMENTS'), findsOneWidget);
    expect(find.text('ADD FILES (PDF, JPG)'), findsOneWidget);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' as flutter_material;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;

import 'package:frontend/main.dart';

class _MockHeaders implements HttpHeaders {
  final Map<String, List<String>> _map = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name] = [value.toString()];
  }

  @override
  void forEach(void Function(String name, List<String> values) f) {
    _map.forEach(f);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('_MockHeaders.${invocation.memberName}');
}

class _MockResponse implements HttpClientResponse {
  _MockResponse(String body, int cl)
      : contentLength = cl <= 0 ? utf8.encode(body).length : cl,
        _stream = Stream<List<int>>.fromIterable([utf8.encode(body)]);

  final Stream<List<int>> _stream;
  @override
  final int contentLength;

  @override
  int get statusCode => HttpStatus.ok;
  @override
  String get reasonPhrase => 'OK';
  @override
  HttpHeaders get headers => _headers;
  static final _headers = _MockHeaders();
  @override
  bool get isRedirect => false;
  @override
  bool get persistentConnection => false;
  @override
  List<RedirectInfo> get redirects => const <RedirectInfo>[];
  @override
  Stream<List<int>> handleError(Function onError,
      {bool Function(dynamic)? test}) {
    return _stream.handleError(onError, test: test);
  }

  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
      {Function? onError,
      void Function()? onDone,
      bool? cancelOnError}) {
    return _stream.listen(onData,
        onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('_MockResponse.${invocation.memberName}');
}

class _MockHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _MockHttpClient();
  }
}

class _MockHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  int? maxConnectionsPerHost;

  @override
  String? userAgent;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _MockRequest(url);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _MockRequest(url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('_MockHttpClient.${invocation.memberName}');
}

class _MockRequest implements HttpClientRequest {
  _MockRequest(this.url);

  final Uri url;

  @override
  final HttpHeaders headers = _MockHeaders();

  @override
  bool followRedirects = false;

  @override
  int maxRedirects = 5;

  @override
  int contentLength = -1;

  @override
  bool persistentConnection = false;

  @override
  Uri get uri => url;

  @override
  Future<HttpClientResponse> close() async {
    final body = jsonEncode({
      'products': List.generate(8, (i) {
        return {
          'id': i + 1,
          'name': 'Producto de prueba $i',
          'basePrice': 10 + i,
          'category': 'Frutas',
          'images': <String>[],
        };
      }),
      'total': 8,
    });
    final body2 = jsonEncode(<Object>[]);
    if (url.path.contains('products')) return _MockResponse(body, -1);
    if (url.path.contains('categories')) return _MockResponse(body2, -1);
    return _MockResponse(jsonEncode({'status': 'ok'}), -1);
  }

  @override
  void add(List<int> data) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final _ in stream) {}
  }

  @override
  void write(Object? object) {}

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {}

  @override
  void writeCharCode(int charCode) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('_MockRequest.${invocation.memberName}');
}

void main() {
  setUp(() => Get.testMode = true);

  testWidgets('Mobile storefront renders without overflow', (tester) async {
    HttpOverrides.global = _MockHttpOverrides();
    tester.view.physicalSize = const flutter_material.Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MyApp());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Let any Snackbar (GetX, 3s) auto-dismiss and settle its animation so no
    // Timer/Ticker leaks at teardown.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Mercadomio'), findsWidgets);
    expect(find.byType(flutter_material.Scaffold), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Narrow desktop (800px) storefront renders without overflow',
      (tester) async {
    HttpOverrides.global = _MockHttpOverrides();
    tester.view.physicalSize = const flutter_material.Size(800, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MyApp());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    expect(find.text('Mercadomio'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
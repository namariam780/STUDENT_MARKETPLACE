import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Error raised for any failed request. [message] is safe to show to the user.
class ApiException implements Exception {
  final String message;
  final int? statusCode;

  /// True when the server could not be reached at all (server off, wrong URL, no network).
  final bool isNetwork;

  const ApiException(this.message, {this.statusCode, this.isNetwork = false});

  @override
  String toString() => message;
}

/// Thin wrapper around `package:http` that adds the base URL, the JWT and error handling.
class ApiClient {
  ApiClient({String? baseUrl}) : baseUrl = baseUrl ?? defaultBaseUrl();

  String baseUrl;
  String? token;

  /// Called when the server answers 401 to a request that carried a token.
  void Function()? onUnauthorized;

  final http.Client _client = http.Client();

  /// 10.0.2.2 is how the Android emulator reaches the computer running the server.
  static String defaultBaseUrl() {
    try {
      if (Platform.isAndroid) return 'http://10.0.2.2:8000';
    } catch (_) {}
    return 'http://127.0.0.1:8000';
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);
  Future<dynamic> post(String path, {Object? body}) =>
      _send('POST', path, body: body ?? const {});
  Future<dynamic> put(String path, {Object? body}) =>
      _send('PUT', path, body: body ?? const {});
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    final http.Response res;
    try {
      var uri = Uri.parse('$baseUrl$path');
      if (query != null && query.isNotEmpty) {
        uri = uri.replace(queryParameters: query);
      }
      final req = http.Request(method, uri);
      req.headers['Accept'] = 'application/json';
      if (token != null) req.headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      final streamed = await _client.send(req).timeout(const Duration(seconds: 15));
      res = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ApiException(
        'The server took too long to respond. Check that it is running and try again.',
        isNetwork: true,
      );
    } on SocketException {
      throw const ApiException(
        'Cannot reach the server. Check that it is running and that the API address in Settings is correct.',
        isNetwork: true,
      );
    } on http.ClientException {
      throw const ApiException(
        'Cannot reach the server. Check that it is running and that the API address in Settings is correct.',
        isNetwork: true,
      );
    } on FormatException {
      throw const ApiException(
        'The API address looks wrong. Open Settings and check it.',
        isNetwork: true,
      );
    }

    final data = _decode(res);
    if (res.statusCode >= 200 && res.statusCode < 300) return data;

    if (res.statusCode == 401 && token != null) {
      onUnauthorized?.call();
    }
    throw ApiException(_messageFrom(data, res.statusCode), statusCode: res.statusCode);
  }

  dynamic _decode(http.Response r) {
    if (r.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  String _messageFrom(dynamic body, int status) {
    if (body is Map && body['detail'] != null) {
      final d = body['detail'];
      if (d is String && d.isNotEmpty) return d;
      if (d is List && d.isNotEmpty) {
        final first = d.first;
        if (first is Map && first['msg'] != null) return first['msg'].toString();
      }
    }
    if (status == 401) return 'Your session has expired. Please sign in again.';
    if (status == 404) return 'Not found.';
    if (status >= 500) return 'The server had a problem. Please try again.';
    return 'Request failed ($status).';
  }
}

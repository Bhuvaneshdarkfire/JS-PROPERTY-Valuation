import 'dart:async';

import 'package:dio/dio.dart';

import '../auth/token_store.dart';
import '../config.dart';
import 'api_exception.dart';

/// Dio wrapper: attaches the access token, transparently refreshes it once on
/// 401 (single-flight, with refresh-token rotation) and maps errors to [ApiException].
class ApiClient {
  ApiClient(this.tokens, {Dio? dio, String? baseUrl})
      : dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl ?? AppConfig.apiBaseUrl,
              connectTimeout: AppConfig.connectTimeout,
              receiveTimeout: AppConfig.receiveTimeout,
              headers: {'Accept': 'application/json'},
            )) {
    this.dio.interceptors.add(QueuedInterceptorsWrapper(onRequest: _onRequest, onError: _onError));
  }

  final TokenStore tokens;
  final Dio dio;

  /// Called when the session can no longer be refreshed.
  void Function()? onSessionExpired;

  Future<String?>? _refreshing;

  static const _noAuth = ['/auth/login', '/auth/refresh', '/auth/forgot-password', '/auth/reset-password', '/auth/logout'];

  Future<void> _onRequest(RequestOptions o, RequestInterceptorHandler h) async {
    if (!_noAuth.contains(o.path)) {
      final t = await tokens.accessToken;
      if (t != null) o.headers['Authorization'] = 'Bearer $t';
    }
    h.next(o);
  }

  Future<void> _onError(DioException e, ErrorInterceptorHandler h) async {
    final o = e.requestOptions;
    if (e.response?.statusCode != 401 || _noAuth.contains(o.path) || o.extra['retried'] == true) return h.next(e);
    final newToken = await (_refreshing ??= _refresh().whenComplete(() => _refreshing = null));
    if (newToken == null) {
      onSessionExpired?.call();
      return h.next(e);
    }
    try {
      o.headers['Authorization'] = 'Bearer $newToken';
      o.extra['retried'] = true;
      h.resolve(await dio.fetch(o));
    } on DioException catch (err) {
      h.next(err);
    }
  }

  Future<String?> _refresh() async {
    final rt = await tokens.refreshToken;
    if (rt == null) return null;
    try {
      final r = await dio.post('/auth/refresh', data: {'refreshToken': rt});
      await tokens.save(r.data['accessToken'], r.data['refreshToken']);
      return r.data['accessToken'] as String;
    } on DioException catch (e) {
      // Only discard tokens when the server actually rejected them (not on network errors).
      if (e.response?.statusCode == 401) await tokens.clear();
      return null;
    }
  }

  Future<T> _wrap<T>(Future<Response> Function() call) async {
    try {
      final r = await call();
      return r.data as T;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<T> get<T>(String path, {Map<String, dynamic>? query}) => _wrap(() => dio.get(path, queryParameters: query));
  Future<T> post<T>(String path, {Object? data}) => _wrap(() => dio.post(path, data: data));
  Future<T> put<T>(String path, {Object? data}) => _wrap(() => dio.put(path, data: data));
  Future<T> patch<T>(String path, {Object? data}) => _wrap(() => dio.patch(path, data: data));
  Future<T> delete<T>(String path) => _wrap(() => dio.delete(path));

  Future<List<int>> getBytes(String path) => _wrap(() => dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes)));

  Future<Map<String, dynamic>> upload(String path, FormData form, {void Function(double)? onProgress, CancelToken? cancel}) => _wrap(
        () => dio.post(path,
            data: form,
            cancelToken: cancel,
            options: Options(sendTimeout: const Duration(minutes: 5)),
            onSendProgress: (sent, total) => total > 0 ? onProgress?.call(sent / total) : null),
      );
}

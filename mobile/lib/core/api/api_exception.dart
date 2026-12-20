import 'package:dio/dio.dart';

/// Normalized API error, mirroring the backend error envelope
/// `{ statusCode, code, message, details }`.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.code, this.details});

  final String message;
  final int? statusCode;
  final String? code;
  final Object? details;

  bool get isNetwork => statusCode == null;
  bool get isConflict => code == 'VERSION_CONFLICT';

  /// Human-friendly list of validation/incomplete-case messages, if any.
  List<String> get detailMessages => details is List ? (details as List).map((e) => e.toString()).toList() : const [];

  factory ApiException.fromDio(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      return ApiException(
        (data['message'] ?? 'Request failed').toString(),
        statusCode: e.response?.statusCode,
        code: data['code']?.toString(),
        details: data['details'],
      );
    }
    if (e.response != null) return ApiException('Server error (${e.response!.statusCode})', statusCode: e.response!.statusCode);
    return ApiException('No connection to the server. Your work is saved on this device.');
  }

  @override
  String toString() => message;
}

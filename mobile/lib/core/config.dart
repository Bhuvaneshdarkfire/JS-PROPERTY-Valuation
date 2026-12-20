/// Build-time configuration. Override with:
///   flutter run --dart-define=API_BASE_URL=https://valuation.example.com/api/v1
class AppConfig {
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:3000/api/v1');
  static const appName = 'JS Property Valuation Platform';
  /// Keep in sync with `version:` in pubspec.yaml.
  static const appVersion = '1.7.0';
  static const connectTimeout = Duration(seconds: 15);
  static const receiveTimeout = Duration(seconds: 60);

  /// Photos are resized/compressed on-device before upload.
  static const maxImageDimension = 2048;
  static const jpegQuality = 80;
}

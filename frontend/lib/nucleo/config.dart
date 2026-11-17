/// Configuración del cliente. Se puede definir al compilar sin tocar el código:
///   flutter run -d chrome --dart-define=API_URL=https://mi-api.run.app \
///     --dart-define=FINTOC_PUBLIC_KEY=pk_test_...
class Config {
  static const String _urlApiEnv = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );

  static const String _fintocPublicKeyEnv = String.fromEnvironment(
    'FINTOC_PUBLIC_KEY',
    defaultValue: '',
  );

  static String get urlApi => _urlApiEnv.trim();

  static String get fintocPublicKey => _fintocPublicKeyEnv.trim();
}

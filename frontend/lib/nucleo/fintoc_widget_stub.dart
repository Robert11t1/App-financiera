/// Implementación de respaldo cuando la app no corre en navegador (por ejemplo en pruebas).
void abrirWidgetFintoc({
  required String publicKey,
  String? widgetToken,
  required void Function(String exchangeToken) onSuccess,
  void Function()? onExit,
  void Function(String nombreEvento, [Object? metadata])? onEvent,
  void Function(String mensaje)? onError,
}) {
  onExit?.call();
  onError?.call(
    'La vinculación bancaria interactiva está disponible en la versión web.',
  );
}

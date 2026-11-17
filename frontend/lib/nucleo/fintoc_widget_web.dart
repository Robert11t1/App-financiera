import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

@JS('console.error')
external void _consoleError(JSString mensaje);

@JS('console.info')
external void _consoleInfo(JSString mensaje);

extension type _FintocWidget(JSObject _) implements JSObject {
  external void open();
  external void close();
  external void destroy();
}

_FintocWidget? _widgetActivo;

const Set<String> _placeholdersInvalidos = {
  '',
  'pk_test_fintoc',
  'pk_test_cambia_esto',
  'pk_test_...',
  'pk_live_...',
  'null',
  'undefined',
};

void _logError(String mensaje) {
  debugPrint('[Fintoc Error] $mensaje');
  try {
    _consoleError('[Fintoc Error] $mensaje'.toJS);
  } catch (_) {}
}

void _logInfo(String mensaje) {
  debugPrint('[Fintoc] $mensaje');
  try {
    _consoleInfo('[Fintoc] $mensaje'.toJS);
  } catch (_) {}
}

void _destruirWidgetActivo() {
  final actual = _widgetActivo;
  _widgetActivo = null;
  if (actual == null) return;
  try {
    actual.destroy();
  } catch (_) {}
}

bool _esPublicKeyValida(String llave) {
  if (_placeholdersInvalidos.contains(llave.toLowerCase())) return false;
  if (!llave.startsWith('pk_test_') && !llave.startsWith('pk_live_')) {
    return false;
  }
  return llave.length > 15;
}

String _extraerExchangeToken(JSAny? linkArg) {
  if (linkArg == null || linkArg.isUndefinedOrNull) return '';
  if (linkArg.isA<JSString>()) {
    return (linkArg as JSString).toDart.trim();
  }
  if (linkArg.isA<JSObject>()) {
    final obj = linkArg as JSObject;
    for (final prop in const ['exchangeToken', 'exchange_token', 'token']) {
      final val = obj.getProperty<JSAny?>(prop.toJS);
      if (val != null && !val.isUndefinedOrNull && val.isA<JSString>()) {
        final texto = (val as JSString).toDart.trim();
        if (texto.isNotEmpty) return texto;
      }
    }
    for (final sub in const ['link', 'data']) {
      final anidado = obj.getProperty<JSAny?>(sub.toJS);
      if (anidado != null &&
          !anidado.isUndefinedOrNull &&
          anidado.isA<JSObject>()) {
        final tokenAnidado = _extraerExchangeToken(anidado);
        if (tokenAnidado.isNotEmpty) return tokenAnidado;
      }
    }
  }
  return '';
}

/// Abre el widget oficial de Fintoc (`https://js.fintoc.com/v1/`) en Flutter Web
/// para obtener un `exchangeToken` de un solo uso y entregarlo al backend.
void abrirWidgetFintoc({
  required String publicKey,
  String? widgetToken,
  required void Function(String exchangeToken) onSuccess,
  void Function()? onExit,
  void Function(String nombreEvento, [Object? metadata])? onEvent,
  void Function(String mensaje)? onError,
}) {
  final llave = publicKey.trim();
  if (!_esPublicKeyValida(llave)) {
    const msg =
        'FINTOC_PUBLIC_KEY no es válida o contiene un placeholder. Configura una llave pública real (pk_test_... o pk_live_...) en Config.fintocPublicKey.';
    _logError('$msg Valor recibido: "$llave"');
    onExit?.call();
    onError?.call(
      'Falta configurar una FINTOC_PUBLIC_KEY válida para abrir la vinculación bancaria.',
    );
    return;
  }

  final fintocRef = globalContext.getProperty<JSAny?>('Fintoc'.toJS);
  if (!globalContext.has('Fintoc') ||
      fintocRef == null ||
      fintocRef.isUndefinedOrNull ||
      !fintocRef.isA<JSObject>()) {
    _logError(
      'window.Fintoc no está disponible. Verifica que <script src="https://js.fintoc.com/v1/"></script> esté cargado en web/index.html.',
    );
    onExit?.call();
    onError?.call(
      'No se pudo cargar el widget de Fintoc. Revisa tu conexión e inténtalo de nuevo.',
    );
    return;
  }

  var transaccionCompletada = false;
  try {
    _destruirWidgetActivo();

    final opciones = JSObject();
    opciones.setProperty('publicKey'.toJS, llave.toJS);
    opciones.setProperty('holderType'.toJS, 'individual'.toJS);
    opciones.setProperty('product'.toJS, 'movements'.toJS);
    opciones.setProperty('country'.toJS, 'cl'.toJS);

    final tokenIntencion = widgetToken?.trim() ?? '';
    if (tokenIntencion.isNotEmpty) {
      opciones.setProperty('widgetToken'.toJS, tokenIntencion.toJS);
    }

    opciones.setProperty(
      'onSuccess'.toJS,
      (([JSAny? link, JSAny? extra]) {
        try {
          final token = _extraerExchangeToken(link);
          _logInfo(
            'onSuccess recibido desde Fintoc (exchangeToken obtenido: ${token.isNotEmpty}).',
          );
          _destruirWidgetActivo();
          if (token.isNotEmpty) {
            transaccionCompletada = true;
            onSuccess(token);
          } else {
            const msg = 'Fintoc no devolvió un token de intercambio válido.';
            _logError(msg);
            onExit?.call();
            onError?.call(msg);
          }
        } catch (e, st) {
          _logError('Excepción en callback onSuccess de Fintoc: $e\n$st');
          _destruirWidgetActivo();
          onExit?.call();
          onError?.call('Error al procesar la respuesta de Fintoc: $e');
        }
      }).toJS,
    );

    opciones.setProperty(
      'onExit'.toJS,
      (([JSAny? razon, JSAny? extra]) {
        _logInfo('onExit recibido desde Fintoc (modal cerrado por el usuario).');
        _destruirWidgetActivo();
        if (!transaccionCompletada) {
          onExit?.call();
        }
      }).toJS,
    );

    opciones.setProperty(
      'onEvent'.toJS,
      (([JSAny? eventName, JSAny? metadata]) {
        try {
          final nombre = (eventName != null &&
                  !eventName.isUndefinedOrNull &&
                  eventName.isA<JSString>())
              ? (eventName as JSString).toDart
              : '${eventName?.dartify() ?? 'evento'}';
          _logInfo('onEvent: $nombre');
          onEvent?.call(nombre, metadata?.dartify());
        } catch (e) {
          _logError('Error en callback onEvent de Fintoc: $e');
        }
      }).toJS,
    );

    final fintocObj = fintocRef as JSObject;
    final widgetRef = fintocObj.callMethod<JSAny?>('create'.toJS, opciones);
    if (widgetRef == null ||
        widgetRef.isUndefinedOrNull ||
        !widgetRef.isA<JSObject>()) {
      throw StateError('Fintoc.create() no devolvió una instancia válida del widget.');
    }

    final widget = _FintocWidget(widgetRef as JSObject);
    _widgetActivo = widget;
    _logInfo(
      'Abriendo widget Fintoc (country: cl, product: movements, holderType: individual, widgetToken: ${tokenIntencion.isNotEmpty})...',
    );
    widget.open();
  } catch (e, st) {
    _logError('Fallo al inicializar o abrir el widget de Fintoc: $e\n$st');
    _destruirWidgetActivo();
    onExit?.call();
    onError?.call('No se pudo abrir el widget bancario: $e');
  }
}

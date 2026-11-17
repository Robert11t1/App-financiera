import 'package:flutter/foundation.dart';

import '../datos/repositorio_tarjetas.dart';
import '../dominio/modelos.dart';
import '../dominio/tarjeta.dart';
import '../nucleo/errores.dart';

/// Estado del tarjetero: lista, alta, detalle con gastos/ingresos, vinculación Fintoc y borrado.
class TarjetasControlador extends ChangeNotifier {
  TarjetasControlador(this._repo);

  static const maximo = 10;

  final RepositorioTarjetas _repo;

  bool cargando = false;
  bool ocupado = false;
  String? error;
  String? aviso;
  List<Tarjeta> tarjetas = const [];

  /// Tarjeta abierta en el detalle (con sus últimos gastos e ingresos).
  Tarjeta? abierta;
  bool _intercambiandoFintoc = false;

  int get gastadoMesTotal => tarjetas.fold(0, (s, t) => s + t.gastadoMes);
  bool get llegoAlMaximo => tarjetas.length >= maximo;

  Future<void> cargar() async {
    cargando = true;
    error = null;
    aviso = null;
    notifyListeners();
    try {
      tarjetas = await _repo.listar();
    } on ErrorApi catch (e) {
      error = e.mensaje;
    }
    cargando = false;
    notifyListeners();
  }

  /// Devuelve el problema en palabras simples, o null si los datos sirven.
  /// Nunca se aceptan más de 4 dígitos: así un número completo no llega a salir de la app.
  static String? validar(DatosTarjeta d) {
    final alias = d.alias.trim();
    if (alias.isEmpty) return 'Ponle un nombre a la tarjeta (ej. Visa Falabella).';
    if (alias.length > 40) return 'El nombre puede tener hasta 40 letras.';
    final banco = d.banco.trim();
    if (banco.isEmpty) return 'Escribe el banco o la tienda.';
    if (banco.length > 40) return 'El banco puede tener hasta 40 letras.';
    if (!RegExp(r'^[0-9]{4}$').hasMatch(d.ultimos4)) {
      return 'Anota solo los últimos 4 dígitos. Nunca pedimos el número completo.';
    }
    if (d.esCredito) {
      final c = d.cupo;
      if (c != null && (c <= 0 || c > 1000000000)) return 'El cupo debe ser mayor a cero.';
      final dia = d.diaPago;
      if (dia != null && (dia < 1 || dia > 31)) return 'El día de pago va entre 1 y 31.';
    }
    return null;
  }

  Future<bool> crear(DatosTarjeta datos) async {
    final problema = validar(datos);
    if (problema != null) {
      error = problema;
      notifyListeners();
      return false;
    }
    return _accion(() async {
      await _repo.crear(DatosTarjeta(
        alias: datos.alias.trim(),
        banco: datos.banco.trim(),
        esCredito: datos.esCredito,
        ultimos4: datos.ultimos4,
        color: datos.color,
        cupo: datos.cupo,
        diaPago: datos.diaPago,
      ));
      tarjetas = await _repo.listar();
    });
  }

  Future<bool> abrir(String tarjetaId) => _accion(() async {
        abierta = await _repo.detalle(tarjetaId);
      });

  void cerrar() {
    abierta = null;
    notifyListeners();
  }

  /// Prepara la apertura del widget de Fintoc activando el estado de carga (`ocupado`)
  /// y solicitando un `widget_token` (`Link Intent`) al backend si está disponible.
  Future<IntencionFintoc?> prepararVinculacionFintoc() async {
    ocupado = true;
    error = null;
    aviso = null;
    notifyListeners();
    try {
      return await _repo.crearIntencionFintoc();
    } catch (e) {
      debugPrint(
        '[Fintoc] No se pudo obtener widget_token previo ($e). Se abrirá con publicKey.',
      );
      return null;
    }
  }

  /// Cierra el estado de carga si la persona cierra el modal de Fintoc (`onExit`)
  /// o si se cancela la apertura antes de intercambiar el token.
  void cancelarVinculacionFintoc() {
    if (_intercambiandoFintoc) return;
    ocupado = false;
    cargando = false;
    notifyListeners();
  }

  void reportarError(String mensaje) {
    _intercambiandoFintoc = false;
    ocupado = false;
    cargando = false;
    error = mensaje;
    aviso = null;
    notifyListeners();
  }

  Future<bool> eliminar(String tarjetaId) => _accion(() async {
        await _repo.eliminar(tarjetaId);
        abierta = null;
        tarjetas = await _repo.listar();
      });

  Future<bool> vincularFintoc(String tarjetaId, String exchangeToken) async {
    _intercambiandoFintoc = true;
    try {
      return await _accion(() async {
        await _repo.vincularFintoc(tarjetaId, exchangeToken.trim());
        var nuevos = 0;
        try {
          final res = await _repo.sincronizar(tarjetaId);
          nuevos = res.nuevos;
        } on ErrorApi {
          // La vinculación ya quedó guardada; se puede sincronizar manualmente después.
        }
        tarjetas = await _repo.listar();
        if (abierta?.id == tarjetaId) {
          abierta = await _repo.detalle(tarjetaId);
        }
        aviso = nuevos > 0
            ? 'Cuenta vinculada. Se detectaron $nuevos movimiento(s) por confirmar.'
            : 'Cuenta vinculada vía Open Banking.';
      });
    } finally {
      _intercambiandoFintoc = false;
    }
  }

  Future<ResultadoSincronizacion?> sincronizar(String tarjetaId) async {
    ResultadoSincronizacion? resultado;
    final ok = await _accion(() async {
      resultado = await _repo.sincronizar(tarjetaId);
      tarjetas = await _repo.listar();
      if (abierta?.id == tarjetaId) {
        abierta = await _repo.detalle(tarjetaId);
      }
      final n = resultado!.nuevos;
      aviso = n > 0
          ? 'Se detectaron $n movimiento(s) nuevo(s) en Confirmar.'
          : 'Sin movimientos nuevos desde la vinculación.';
    });
    return ok ? resultado : null;
  }

  Future<bool> _accion(Future<void> Function() accion) async {
    ocupado = true;
    error = null;
    aviso = null;
    notifyListeners();
    try {
      await accion();
      return true;
    } on ErrorApi catch (e) {
      error = e.mensaje;
      return false;
    } finally {
      ocupado = false;
      notifyListeners();
    }
  }
}

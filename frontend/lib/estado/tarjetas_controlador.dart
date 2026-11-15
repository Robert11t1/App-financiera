import 'package:flutter/foundation.dart';

import '../datos/repositorio_tarjetas.dart';
import '../dominio/tarjeta.dart';
import '../nucleo/errores.dart';

/// Estado del tarjetero: lista, alta, detalle con gastos y borrado.
class TarjetasControlador extends ChangeNotifier {
  TarjetasControlador(this._repo);

  static const maximo = 10;

  final RepositorioTarjetas _repo;

  bool cargando = false;
  bool ocupado = false;
  String? error;
  List<Tarjeta> tarjetas = const [];

  /// Tarjeta abierta en el detalle (con sus últimos gastos).
  Tarjeta? abierta;

  int get gastadoMesTotal => tarjetas.fold(0, (s, t) => s + t.gastadoMes);
  bool get llegoAlMaximo => tarjetas.length >= maximo;

  Future<void> cargar() async {
    cargando = true;
    error = null;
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

  Future<bool> eliminar(String tarjetaId) => _accion(() async {
        await _repo.eliminar(tarjetaId);
        abierta = null;
        tarjetas = await _repo.listar();
      });

  Future<bool> _accion(Future<void> Function() accion) async {
    ocupado = true;
    error = null;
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

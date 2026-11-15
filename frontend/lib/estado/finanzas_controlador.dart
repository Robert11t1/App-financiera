import 'package:flutter/foundation.dart';

import '../datos/repositorio_finanzas.dart';
import '../dominio/modelos.dart';
import '../nucleo/errores.dart';

/// Estado de las finanzas de la persona: resumen, movimientos y confirmaciones.
/// Después de cada cambio vuelve a pedir los datos al servidor, de modo que la
/// pantalla siempre muestra lo que realmente quedó guardado.
class FinanzasControlador extends ChangeNotifier {
  FinanzasControlador(this._repo, {this.alActualizar});

  final RepositorioFinanzas _repo;

  /// Se llama cuando los datos se recargaron (por ejemplo, para refrescar los gráficos).
  final Future<void> Function()? alActualizar;

  Resumen? resumen;
  List<Movimiento> movimientos = const [];
  List<Confirmacion> pendientes = const [];
  String periodoResumen = 'mensual';
  int mesesResumen = 1;
  bool cargando = false;
  bool ocupado = false;
  String? error;

  int get _mesesEfectivos {
    if (periodoResumen == 'mensual') return 1;
    if (periodoResumen == 'comparativo') return mesesResumen.clamp(1, 6);
    return 6;
  }

  Future<void> cambiarPeriodo(String nuevoPeriodo, {int? meses}) async {
    final nuevoMeses = nuevoPeriodo == 'mensual'
        ? 1
        : (meses != null ? meses.clamp(1, 6) : mesesResumen.clamp(1, 6));
    if (nuevoPeriodo == periodoResumen &&
        nuevoMeses == mesesResumen &&
        resumen != null) {
      return;
    }
    periodoResumen = nuevoPeriodo;
    mesesResumen = nuevoMeses;
    try {
      resumen = await _repo.resumen(
        periodo: periodoResumen,
        meses: _mesesEfectivos,
      );
      error = null;
    } on ErrorApi catch (e) {
      error = e.mensaje;
    }
    notifyListeners();
  }

  Future<void> cargar() async {
    cargando = true;
    error = null;
    notifyListeners();
    await _recargar();
    cargando = false;
    notifyListeners();
    await alActualizar?.call();
  }

  Future<void> _recargar() async {
    try {
      final (res, movs, pend) = await (
        _repo.resumen(periodo: periodoResumen, meses: _mesesEfectivos),
        _repo.movimientos(),
        _repo.confirmacionesPendientes(),
      ).wait;
      resumen = res;
      movimientos = movs;
      pendientes = pend;
    } on ErrorApi catch (e) {
      error = e.mensaje;
    }
  }

  Future<bool> _accion(Future<void> Function() accion) async {
    ocupado = true;
    error = null;
    notifyListeners();
    try {
      await accion();
    } on ErrorApi catch (e) {
      error = e.mensaje;
      ocupado = false;
      notifyListeners();
      return false;
    }
    await _recargar();
    ocupado = false;
    notifyListeners();
    await alActualizar?.call();
    return true;
  }

  Future<IngresoRegistrado?> registrarIngreso(
    int monto,
    String descripcion, {
    DateTime? fecha,
  }) async {
    if (monto <= 0) {
      error = 'El monto debe ser mayor a cero.';
      notifyListeners();
      return null;
    }
    IngresoRegistrado? resultado;
    final ok = await _accion(() async {
      resultado = await _repo.registrarIngreso(monto, descripcion, fecha: fecha);
    });
    return ok ? resultado : null;
  }

  Future<bool> registrarGasto(
    int monto,
    Categoria categoria,
    String descripcion, {
    DateTime? fecha,
    String? tarjetaId,
  }) {
    if (monto <= 0) {
      error = 'El monto debe ser mayor a cero.';
      notifyListeners();
      return Future.value(false);
    }
    return _accion(
      () => _repo.registrarGasto(
        monto,
        categoria,
        descripcion,
        fecha: fecha,
        tarjetaId: tarjetaId,
      ),
    );
  }

  Future<bool> decidir(Confirmacion c, {required bool confirmar}) =>
      _accion(() => _repo.decidir(c.id, confirmar: confirmar));

  Future<bool> eliminarMovimiento(Movimiento m) =>
      _accion(() => _repo.eliminarMovimiento(m.id));
}

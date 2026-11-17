import '../dominio/modelos.dart';
import 'cliente_api.dart';

String _isoFecha(DateTime d) {
  final limpia = DateTime(d.year, d.month, d.day);
  return '${limpia.year.toString().padLeft(4, '0')}-'
      '${limpia.month.toString().padLeft(2, '0')}-'
      '${limpia.day.toString().padLeft(2, '0')}';
}

/// Operaciones de dinero que usa la app. Los controladores dependen de esta
/// interfaz, no de HTTP.
abstract class RepositorioFinanzas {
  Future<IngresoRegistrado> registrarIngreso(
    int monto,
    String descripcion, {
    DateTime? fecha,
  });
  Future<void> registrarGasto(
    int monto,
    Categoria categoria,
    String descripcion, {
    DateTime? fecha,
    String? tarjetaId,
  });
  Future<List<Confirmacion>> confirmacionesPendientes();
  Future<void> decidir(String confirmacionId, {required bool confirmar});
  Future<List<MovimientoPendiente>> movimientosPendientes();
  Future<void> confirmarMovimientoPendiente(
    String id, {
    String? descripcion,
    Categoria? categoria,
  });
  Future<void> descartarMovimientoPendiente(String id);
  Future<Resumen> resumen({String? mes, String? periodo, int? meses});
  Future<List<Movimiento>> movimientos();
  Future<void> eliminarMovimiento(String id);
}

class RepositorioFinanzasApi implements RepositorioFinanzas {
  RepositorioFinanzasApi(this._api);

  final ClienteApi _api;

  @override
  Future<IngresoRegistrado> registrarIngreso(
    int monto,
    String descripcion, {
    DateTime? fecha,
  }) async {
    final cuerpo = <String, dynamic>{
      'monto': monto,
      'descripcion': descripcion,
      if (fecha != null) 'fecha': _isoFecha(fecha),
    };
    final d = await _api.post('/ingresos', cuerpo: cuerpo) as Map<String, dynamic>;
    return IngresoRegistrado.fromJson(d);
  }

  @override
  Future<void> registrarGasto(
    int monto,
    Categoria categoria,
    String descripcion, {
    DateTime? fecha,
    String? tarjetaId,
  }) async {
    await _api.post('/gastos', cuerpo: {
      'monto': monto,
      'categoria': categoria.clave,
      'descripcion': descripcion,
      if (fecha != null) 'fecha': _isoFecha(fecha),
      if (tarjetaId != null) 'tarjeta_id': tarjetaId,
    });
  }

  @override
  Future<List<Confirmacion>> confirmacionesPendientes() async {
    final l = await _api.get('/confirmaciones/pendientes') as List<dynamic>;
    return l
        .map((e) => Confirmacion.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> decidir(String confirmacionId, {required bool confirmar}) async {
    await _api.post('/confirmaciones/$confirmacionId/decision',
        cuerpo: {'decision': confirmar ? 'confirmar' : 'rechazar'});
  }

  @override
  Future<List<MovimientoPendiente>> movimientosPendientes() async {
    final l = await _api.get('/movimientos-pendientes') as List<dynamic>;
    return l
        .map((e) => MovimientoPendiente.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> confirmarMovimientoPendiente(
    String id, {
    String? descripcion,
    Categoria? categoria,
  }) async {
    await _api.post(
      '/movimientos-pendientes/${Uri.encodeComponent(id)}/confirmar',
      cuerpo: {
        if (descripcion != null) 'descripcion': descripcion,
        if (categoria != null) 'categoria': categoria.clave,
      },
    );
  }

  @override
  Future<void> descartarMovimientoPendiente(String id) async {
    await _api.post('/movimientos-pendientes/${Uri.encodeComponent(id)}/descartar');
  }

  @override
  Future<Resumen> resumen({String? mes, String? periodo, int? meses}) async {
    final params = <String>[
      if (mes != null) 'mes=$mes',
      if (periodo != null && mes == null) 'periodo=$periodo',
      if (meses != null && mes == null) 'meses=$meses',
    ];
    final ruta = params.isEmpty ? '/resumen' : '/resumen?${params.join('&')}';
    final d = await _api.get(ruta) as Map<String, dynamic>;
    return Resumen.fromJson(d);
  }

  @override
  Future<List<Movimiento>> movimientos() async {
    final l = await _api.get('/movimientos') as List<dynamic>;
    return l
        .map((e) => Movimiento.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> eliminarMovimiento(String id) async {
    await _api.delete('/movimientos/$id');
  }
}

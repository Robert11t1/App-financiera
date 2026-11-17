import 'package:flutter/material.dart';

import '../nucleo/formato.dart';

int _entero(Object? valor) => (valor as num).toInt();
int? _enteroOpcional(Object? valor) => valor == null ? null : _entero(valor);

/// Colores que la persona puede elegir para una tarjeta. La clave es la que entiende el servidor.
const coloresTarjeta = <String, Color>{
  'azul': Color(0xFF1F4E79),
  'verde': Color(0xFF1D7A4D),
  'naranjo': Color(0xFFC2570C),
  'morado': Color(0xFF6A3FA0),
  'rojo': Color(0xFFA32323),
  'negro': Color(0xFF263238),
};

Color colorDeTarjeta(String clave) => coloresTarjeta[clave] ?? coloresTarjeta['azul']!;

/// Un gasto que la persona anotó con una tarjeta.
class GastoTarjeta {
  const GastoTarjeta({
    required this.id,
    required this.monto,
    required this.categoria,
    required this.descripcion,
    required this.fecha,
  });

  factory GastoTarjeta.fromJson(Map<String, dynamic> j) => GastoTarjeta(
        id: j['id'] as String,
        monto: _entero(j['monto']),
        categoria: j['categoria'] as String?,
        descripcion: j['descripcion'] as String,
        fecha: j['fecha'] as String,
      );

  final String id;
  final int monto;
  final String? categoria;
  final String descripcion;
  final String fecha;
}

/// Un abono confirmado que llegó a esta tarjeta/cuenta vía Open Banking.
class IngresoTarjeta {
  const IngresoTarjeta({
    required this.id,
    required this.monto,
    required this.descripcion,
    required this.fecha,
  });

  factory IngresoTarjeta.fromJson(Map<String, dynamic> j) => IngresoTarjeta(
        id: j['id'] as String,
        monto: _entero(j['monto']),
        descripcion: j['descripcion'] as String,
        fecha: j['fecha'] as String,
      );

  final String id;
  final int monto;
  final String descripcion;
  final String fecha;
}

/// Una tarjeta del tarjetero. Solo se guardan los últimos 4 dígitos: nunca el número
/// completo ni la clave de seguridad. Los montos "por pagar" y "cupo disponible" son
/// estimaciones con los gastos que la persona anotó con esa tarjeta.
class Tarjeta {
  const Tarjeta({
    required this.id,
    required this.alias,
    required this.banco,
    required this.esCredito,
    required this.ultimos4,
    required this.color,
    required this.cupo,
    required this.diaPago,
    required this.gastadoMes,
    required this.porPagar,
    required this.cupoDisponible,
    required this.proximoPago,
    required this.diasParaPago,
    this.estaVinculada = false,
    this.fechaVinculacion,
    this.ingresadoMes = 0,
    this.gastos = const [],
    this.ingresos = const [],
  });

  factory Tarjeta.fromJson(Map<String, dynamic> j) => Tarjeta(
        id: j['id'] as String,
        alias: j['alias'] as String,
        banco: j['banco'] as String,
        esCredito: j['tipo'] == 'credito',
        ultimos4: j['ultimos4'] as String,
        color: j['color'] as String,
        cupo: _enteroOpcional(j['cupo']),
        diaPago: _enteroOpcional(j['dia_pago']),
        gastadoMes: _entero(j['gastado_mes']),
        porPagar: _enteroOpcional(j['por_pagar']),
        cupoDisponible: _enteroOpcional(j['cupo_disponible']),
        proximoPago: j['proximo_pago'] as String?,
        diasParaPago: _enteroOpcional(j['dias_para_pago']),
        estaVinculada: (j['esta_vinculada'] as bool?) ?? false,
        fechaVinculacion: j['fecha_vinculacion'] == null
            ? null
            : DateTime.tryParse(j['fecha_vinculacion'] as String)?.toLocal(),
        ingresadoMes: j['ingresado_mes'] == null ? 0 : _entero(j['ingresado_mes']),
        gastos: ((j['gastos'] as List<dynamic>?) ?? const [])
            .map((e) => GastoTarjeta.fromJson(e as Map<String, dynamic>))
            .toList(),
        ingresos: ((j['ingresos'] as List<dynamic>?) ?? const [])
            .map((e) => IngresoTarjeta.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  final String id;
  final String alias;
  final String banco;
  final bool esCredito;
  final String ultimos4;
  final String color;
  final int? cupo;
  final int? diaPago;
  final int gastadoMes;
  final int? porPagar;
  final int? cupoDisponible;
  final String? proximoPago;
  final int? diasParaPago;
  final bool estaVinculada;
  final DateTime? fechaVinculacion;
  final int ingresadoMes;
  final List<GastoTarjeta> gastos;
  final List<IngresoTarjeta> ingresos;

  String get tipoEtiqueta => esCredito ? 'Crédito' : 'Débito';

  String get textoVinculacion {
    final fv = fechaVinculacion;
    if (!estaVinculada) return 'No vinculada';
    if (fv == null) return 'Vinculada vía Open Banking';
    final iso =
        '${fv.year.toString().padLeft(4, '0')}-${fv.month.toString().padLeft(2, '0')}-${fv.day.toString().padLeft(2, '0')}';
    return 'Vinculada vía Open Banking • Desde ${fechaCorta(iso)}';
  }

  /// "Hoy", "Mañana" o "En N días"; null si la tarjeta no tiene fecha de pago.
  String? get textoDiasParaPago {
    final d = diasParaPago;
    if (d == null) return null;
    if (d == 0) return 'Hoy';
    if (d == 1) return 'Mañana';
    return 'En $d días';
  }

  /// Fracción del cupo ya usada (0 a 1), para la barra de la tarjeta.
  double get usoDelCupo {
    final c = cupo, d = cupoDisponible;
    if (c == null || d == null || c <= 0) return 0;
    return ((c - d) / c).clamp(0.0, 1.0);
  }
}

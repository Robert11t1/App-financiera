import 'package:flutter/foundation.dart';

import '../datos/repositorio_dashboard.dart';
import '../dominio/modelos.dart';
import '../nucleo/errores.dart';

/// Estado centralizado del filtro, gráficos, metas vinculadas y alertas del panel.
class DashboardControlador extends ChangeNotifier {
  DashboardControlador(this._repo);

  final RepositorioDashboard _repo;

  bool cargando = false;
  String? error;

  /// 'mensual' (individual 1 mes), 'comparativo' (1 a 6 meses), o 'anual'.
  String periodo = 'mensual';

  /// Cantidad de meses en el filtro mensual comparativo (1 a 6).
  int cantidadMeses = 6;

  List<MesTendencia> meses = const [];

  /// Meta financiera activa establecida por el usuario.
  MetaAhorro? metaActiva;

  /// Mes seleccionado en el calendario desplegable de la vista comparativa.
  String? mesCalendarioSeleccionado;

  bool get esMensualSimple => periodo == 'mensual';
  bool get esComparativo => periodo == 'comparativo';
  bool get esAnual => periodo == 'anual';

  /// Cantidad efectiva de periodos a consultar al backend.
  int get mesesConsulta {
    if (periodo == 'mensual') return 1;
    if (periodo == 'comparativo') return cantidadMeses.clamp(1, 6);
    return 6;
  }

  /// El mes más reciente (el actual), o null si todavía no hay datos.
  MesTendencia? get actual => meses.isEmpty ? null : meses.last;

  /// Mes actualmente seleccionado en el selector de calendario comparativo.
  MesTendencia? get mesSeleccionado {
    if (meses.isEmpty) return null;
    if (mesCalendarioSeleccionado != null) {
      for (final m in meses) {
        if (m.mes == mesCalendarioSeleccionado) return m;
      }
    }
    return actual;
  }

  /// Hay algo que graficar: al menos un mes con ingresos o gastos.
  bool get hayDatos => meses.any((m) => m.ingresos > 0 || m.gastos > 0);

  /// El valor más alto de todas las barras; sirve para dar escala base al gráfico.
  int get maximo {
    var tope = 0;
    for (final m in meses) {
      if (m.ingresos > tope) tope = m.ingresos;
      if (m.gastos > tope) tope = m.gastos;
    }
    return tope;
  }

  /// Monto objetivo de la meta activa (si existe).
  int? get limiteMeta => metaActiva?.montoObjetivo;

  /// Fecha objetivo de la meta activa (si existe).
  DateTime? get fechaLimiteMeta {
    final iso = metaActiva?.fechaLimite;
    if (iso == null || iso.isEmpty) return null;
    return DateTime.tryParse(iso);
  }

  /// Escala ajustada proporcionalmente considerando el límite de la meta activa o metas mensuales.
  int get maximoConMeta {
    var tope = maximo;
    for (final m in meses) {
      final metaMes = m.metaObjetivo;
      if (metaMes != null && metaMes > tope) {
        tope = metaMes;
      }
    }
    final limite = limiteMeta;
    if (limite != null && limite > tope) {
      tope = limite;
    }
    return tope;
  }

  /// Total de ingresos acumulados en la serie activa.
  int get ingresosPeriodo => meses.fold<int>(0, (s, m) => s + m.ingresos);

  /// Total de gastos acumulados en la serie activa.
  int get gastosPeriodo => meses.fold<int>(0, (s, m) => s + m.gastos);

  /// Saldo disponible real del periodo activo (Ingresos - Gastos).
  int get disponiblePeriodo => ingresosPeriodo - gastosPeriodo;

  /// Evalúa la capacidad real de cumplir la meta usando el saldo disponible (Ingresos - Gastos)
  /// frente al monto objetivo de la meta. Solo aplica en vistas mensuales ('mensual' y 'comparativo');
  /// excluye 'anual'. Si Disponible >= Meta, oculta la alerta roja.
  bool get alertaMetaSuperada {
    if (esAnual) return false;
    final limite = limiteMeta;
    if (limite == null || limite <= 0 || !hayDatos) return false;
    if (esMensualSimple) {
      final m = actual;
      if (m == null) return false;
      final disponible = m.ingresos - m.gastos;
      return disponible < limite;
    }
    return disponiblePeriodo < limite;
  }

  /// Gastos por categoría del periodo activo, solo las que tienen gasto, de mayor a menor.
  /// En Mensual y Filtro mensual suma todos los meses del rango activo; en Anual usa el año actual.
  List<MapEntry<Categoria, int>> get gastosDelMes {
    if (meses.isEmpty) return const [];
    if (!esAnual) {
      final acumulado = <Categoria, int>{
        for (final c in Categoria.values) c: 0,
      };
      for (final m in meses) {
        for (final e in m.gastosPorCategoria.entries) {
          acumulado[e.key] = (acumulado[e.key] ?? 0) + e.value;
        }
      }
      final lista = acumulado.entries.where((e) => e.value > 0).toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return lista;
    }
    final m = actual;
    if (m == null) return const [];
    final lista = m.gastosPorCategoria.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return lista;
  }

  void actualizarMetaActiva(MetaAhorro? nuevaMeta) {
    metaActiva = nuevaMeta;
    notifyListeners();
  }

  void seleccionarMesCalendario(String? mes) {
    if (mesCalendarioSeleccionado == mes) return;
    mesCalendarioSeleccionado = mes;
    notifyListeners();
  }

  Future<void> cambiarPeriodo(String nuevoPeriodo, {int? nuevosMeses}) async {
    final mesesObjetivo =
        nuevosMeses != null ? nuevosMeses.clamp(1, 6) : cantidadMeses;
    if (nuevoPeriodo == periodo &&
        mesesObjetivo == cantidadMeses &&
        meses.isNotEmpty) {
      return;
    }
    periodo = nuevoPeriodo;
    if (nuevosMeses != null) {
      cantidadMeses = mesesObjetivo;
    }
    await cargar();
  }

  Future<void> cambiarCantidadMeses(int nuevosMeses) async {
    final acotado = nuevosMeses.clamp(1, 6);
    if (periodo == 'comparativo' &&
        cantidadMeses == acotado &&
        meses.isNotEmpty) {
      return;
    }
    periodo = 'comparativo';
    cantidadMeses = acotado;
    await cargar();
  }

  Future<void> cargar() async {
    cargando = true;
    error = null;
    notifyListeners();
    try {
      meses = await _repo.tendencia(
        meses: mesesConsulta,
        periodo: periodo,
      );
      if (meses.isNotEmpty) {
        final existeSeleccion =
            meses.any((m) => m.mes == mesCalendarioSeleccionado);
        if (!existeSeleccion) {
          mesCalendarioSeleccionado = meses.last.mes;
        }
      } else {
        mesCalendarioSeleccionado = null;
      }
    } on ErrorApi catch (e) {
      error = e.mensaje;
    }
    cargando = false;
    notifyListeners();
  }
}

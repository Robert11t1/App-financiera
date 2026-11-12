import 'package:app_financiera/datos/repositorio_dashboard.dart';
import 'package:app_financiera/dominio/modelos.dart';
import 'package:app_financiera/estado/dashboard_controlador.dart';
import 'package:app_financiera/nucleo/errores.dart';
import 'package:flutter_test/flutter_test.dart';

MesTendencia _mes(String mes, int ingresos, int gastos, [Map<Categoria, int>? porCategoria]) =>
    MesTendencia(
      mes: mes,
      ingresos: ingresos,
      gastos: gastos,
      balance: ingresos - gastos,
      gastosPorCategoria: {
        for (final c in Categoria.values) c: porCategoria?[c] ?? 0,
      },
    );

class _RepoFalso implements RepositorioDashboard {
  _RepoFalso(this.meses);

  List<MesTendencia> meses;
  ErrorApi? fallo;

  @override
  Future<List<MesTendencia>> tendencia({
    int meses = 6,
    String periodo = 'mensual',
  }) async {
    if (fallo != null) throw fallo!;
    return this.meses;
  }
}

void main() {
  test('sin movimientos no hay datos que graficar', () async {
    final c = DashboardControlador(_RepoFalso([_mes('2026-09', 0, 0), _mes('2026-10', 0, 0)]));
    await c.cargar();
    expect(c.hayDatos, isFalse);
    expect(c.maximo, 0);
    expect(c.gastosDelMes, isEmpty);
  });

  test('el máximo toma el valor más alto de ingresos y gastos', () async {
    final c = DashboardControlador(_RepoFalso([
      _mes('2026-08', 100000, 40000),
      _mes('2026-09', 80000, 150000),
      _mes('2026-10', 200000, 20000),
    ]));
    await c.cargar();
    expect(c.hayDatos, isTrue);
    expect(c.maximo, 200000);
    expect(c.actual!.mes, '2026-10');
  });

  test('los gastos del mes salen ordenados de mayor a menor y sin ceros', () async {
    final c = DashboardControlador(_RepoFalso([
      _mes('2026-10', 100000, 60000, {
        Categoria.entretenimiento: 10000,
        Categoria.necesidades: 50000,
      }),
    ]));
    await c.cargar();
    final lista = c.gastosDelMes;
    expect(lista.map((e) => e.key), [Categoria.necesidades, Categoria.entretenimiento]);
    expect(lista.first.value, 50000);
  });

  test('un error del servidor se muestra y no deja datos viejos rotos', () async {
    final repo = _RepoFalso([_mes('2026-10', 1000, 500)]);
    final c = DashboardControlador(repo);
    await c.cargar();
    repo.fallo = const ErrorApi(null, 'No se pudo conectar con el servidor.');
    await c.cargar();
    expect(c.error, 'No se pudo conectar con el servidor.');
    expect(c.cargando, isFalse);
  });

  test('MesTendencia.fromJson lee categorías y calcula la etiqueta del mes', () {
    final m = MesTendencia.fromJson({
      'mes': '2026-10',
      'ingresos': 300000,
      'gastos': 90000,
      'balance': 210000,
      'gastos_por_categoria': {'necesidades': 70000, 'entretenimiento': 20000},
    });
    expect(m.etiqueta, 'oct');
    expect(m.gastosPorCategoria[Categoria.necesidades], 70000);
    expect(m.gastosPorCategoria[Categoria.inversion], 0);
    expect(_mes('raro', 0, 0).etiqueta, 'raro');
  });

  test('alerta de meta evalúa Disponible = Ingresos - Gastos frente a Meta y se excluye en anual', () async {
    final repo = _RepoFalso([
      _mes('2026-10', 300000, 150000), // disponible: 150000
      _mes('2026-11', 400000, 250000), // disponible: 150000 (acumulado: 300000)
    ]);
    final c = DashboardControlador(repo);
    c.actualizarMetaActiva(const MetaAhorro(
      id: 'm1',
      nombre: 'Fondo',
      montoObjetivo: 200000,
      fechaLimite: '2026-12-31',
      ahorrado: 50000,
      falta: 150000,
      porcentaje: 25,
      cumplida: false,
    ));
    await c.cargar();
    // En mensual simple: disponible nov = 150000 < meta 200000 -> alerta activa
    expect(c.alertaMetaSuperada, isTrue);

    // En comparativo (2 meses): disponible acumulado = 300000 >= meta 200000 -> oculta alerta
    await c.cambiarPeriodo('comparativo', nuevosMeses: 2);
    expect(c.alertaMetaSuperada, isFalse);

    // Si el disponible acumulado es menor que la meta (300000 < 500000) -> alerta activa
    c.actualizarMetaActiva(const MetaAhorro(
      id: 'm2',
      nombre: 'Viaje',
      montoObjetivo: 500000,
      fechaLimite: '2026-12-31',
      ahorrado: 0,
      falta: 500000,
      porcentaje: 0,
      cumplida: false,
    ));
    expect(c.alertaMetaSuperada, isTrue);

    // En vista anual nunca se muestra la alerta
    await c.cambiarPeriodo('anual');
    expect(c.alertaMetaSuperada, isFalse);
  });

  test('diasParaMeta calcula días faltantes por mes en la comparativa', () {
    final oct = _mes('2026-10', 100000, 50000);
    final nov = _mes('2026-11', 100000, 50000);
    final objetivo = DateTime(2026, 12, 15);
    final hoy = DateTime(2026, 11, 11);
    expect(nov.diasParaMeta(objetivo, hoy: hoy), 34);
    expect(oct.diasParaMeta(objetivo, hoy: hoy), 45);
    expect(nov.textoDiasParaMeta(objetivo, hoy: hoy), contains('Faltan 34'));
    expect(oct.textoDiasParaMeta(objetivo, hoy: hoy), contains('Faltaban 45'));
  });

  test('MesTendencia.fromJson lee meta_objetivo individual por mes', () {
    final jun = MesTendencia.fromJson({
      'mes': '2026-06',
      'ingresos': 350000,
      'gastos': 30000,
      'balance': 320000,
      'gastos_por_categoria': const {},
      'meta_objetivo': 300000,
    });
    final jul = MesTendencia.fromJson({
      'mes': '2026-07',
      'ingresos': 200000,
      'gastos': 50000,
      'balance': 150000,
      'gastos_por_categoria': const {},
      'meta_objetivo': null,
    });
    expect(jun.metaObjetivo, 300000);
    expect(jun.tieneMeta, isTrue);
    expect(jul.metaObjetivo, isNull);
    expect(jul.tieneMeta, isFalse);
  });
}

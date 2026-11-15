import 'package:app_financiera/dominio/modelos.dart';
import 'package:app_financiera/dominio/ritmo_meta.dart';
import 'package:flutter_test/flutter_test.dart';

MetaAhorro _meta({
  String nombre = 'Navidad',
  int objetivo = 2000000,
  String? limite = '2026-12-24',
  List<AporteMeta> aportes = const [],
  bool cumplida = false,
}) {
  final ahorrado = aportes.fold<int>(0, (s, a) => s + a.monto);
  return MetaAhorro(
    id: 'm1',
    nombre: nombre,
    montoObjetivo: objetivo,
    fechaLimite: limite,
    ahorrado: ahorrado,
    falta: objetivo > ahorrado ? objetivo - ahorrado : 0,
    porcentaje: (ahorrado * 100 ~/ objetivo).clamp(0, 100),
    cumplida: cumplida,
    aportes: aportes,
  );
}

AporteMeta _aporte(int monto, String fecha) =>
    AporteMeta(id: 'a$fecha$monto', monto: monto, fecha: fecha);

void main() {
  final hoy = DateTime(2026, 11, 14);

  test('sin fecha límite no hay aviso', () {
    expect(evaluarAvisoMeta(_meta(limite: null), hoy), isNull);
  });

  test('meta cumplida no avisa', () {
    final m = _meta(aportes: [_aporte(2000000, '2026-11-01')], cumplida: true);
    expect(evaluarAvisoMeta(m, hoy), isNull);
  });

  test('con más de 60 días de plazo no avisa aunque no haya aportes', () {
    expect(evaluarAvisoMeta(_meta(limite: '2027-05-02'), hoy), isNull);
  });

  test('un ingreso grande o el saldo del mes no activan el aviso: solo cuentan los aportes', () {
    // Queda 40 días y el ritmo cubre lo que falta: sin aviso.
    final m = _meta(
      limite: '2026-12-24',
      objetivo: 600000,
      aportes: [_aporte(300000, '2026-11-10')],
    );
    expect(evaluarAvisoMeta(m, hoy), isNull);
  });

  test('entre 31 y 60 días avisa solo si el ritmo cubre menos de la mitad', () {
    final lento = _meta(
      limite: '2026-12-24',
      aportes: [_aporte(100000, '2026-11-05')],
    );
    final aviso = evaluarAvisoMeta(lento, hoy);
    expect(aviso, isNotNull);
    expect(aviso!.nivel, NivelAvisoMeta.atencion);
    expect(aviso.diasRestantes, 40);

    final medio = _meta(
      limite: '2026-12-24',
      aportes: [_aporte(900000, '2026-11-05')],
    );
    // faltan 1.100.000; proyección 900.000*40/30 = 1.200.000 -> cubre todo.
    expect(evaluarAvisoMeta(medio, hoy), isNull);
  });

  test('con 30 días o menos y cobertura parcial es atención', () {
    final m = _meta(
      limite: '2026-12-04', // 20 días
      objetivo: 1000000,
      aportes: [_aporte(300000, '2026-11-10')],
    );
    // faltan 700.000; proyección 300.000*20/30 = 200.000 -> 28 %: riesgo.
    expect(evaluarAvisoMeta(m, hoy)!.nivel, NivelAvisoMeta.riesgo);

    final casi = _meta(
      limite: '2026-12-04',
      objetivo: 1000000,
      aportes: [_aporte(700000, '2026-11-10')],
    );
    // faltan 300.000; proyección 700.000*20/30 = 466.666 -> cubre todo.
    expect(evaluarAvisoMeta(casi, hoy), isNull);

    final parcial = _meta(
      limite: '2026-12-04',
      objetivo: 1500000,
      aportes: [_aporte(750000, '2026-11-10')],
    );
    // faltan 750.000; proyección 750.000*20/30 = 500.000 -> 66 %: atención.
    expect(evaluarAvisoMeta(parcial, hoy)!.nivel, NivelAvisoMeta.atencion);
  });

  test('con 7 días o menos y sin cubrir lo que falta es riesgo', () {
    final m = _meta(
      limite: '2026-11-20',
      objetivo: 1000000,
      aportes: [_aporte(780000, '2026-11-12')],
    );
    // faltan 220.000; proyección 780.000*6/30 = 156.000 (71 %), pero quedan menos de 8 días.
    final aviso = evaluarAvisoMeta(m, hoy);
    expect(aviso!.nivel, NivelAvisoMeta.riesgo);
    expect(aviso.mensaje, contains('quedan 6 días'));
    expect(aviso.mensaje, contains(r'$220.000'));
  });

  test('sin aportes recientes el mensaje lo dice', () {
    final m = _meta(limite: '2026-11-24');
    final aviso = evaluarAvisoMeta(m, hoy)!;
    expect(aviso.nivel, NivelAvisoMeta.riesgo);
    expect(aviso.mensaje, contains('No registras aportes'));
  });

  test('los aportes anteriores a 30 días no cuentan para el ritmo', () {
    final m = _meta(
      limite: '2026-11-24',
      objetivo: 1000000,
      aportes: [_aporte(900000, '2026-09-01')],
    );
    final aviso = evaluarAvisoMeta(m, hoy)!;
    expect(aviso.mensaje, contains('No registras aportes'));
  });

  test('plazo vencido sin cumplir se marca como vencida', () {
    final m = _meta(limite: '2026-11-01');
    final aviso = evaluarAvisoMeta(m, hoy)!;
    expect(aviso.nivel, NivelAvisoMeta.vencida);
    expect(aviso.diasRestantes, lessThan(0));
  });

  test('ahorro sin historial de aportes cargado no genera aviso falso', () {
    final m = MetaAhorro(
      id: 'm1',
      nombre: 'Navidad',
      montoObjetivo: 2000000,
      fechaLimite: '2026-11-24',
      ahorrado: 1500000,
      falta: 500000,
      porcentaje: 75,
      cumplida: false,
    );
    expect(evaluarAvisoMeta(m, hoy), isNull);
  });

  test('avisoMasUrgente prioriza riesgo y, a igual nivel, el plazo más cercano', () {
    final atencion = _meta(
      nombre: 'Viaje',
      limite: '2026-12-04',
      objetivo: 1500000,
      aportes: [_aporte(750000, '2026-11-10')],
    );
    final riesgo = _meta(nombre: 'Auto', limite: '2026-11-24');
    final vencida = _meta(nombre: 'Vieja', limite: '2026-11-01');
    final elegido = avisoMasUrgente([vencida, atencion, riesgo], hoy);
    expect(elegido!.meta.nombre, 'Auto');
    expect(avisoMasUrgente([vencida], hoy)!.nivel, NivelAvisoMeta.vencida);
    expect(avisoMasUrgente(const [], hoy), isNull);
  });
}

import 'package:app_financiera/datos/repositorio_tarjetas.dart';
import 'package:app_financiera/dominio/modelos.dart';
import 'package:app_financiera/dominio/tarjeta.dart';
import 'package:app_financiera/estado/tarjetas_controlador.dart';
import 'package:app_financiera/nucleo/errores.dart';
import 'package:flutter_test/flutter_test.dart';

class _RepoFalso implements RepositorioTarjetas {
  final List<Tarjeta> _t = [];
  ErrorApi? fallo;
  DatosTarjeta? ultimoEnviado;
  String? ultimoExchange;
  int sincronizaciones = 0;

  Tarjeta _armar(String id, DatosTarjeta d) => Tarjeta(
        id: id,
        alias: d.alias,
        banco: d.banco,
        esCredito: d.esCredito,
        ultimos4: d.ultimos4,
        color: d.color,
        cupo: d.cupo,
        diaPago: d.diaPago,
        gastadoMes: 0,
        porPagar: d.esCredito && d.diaPago != null ? 0 : null,
        cupoDisponible: d.esCredito ? d.cupo : null,
        proximoPago: d.esCredito && d.diaPago != null ? '2026-11-20' : null,
        diasParaPago: d.esCredito && d.diaPago != null ? 6 : null,
      );

  @override
  Future<List<Tarjeta>> listar() async {
    if (fallo != null) throw fallo!;
    return List.of(_t);
  }

  @override
  Future<Tarjeta> crear(DatosTarjeta datos) async {
    if (fallo != null) throw fallo!;
    ultimoEnviado = datos;
    final t = _armar('t${_t.length + 1}', datos);
    _t.add(t);
    return t;
  }

  @override
  Future<Tarjeta> detalle(String tarjetaId) async {
    if (fallo != null) throw fallo!;
    return _t.firstWhere((e) => e.id == tarjetaId);
  }

  @override
  Future<void> eliminar(String tarjetaId) async {
    if (fallo != null) throw fallo!;
    _t.removeWhere((e) => e.id == tarjetaId);
  }

  @override
  Future<IntencionFintoc?> crearIntencionFintoc() async {
    if (fallo != null) throw fallo!;
    return const IntencionFintoc(
      widgetToken: 'li_test_sec_123',
      publicKey: 'pk_test_AtX6xMFgwZdkTjWEsRtwZcmaRDHeaZzUfCNksr-xrqc',
    );
  }

  @override
  Future<void> vincularFintoc(String tarjetaId, String exchangeToken) async {
    if (fallo != null) throw fallo!;
    ultimoExchange = exchangeToken;
    final idx = _t.indexWhere((e) => e.id == tarjetaId);
    if (idx != -1) {
      final actual = _t[idx];
      _t[idx] = Tarjeta(
        id: actual.id,
        alias: actual.alias,
        banco: actual.banco,
        esCredito: actual.esCredito,
        ultimos4: actual.ultimos4,
        color: actual.color,
        cupo: actual.cupo,
        diaPago: actual.diaPago,
        gastadoMes: actual.gastadoMes,
        porPagar: actual.porPagar,
        cupoDisponible: actual.cupoDisponible,
        proximoPago: actual.proximoPago,
        diasParaPago: actual.diasParaPago,
        estaVinculada: true,
        fechaVinculacion: DateTime.utc(2026, 11, 16, 12),
      );
    }
  }

  @override
  Future<ResultadoSincronizacion> sincronizar(String tarjetaId) async {
    if (fallo != null) throw fallo!;
    sincronizaciones++;
    return const ResultadoSincronizacion(
      nuevos: 2,
      anterioresIgnorados: 1,
      yaRegistrados: 0,
    );
  }
}

const _credito = DatosTarjeta(
  alias: 'Visa Falabella',
  banco: 'Banco Falabella',
  esCredito: true,
  ultimos4: '4321',
  color: 'verde',
  cupo: 1000000,
  diaPago: 20,
);

void main() {
  group('validar', () {
    test('acepta una tarjeta de crédito completa', () {
      expect(TarjetasControlador.validar(_credito), isNull);
    });

    test('rechaza números que no son exactamente 4 dígitos', () {
      for (final malo in ['123', '12345', 'abcd', '1234 5678 9012 3456', '']) {
        const base = _credito;
        final d = DatosTarjeta(
          alias: base.alias,
          banco: base.banco,
          esCredito: true,
          ultimos4: malo,
          color: base.color,
        );
        expect(TarjetasControlador.validar(d), isNotNull, reason: malo);
      }
    });

    test('pide nombre y banco', () {
      const sinAlias = DatosTarjeta(
          alias: ' ', banco: 'B', esCredito: false, ultimos4: '1234', color: 'azul');
      const sinBanco = DatosTarjeta(
          alias: 'A', banco: '', esCredito: false, ultimos4: '1234', color: 'azul');
      expect(TarjetasControlador.validar(sinAlias), isNotNull);
      expect(TarjetasControlador.validar(sinBanco), isNotNull);
    });

    test('día de pago y cupo fuera de rango', () {
      const diaMalo = DatosTarjeta(
          alias: 'A', banco: 'B', esCredito: true, ultimos4: '1234', color: 'azul', diaPago: 32);
      const cupoMalo = DatosTarjeta(
          alias: 'A', banco: 'B', esCredito: true, ultimos4: '1234', color: 'azul', cupo: 0);
      expect(TarjetasControlador.validar(diaMalo), isNotNull);
      expect(TarjetasControlador.validar(cupoMalo), isNotNull);
    });
  });

  group('DatosTarjeta.toJson', () {
    test('crédito envía cupo y día de pago', () {
      final j = _credito.toJson();
      expect(j['tipo'], 'credito');
      expect(j['cupo'], 1000000);
      expect(j['dia_pago'], 20);
      expect(j['ultimos4'], '4321');
    });

    test('débito no envía cupo ni día de pago aunque vengan llenos', () {
      const d = DatosTarjeta(
        alias: 'RUT',
        banco: 'BancoEstado',
        esCredito: false,
        ultimos4: '0099',
        color: 'azul',
        cupo: 5000,
        diaPago: 5,
      );
      final j = d.toJson();
      expect(j.containsKey('cupo'), isFalse);
      expect(j.containsKey('dia_pago'), isFalse);
      expect(j['tipo'], 'debito');
    });

    test('no existe ningún campo para número completo ni clave', () {
      final claves = _credito.toJson().keys;
      expect(claves, isNot(contains('numero')));
      expect(claves, isNot(contains('cvv')));
    });
  });

  group('controlador', () {
    test('crear con datos inválidos no llama al servidor y deja el error', () async {
      final repo = _RepoFalso();
      final c = TarjetasControlador(repo);
      const malo = DatosTarjeta(
          alias: 'A', banco: 'B', esCredito: true, ultimos4: '12', color: 'azul');
      expect(await c.crear(malo), isFalse);
      expect(c.error, isNotNull);
      expect(repo.ultimoEnviado, isNull);
    });

    test('crear guarda, recarga la lista y recorta los espacios', () async {
      final repo = _RepoFalso();
      final c = TarjetasControlador(repo);
      const d = DatosTarjeta(
        alias: '  Visa  ',
        banco: ' Banco ',
        esCredito: true,
        ultimos4: '4321',
        color: 'rojo',
        cupo: 500000,
        diaPago: 10,
      );
      expect(await c.crear(d), isTrue);
      expect(c.tarjetas, hasLength(1));
      expect(c.tarjetas.first.alias, 'Visa');
      expect(c.ocupado, isFalse);
      expect(c.error, isNull);
    });

    test('un error del servidor se muestra y no rompe', () async {
      final repo = _RepoFalso()..fallo = const ErrorApi(422, 'Puedes guardar hasta 10 tarjetas');
      final c = TarjetasControlador(repo);
      expect(await c.crear(_credito), isFalse);
      expect(c.error, 'Puedes guardar hasta 10 tarjetas');
      expect(c.ocupado, isFalse);
    });

    test('abrir y eliminar actualizan el estado', () async {
      final repo = _RepoFalso();
      final c = TarjetasControlador(repo);
      await c.crear(_credito);
      final id = c.tarjetas.first.id;
      expect(await c.abrir(id), isTrue);
      expect(c.abierta?.id, id);
      expect(await c.eliminar(id), isTrue);
      expect(c.abierta, isNull);
      expect(c.tarjetas, isEmpty);
    });

    test('cargar con la red caída deja el error y termina de cargar', () async {
      final repo = _RepoFalso()..fallo = const ErrorApi(null, 'Sin conexión');
      final c = TarjetasControlador(repo);
      await c.cargar();
      expect(c.error, 'Sin conexión');
      expect(c.cargando, isFalse);
    });

    test('llegoAlMaximo con 10 tarjetas', () async {
      final repo = _RepoFalso();
      final c = TarjetasControlador(repo);
      for (var i = 0; i < 10; i++) {
        await c.crear(_credito);
      }
      expect(c.llegoAlMaximo, isTrue);
    });

    test('vincularFintoc y sincronizar actualizan estado y aviso', () async {
      final repo = _RepoFalso();
      final c = TarjetasControlador(repo);
      await c.crear(_credito);
      final id = c.tarjetas.first.id;
      expect(await c.vincularFintoc(id, 'exch_123'), isTrue);
      expect(repo.ultimoExchange, 'exch_123');
      expect(c.tarjetas.first.estaVinculada, isTrue);
      expect(c.tarjetas.first.textoVinculacion, contains('Vinculada vía Open Banking'));
      final res = await c.sincronizar(id);
      expect(res?.nuevos, 2);
      expect(repo.sincronizaciones, 2);
      expect(c.aviso, contains('2 movimiento(s)'));
    });

    test('prepararVinculacionFintoc y cancelarVinculacionFintoc cierran el estado de carga', () async {
      final repo = _RepoFalso();
      final c = TarjetasControlador(repo);
      final intencion = await c.prepararVinculacionFintoc();
      expect(c.ocupado, isTrue);
      expect(intencion?.widgetToken, 'li_test_sec_123');
      c.cancelarVinculacionFintoc();
      expect(c.ocupado, isFalse);
      expect(c.cargando, isFalse);
    });

    test('reportarError limpia ocupado y registra el mensaje', () async {
      final repo = _RepoFalso();
      final c = TarjetasControlador(repo);
      await c.prepararVinculacionFintoc();
      expect(c.ocupado, isTrue);
      c.reportarError('Error de apertura');
      expect(c.ocupado, isFalse);
      expect(c.error, 'Error de apertura');
    });
  });

  group('Tarjeta', () {
    test('fromJson de una tarjeta de crédito con gastos', () {
      final t = Tarjeta.fromJson({
        'id': 'a',
        'alias': 'Visa',
        'banco': 'Banco',
        'tipo': 'credito',
        'ultimos4': '1234',
        'color': 'azul',
        'cupo': 1000000,
        'dia_pago': 20,
        'gastado_mes': 60000,
        'por_pagar': 160000,
        'cupo_disponible': 840000,
        'proximo_pago': '2026-11-20',
        'dias_para_pago': 6,
        'gastos': [
          {
            'id': 'g',
            'monto': 60000,
            'categoria': 'necesidades',
            'descripcion': 'Super',
            'fecha': '2026-11-03',
          }
        ],
      });
      expect(t.esCredito, isTrue);
      expect(t.cupoDisponible, 840000);
      expect(t.gastos.single.monto, 60000);
      expect(t.textoDiasParaPago, 'En 6 días');
      expect(t.usoDelCupo, closeTo(0.16, 0.0001));
    });

    test('débito: sin cupo ni pago', () {
      final t = Tarjeta.fromJson({
        'id': 'a',
        'alias': 'RUT',
        'banco': 'BancoEstado',
        'tipo': 'debito',
        'ultimos4': '0099',
        'color': 'azul',
        'cupo': null,
        'dia_pago': null,
        'gastado_mes': 1000,
        'por_pagar': null,
        'cupo_disponible': null,
        'proximo_pago': null,
        'dias_para_pago': null,
      });
      expect(t.esCredito, isFalse);
      expect(t.textoDiasParaPago, isNull);
      expect(t.usoDelCupo, 0);
    });

    test('textos de días para el pago', () {
      Tarjeta con(int d) => Tarjeta(
            id: 'a',
            alias: 'a',
            banco: 'b',
            esCredito: true,
            ultimos4: '1234',
            color: 'azul',
            cupo: null,
            diaPago: 1,
            gastadoMes: 0,
            porPagar: 0,
            cupoDisponible: null,
            proximoPago: '2026-11-20',
            diasParaPago: d,
          );
      expect(con(0).textoDiasParaPago, 'Hoy');
      expect(con(1).textoDiasParaPago, 'Mañana');
      expect(con(9).textoDiasParaPago, 'En 9 días');
    });

    test('cupo disponible negativo no pasa del 100 % de uso', () {
      final t = Tarjeta.fromJson({
        'id': 'a',
        'alias': 'a',
        'banco': 'b',
        'tipo': 'credito',
        'ultimos4': '1234',
        'color': 'azul',
        'cupo': 100000,
        'dia_pago': 5,
        'gastado_mes': 150000,
        'por_pagar': 150000,
        'cupo_disponible': -50000,
        'proximo_pago': '2026-12-05',
        'dias_para_pago': 21,
      });
      expect(t.usoDelCupo, 1.0);
    });
  });
}

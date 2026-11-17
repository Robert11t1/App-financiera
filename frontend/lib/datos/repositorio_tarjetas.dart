import '../dominio/modelos.dart';
import '../dominio/tarjeta.dart';
import 'cliente_api.dart';

/// Datos de intención de conexión (`Link Intent`) devueltos por el backend para el widget Fintoc.
class IntencionFintoc {
  const IntencionFintoc({required this.widgetToken, this.publicKey});

  final String widgetToken;
  final String? publicKey;

  factory IntencionFintoc.fromJson(Map<String, dynamic> j) => IntencionFintoc(
        widgetToken: (j['widget_token'] as String? ?? '').trim(),
        publicKey: (j['public_key'] as String?)?.trim(),
      );
}

/// Tarjetero. La app no guarda números completos ni mueve dinero: solo anota.
abstract class RepositorioTarjetas {
  Future<List<Tarjeta>> listar();
  Future<Tarjeta> crear(DatosTarjeta datos);
  Future<Tarjeta> detalle(String tarjetaId);
  Future<void> eliminar(String tarjetaId);
  Future<IntencionFintoc?> crearIntencionFintoc();
  Future<void> vincularFintoc(String tarjetaId, String exchangeToken);
  Future<ResultadoSincronizacion> sincronizar(String tarjetaId);
}

/// Lo que la persona escribe al agregar una tarjeta.
class DatosTarjeta {
  const DatosTarjeta({
    required this.alias,
    required this.banco,
    required this.esCredito,
    required this.ultimos4,
    required this.color,
    this.cupo,
    this.diaPago,
  });

  final String alias;
  final String banco;
  final bool esCredito;
  final String ultimos4;
  final String color;
  final int? cupo;
  final int? diaPago;

  Map<String, dynamic> toJson() => {
        'alias': alias,
        'banco': banco,
        'tipo': esCredito ? 'credito' : 'debito',
        'ultimos4': ultimos4,
        'color': color,
        if (esCredito && cupo != null) 'cupo': cupo,
        if (esCredito && diaPago != null) 'dia_pago': diaPago,
      };
}

class RepositorioTarjetasApi implements RepositorioTarjetas {
  RepositorioTarjetasApi(this._api);

  final ClienteApi _api;

  String _ruta(String id) => '/tarjetas/${Uri.encodeComponent(id)}';

  Tarjeta _tarjeta(dynamic d) => Tarjeta.fromJson(d as Map<String, dynamic>);

  @override
  Future<List<Tarjeta>> listar() async =>
      ((await _api.get('/tarjetas')) as List<dynamic>).map(_tarjeta).toList();

  @override
  Future<Tarjeta> crear(DatosTarjeta datos) async =>
      _tarjeta(await _api.post('/tarjetas', cuerpo: datos.toJson()));

  @override
  Future<Tarjeta> detalle(String tarjetaId) async => _tarjeta(await _api.get(_ruta(tarjetaId)));

  @override
  Future<void> eliminar(String tarjetaId) async {
    await _api.delete(_ruta(tarjetaId));
  }

  @override
  Future<IntencionFintoc?> crearIntencionFintoc() async {
    final d = await _api.post('/tarjetas/intencion-fintoc')
        as Map<String, dynamic>;
    final intencion = IntencionFintoc.fromJson(d);
    return intencion.widgetToken.isEmpty ? null : intencion;
  }

  @override
  Future<void> vincularFintoc(String tarjetaId, String exchangeToken) async {
    await _api.post(
      '${_ruta(tarjetaId)}/vincular-fintoc',
      cuerpo: {'exchange_token': exchangeToken.trim()},
    );
  }

  @override
  Future<ResultadoSincronizacion> sincronizar(String tarjetaId) async {
    final d = await _api.post('${_ruta(tarjetaId)}/sincronizar')
        as Map<String, dynamic>;
    return ResultadoSincronizacion.fromJson(d);
  }
}

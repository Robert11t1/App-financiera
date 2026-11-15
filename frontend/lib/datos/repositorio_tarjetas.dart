import '../dominio/tarjeta.dart';
import 'cliente_api.dart';

/// Tarjetero. La app no guarda números completos ni mueve dinero: solo anota.
abstract class RepositorioTarjetas {
  Future<List<Tarjeta>> listar();
  Future<Tarjeta> crear(DatosTarjeta datos);
  Future<Tarjeta> detalle(String tarjetaId);
  Future<void> eliminar(String tarjetaId);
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
}

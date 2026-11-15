import '../nucleo/formato.dart';
import 'modelos.dart';

/// Qué tan comprometido está el plazo de una meta según el ritmo de aportes.
enum NivelAvisoMeta { vencida, atencion, riesgo }

/// Aviso sobre una meta concreta. Se calcula solo con los aportes y el plazo de la meta:
/// el saldo del mes o un ingreso reciente NO influyen.
class AvisoMeta {
  const AvisoMeta({
    required this.meta,
    required this.nivel,
    required this.mensaje,
    required this.diasRestantes,
  });

  final MetaAhorro meta;
  final NivelAvisoMeta nivel;
  final String mensaje;
  final int diasRestantes;

  String get titulo => switch (nivel) {
        NivelAvisoMeta.riesgo => 'Meta en riesgo',
        NivelAvisoMeta.atencion => 'Tu meta va con ritmo lento',
        NivelAvisoMeta.vencida => 'Plazo vencido',
      };
}

/// Los avisos solo empiezan cuando faltan 60 días o menos.
const int diasInicioAviso = 60;

/// Ventana, en días, con la que se mide el ritmo real de aportes.
const int diasVentanaRitmo = 30;

DateTime? _soloFecha(String? iso) {
  if (iso == null) return null;
  final p = iso.split('-');
  if (p.length < 3) return null;
  final a = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  final d = int.tryParse(p[2].split('T').first);
  if (a == null || m == null || d == null) return null;
  return DateTime.utc(a, m, d);
}

/// Evalúa una meta. Devuelve null cuando no hay nada que avisar.
///
/// Regla:
/// - Sin fecha límite, cumplida o con más de 60 días de plazo: sin aviso.
/// - Ritmo real = lo aportado a esa meta en los últimos 30 días.
/// - Proyección = lo que se juntaría hasta el plazo si se mantiene ese ritmo.
/// - Cobertura = proyección / lo que falta.
///   - Cobertura >= 1: va en camino, sin aviso.
///   - Con más de 30 días: solo avisa (atención) si la cobertura es menor a 50 %.
///   - Con 30 días o menos: atención si la cobertura es menor a 100 %;
///     riesgo si es menor a 50 % o si quedan 7 días o menos.
AvisoMeta? evaluarAvisoMeta(MetaAhorro meta, DateTime hoy) {
  final limite = _soloFecha(meta.fechaLimite);
  if (limite == null) return null;
  if (meta.cumplida || meta.ahorrado >= meta.montoObjetivo) return null;

  final hoyDia = DateTime.utc(hoy.year, hoy.month, hoy.day);
  final dias = limite.difference(hoyDia).inDays;
  final faltante = meta.montoObjetivo - meta.ahorrado;
  final fechaTexto = fechaCorta(meta.fechaLimite!.split('T').first);

  if (dias < 0) {
    return AvisoMeta(
      meta: meta,
      nivel: NivelAvisoMeta.vencida,
      diasRestantes: dias,
      mensaje: 'El plazo de "${meta.nombre}" venció el $fechaTexto y aún faltan '
          '${clp(faltante)}. Puedes seguir aportando o crear una meta con otra fecha.',
    );
  }
  if (dias > diasInicioAviso) return null;

  // Si hay ahorro pero no llegó el historial de aportes, no se puede medir el ritmo.
  if (meta.aportes.isEmpty && meta.ahorrado > 0) return null;

  final desde = hoyDia.subtract(const Duration(days: diasVentanaRitmo));
  var aportado = 0;
  for (final a in meta.aportes) {
    final f = _soloFecha(a.fecha);
    if (f != null && !f.isBefore(desde) && !f.isAfter(hoyDia)) aportado += a.monto;
  }

  final proyeccion = aportado * dias / diasVentanaRitmo;
  final cobertura = proyeccion / faltante;
  if (cobertura >= 1) return null;

  final NivelAvisoMeta nivel;
  if (dias > 30) {
    if (cobertura >= 0.5) return null;
    nivel = NivelAvisoMeta.atencion;
  } else if (cobertura < 0.5 || dias <= 7) {
    nivel = NivelAvisoMeta.riesgo;
  } else {
    nivel = NivelAvisoMeta.atencion;
  }

  final tiempo = dias == 0
      ? 'el plazo vence hoy'
      : (dias == 1 ? 'queda 1 día' : 'quedan $dias días');
  final ritmo = aportado == 0
      ? 'No registras aportes en los últimos $diasVentanaRitmo días.'
      : 'En los últimos $diasVentanaRitmo días aportaste ${clp(aportado)}.';
  final necesidad = dias <= 30
      ? 'Para llegar necesitarías aportar ${clp(faltante)} antes del $fechaTexto.'
      : 'Para llegar necesitarías aportar unos ${clp((faltante * diasVentanaRitmo / dias).ceil())} al mes.';

  return AvisoMeta(
    meta: meta,
    nivel: nivel,
    diasRestantes: dias,
    mensaje: 'En "${meta.nombre}" faltan ${clp(faltante)} y $tiempo. $ritmo $necesidad',
  );
}

/// El aviso más importante entre varias metas: primero riesgo, luego atención,
/// y las vencidas solo si no hay otra cosa. A igual nivel, la de plazo más cercano.
AvisoMeta? avisoMasUrgente(Iterable<MetaAhorro> metas, DateTime hoy) {
  AvisoMeta? mejor;
  int peso(NivelAvisoMeta n) => switch (n) {
        NivelAvisoMeta.riesgo => 3,
        NivelAvisoMeta.atencion => 2,
        NivelAvisoMeta.vencida => 1,
      };
  for (final m in metas) {
    final a = evaluarAvisoMeta(m, hoy);
    if (a == null) continue;
    if (mejor == null ||
        peso(a.nivel) > peso(mejor.nivel) ||
        (peso(a.nivel) == peso(mejor.nivel) && a.diasRestantes.abs() < mejor.diasRestantes.abs())) {
      mejor = a;
    }
  }
  return mejor;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../dominio/modelos.dart';
import '../../dominio/ritmo_meta.dart';
import '../../nucleo/formato.dart';
import '../../nucleo/tema.dart';

/// Aviso sobre el plazo de una meta: depende del ritmo de aportes y de los días que quedan,
/// no del saldo del mes.
class AvisoRitmoMeta extends StatelessWidget {
  const AvisoRitmoMeta({super.key, required this.aviso});

  final AvisoMeta aviso;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final color = switch (aviso.nivel) {
      NivelAvisoMeta.riesgo => Colores.error,
      NivelAvisoMeta.atencion => Colores.estabilidad,
      NivelAvisoMeta.vencida => tema.colorScheme.onSurfaceVariant,
    };
    final icono = aviso.nivel == NivelAvisoMeta.vencida
        ? Icons.event_busy_rounded
        : Icons.warning_amber_rounded;
    return Semantics(
      liveRegion: true,
      label: '${aviso.titulo}. ${aviso.mensaje}',
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icono, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    aviso.titulo,
                    style: tema.textTheme.bodySmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    aviso.mensaje,
                    style: tema.textTheme.bodySmall?.copyWith(color: color),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Gráfico de medio círculo hueco (semicírculo tipo velocímetro/progreso) para la vista Mensual simple.
/// - Ingresos: Verde (arco exterior representando el 100 % de ingresos del mes).
/// - Gastos: Naranja (arco interior mostrando los gastos acumulados).
/// - Línea límite de meta: Rojo.
/// - Etiquetas centrales de arriba hacia abajo: Ingresos (verde), Gastos (naranja) y Meta (rojo/neutro).
class GraficoSemicirculo extends StatelessWidget {
  const GraficoSemicirculo({
    super.key,
    required this.mes,
    required this.maximo,
    this.limiteMeta,
  });

  final MesTendencia mes;
  final int maximo;
  final int? limiteMeta;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final bool tieneMeta = limiteMeta != null && limiteMeta! > 0;
    final int baseEscala = math.max(
      mes.ingresos,
      math.max(mes.gastos, tieneMeta ? limiteMeta! : 0),
    );

    // Arco exterior: representa el 100 % de los ingresos del mes cuando existen ingresos.
    final double fracIngresos = mes.ingresos > 0 ? 1.0 : 0.0;

    // Arco interior: proporción de gastos acumulados respecto a los ingresos del mes (o escala base).
    final double fracGastos = mes.ingresos > 0
        ? (mes.gastos / mes.ingresos).clamp(0.0, 1.0)
        : (mes.gastos > 0 ? 1.0 : 0.0);

    // Marca roja del límite de meta respecto al total del mes.
    final double? fracMeta = (tieneMeta && baseEscala > 0)
        ? (mes.ingresos > 0
            ? (limiteMeta! / math.max(mes.ingresos, limiteMeta!)).clamp(0.0, 1.0)
            : (limiteMeta! / baseEscala).clamp(0.0, 1.0))
        : null;

    return Semantics(
      label:
          'Gráfico semicircular de ${mes.etiqueta}: ingresos ${clp(mes.ingresos)}, gastos ${clp(mes.gastos)}'
          '${tieneMeta ? ', meta ${clp(limiteMeta!)}' : ''}',
      child: ExcludeSemantics(
        child: Column(
          children: [
            SizedBox(
              height: 160,
              width: 260,
              child: CustomPaint(
                painter: _PintorSemicirculo(
                  fraccionIngresos: fracIngresos,
                  fraccionGastos: fracGastos,
                  fraccionMeta: fracMeta,
                  colorFondo: tema.colorScheme.surfaceContainerHighest,
                  colorIngresos: Colores.inversion,
                  colorGastos: Colores.estabilidad,
                  colorMeta: Colores.error,
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Ingresos: ${clp(mes.ingresos)}',
                          style: tema.textTheme.bodyMedium?.copyWith(
                            color: Colores.inversion,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Gastos: ${clp(mes.gastos)}',
                          style: tema.textTheme.bodyMedium?.copyWith(
                            color: Colores.estabilidad,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tieneMeta
                              ? 'Meta: ${clp(limiteMeta!)}'
                              : 'Meta: Sin definir',
                          style: tema.textTheme.labelMedium?.copyWith(
                            color: tieneMeta
                                ? Colores.error
                                : tema.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                const _Leyenda(Colores.inversion, 'Ingresos'),
                const _Leyenda(Colores.estabilidad, 'Gastos'),
                if (tieneMeta)
                  _LeyendaLineaRoja('Límite de meta (${clp(limiteMeta!)})'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PintorSemicirculo extends CustomPainter {
  _PintorSemicirculo({
    required this.fraccionIngresos,
    required this.fraccionGastos,
    required this.fraccionMeta,
    required this.colorFondo,
    required this.colorIngresos,
    required this.colorGastos,
    required this.colorMeta,
  });

  final double fraccionIngresos;
  final double fraccionGastos;
  final double? fraccionMeta;
  final Color colorFondo;
  final Color colorIngresos;
  final Color colorGastos;
  final Color colorMeta;

  @override
  void paint(Canvas canvas, Size size) {
    const double grosor = 16.0;
    const double separacion = 20.0;
    final Offset centro = Offset(size.width / 2, size.height - 14);
    final double radioExterior =
        math.min(size.width / 2 - grosor, size.height - 26);
    final double radioInterior = radioExterior - separacion;

    final Paint trazoFondo = Paint()
      ..color = colorFondo
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor
      ..strokeCap = StrokeCap.round;

    final Rect rectExterior =
        Rect.fromCircle(center: centro, radius: radioExterior);
    final Rect rectInterior =
        Rect.fromCircle(center: centro, radius: radioInterior);

    // Pistas huecas de medio círculo (de pi a 2*pi).
    canvas.drawArc(rectExterior, math.pi, math.pi, false, trazoFondo);
    canvas.drawArc(
      rectInterior,
      math.pi,
      math.pi,
      false,
      trazoFondo..strokeWidth = grosor - 3,
    );

    // Arco exterior: Ingresos (Verde).
    if (fraccionIngresos > 0) {
      final Paint trazoIngresos = Paint()
        ..color = colorIngresos
        ..style = PaintingStyle.stroke
        ..strokeWidth = grosor
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        rectExterior,
        math.pi,
        math.pi * fraccionIngresos.clamp(0.02, 1.0),
        false,
        trazoIngresos,
      );
    }

    // Arco interior: Gastos (Naranja).
    if (fraccionGastos > 0) {
      final Paint trazoGastos = Paint()
        ..color = colorGastos
        ..style = PaintingStyle.stroke
        ..strokeWidth = grosor - 3
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        rectInterior,
        math.pi,
        math.pi * fraccionGastos.clamp(0.02, 1.0),
        false,
        trazoGastos,
      );
    }

    // Línea límite de meta (Rojo).
    if (fraccionMeta != null) {
      final double angulo = math.pi + math.pi * fraccionMeta!.clamp(0.0, 1.0);
      final double rInternoMarca = radioInterior - 12;
      final double rExternoMarca = radioExterior + 12;
      final Offset pInicio = Offset(
        centro.dx + rInternoMarca * math.cos(angulo),
        centro.dy + rInternoMarca * math.sin(angulo),
      );
      final Offset pFin = Offset(
        centro.dx + rExternoMarca * math.cos(angulo),
        centro.dy + rExternoMarca * math.sin(angulo),
      );

      final Paint pinturaMeta = Paint()
        ..color = colorMeta
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(pInicio, pFin, pinturaMeta);

      final Paint puntoMeta = Paint()
        ..color = colorMeta
        ..style = PaintingStyle.fill;
      canvas.drawCircle(pFin, 4.5, puntoMeta);
    }
  }

  @override
  bool shouldRepaint(covariant _PintorSemicirculo oldDelegate) {
    return oldDelegate.fraccionIngresos != fraccionIngresos ||
        oldDelegate.fraccionGastos != fraccionGastos ||
        oldDelegate.fraccionMeta != fraccionMeta ||
        oldDelegate.colorGastos != colorGastos;
  }
}

/// Componente minimalista en una sola fila vinculado a la fecha objetivo de la meta,
/// ubicado encima de las barras del gráfico de Filtro Mensual (1 a 6 meses).
class SelectorCalendarioMeta extends StatelessWidget {
  const SelectorCalendarioMeta({
    super.key,
    required this.meses,
    required this.mesSeleccionado,
    required this.alSeleccionarMes,
    this.metaActiva,
    this.fechaLimiteMeta,
    this.metas = const [],
  });

  final List<MesTendencia> meses;
  final MesTendencia? mesSeleccionado;
  final ValueChanged<String?> alSeleccionarMes;
  final MetaAhorro? metaActiva;
  final DateTime? fechaLimiteMeta;
  final List<MetaAhorro> metas;

  DateTime _fechaObjetivoParaMes(MesTendencia seleccionado) {
    for (final m in metas) {
      final iso = m.fechaLimite;
      if (iso != null && iso.startsWith('${seleccionado.mes}-')) {
        final parsed = DateTime.tryParse(iso);
        if (parsed != null) return parsed;
      }
    }
    if (seleccionado.tieneMeta) {
      if (fechaLimiteMeta != null) {
        final mesFechaLimite =
            '${fechaLimiteMeta!.year.toString().padLeft(4, '0')}-${fechaLimiteMeta!.month.toString().padLeft(2, '0')}';
        if (mesFechaLimite == seleccionado.mes) {
          return fechaLimiteMeta!;
        }
      }
      final partes = seleccionado.mes.split('-');
      final anio = partes.length == 2 ? int.tryParse(partes[0]) : null;
      final mesNum = partes.length == 2 ? int.tryParse(partes[1]) : null;
      if (anio != null && mesNum != null && mesNum >= 1 && mesNum <= 12) {
        return DateTime(anio, mesNum + 1, 0);
      }
    }
    if (fechaLimiteMeta != null) return fechaLimiteMeta!;
    final ahora = DateTime.now();
    return DateTime(ahora.year, ahora.month + 1, 0);
  }

  @override
  Widget build(BuildContext context) {
    if (meses.isEmpty) return const SizedBox.shrink();
    final tema = Theme.of(context);
    final seleccionado = mesSeleccionado ?? meses.last;
    final fechaMeta = _fechaObjetivoParaMes(seleccionado);
    final isoFecha =
        '${fechaMeta.year.toString().padLeft(4, '0')}-${fechaMeta.month.toString().padLeft(2, '0')}-${fechaMeta.day.toString().padLeft(2, '0')}';
    final textoDiasSeleccionado = seleccionado.textoDiasParaMeta(fechaMeta);
    final etiquetaMetaMes = seleccionado.tieneMeta
        ? ' (${clp(seleccionado.metaObjetivo!)})'
        : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tema.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tema.colorScheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(
            Icons.calendar_month_outlined,
            size: 18,
            color: tema.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Objetivo ${fechaCorta(isoFecha)}$etiquetaMetaMes · ${seleccionado.etiquetaCompleta}: $textoDiasSeleccionado',
              style: tema.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: seleccionado.mes,
              isDense: true,
              style: tema.textTheme.labelMedium?.copyWith(
                color: tema.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
              items: [
                for (final m in meses)
                  DropdownMenuItem<String>(
                    value: m.mes,
                    child: Text(m.etiquetaCompleta),
                  ),
              ],
              onChanged: alSeleccionarMes,
            ),
          ),
        ],
      ),
    );
  }
}

/// Barras de ingresos y gastos por mes o año. Incluye la marca roja de límite de meta
/// individual por mes (ajustando la escala proporcionalmente).
class GraficoTendencia extends StatelessWidget {
  const GraficoTendencia({
    super.key,
    required this.meses,
    required this.maximo,
    this.limiteMeta,
    this.fechaLimiteMeta,
    this.mostrarDiasMeta = false,
  });

  final List<MesTendencia> meses;
  final int maximo;
  final int? limiteMeta;
  final DateTime? fechaLimiteMeta;
  final bool mostrarDiasMeta;

  static const double _alto = 140;

  int? _metaDeMes(MesTendencia m, bool tieneMetasPorMes) {
    if (m.metaObjetivo != null) {
      return m.metaObjetivo! > 0 ? m.metaObjetivo : null;
    }
    if (!tieneMetasPorMes &&
        limiteMeta != null &&
        limiteMeta! > 0 &&
        fechaLimiteMeta != null) {
      final mesObjetivo =
          '${fechaLimiteMeta!.year.toString().padLeft(4, '0')}-${fechaLimiteMeta!.month.toString().padLeft(2, '0')}';
      if (m.mes == mesObjetivo) {
        return limiteMeta;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final bool tieneMetasPorMes = meses.any((m) => m.metaObjetivo != null);

    int maximoEscala = maximo;
    bool tieneAlgunaMeta = false;
    for (final m in meses) {
      final metaMes = _metaDeMes(m, tieneMetasPorMes);
      if (metaMes != null && metaMes > 0) {
        tieneAlgunaMeta = true;
        if (metaMes > maximoEscala) {
          maximoEscala = metaMes;
        }
      }
    }

    final resumen = meses.map((m) {
      final metaMes = _metaDeMes(m, tieneMetasPorMes);
      final sufijoMeta =
          (metaMes != null && metaMes > 0) ? ', meta ${clp(metaMes)}' : '';
      return '${m.etiqueta}: ingresos ${clp(m.ingresos)}, gastos ${clp(m.gastos)}$sufijoMeta';
    }).join('; ');

    return Semantics(
      label: 'Gráfico de ingresos y gastos por periodo. $resumen',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: _alto + 28,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final m in meses)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final int? metaMes =
                              _metaDeMes(m, tieneMetasPorMes);
                          final bool mostrarMetaMes = metaMes != null &&
                              metaMes > 0 &&
                              maximoEscala > 0;
                          final double fraccionMeta = mostrarMetaMes
                              ? (metaMes / maximoEscala).clamp(0.0, 1.0)
                              : 0.0;
                          final double posicionLineaRoja = (_alto * fraccionMeta)
                              .clamp(2.0, _alto - 2.0);

                          return Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              SizedBox(
                                height: _alto,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.bottomCenter,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        _Barra(
                                          m.ingresos,
                                          maximoEscala,
                                          Colores.inversion,
                                        ),
                                        const SizedBox(width: 3),
                                        _Barra(
                                          m.gastos,
                                          maximoEscala,
                                          Colores.estabilidad,
                                        ),
                                      ],
                                    ),
                                    if (mostrarMetaMes)
                                      Positioned(
                                        left: 4,
                                        right: 4,
                                        bottom: posicionLineaRoja,
                                        child: Tooltip(
                                          message:
                                              'Meta ${m.etiquetaCompleta}: ${clp(metaMes)}',
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 1,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colores.error,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(
                                                    clp(metaMes),
                                                    style: tema
                                                        .textTheme.labelSmall
                                                        ?.copyWith(
                                                      color: Colors.white,
                                                      fontSize: 8.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 1),
                                              Container(
                                                height: 2.5,
                                                decoration: BoxDecoration(
                                                  color: Colores.error,
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                m.etiqueta,
                                style: tema.textTheme.labelSmall,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                const _Leyenda(Colores.inversion, 'Ingresos'),
                const _Leyenda(Colores.estabilidad, 'Gastos'),
                if (tieneAlgunaMeta)
                  const _LeyendaLineaRoja('Límite de meta mensual'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra(this.valor, this.maximo, this.color);

  final int valor;
  final int maximo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final fraccion = maximo <= 0 ? 0.0 : (valor / maximo).clamp(0.0, 1.0);
    // Un valor pequeño pero mayor que cero se sigue viendo (mínimo 3 px).
    final double alto = valor > 0
        ? (GraficoTendencia._alto * fraccion)
            .clamp(3.0, GraficoTendencia._alto)
            .toDouble()
        : 0.0;
    return Container(
      width: 14,
      height: alto,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
      ),
    );
  }
}

class _Leyenda extends StatelessWidget {
  const _Leyenda(this.color, this.texto);

  final Color color;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(texto, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _LeyendaLineaRoja extends StatelessWidget {
  const _LeyendaLineaRoja(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 3,
          decoration: BoxDecoration(
            color: Colores.error,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          texto,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Colores.error,
                fontWeight: FontWeight.w600,
              ),
        ),
      ],
    );
  }
}

/// Barras horizontales: en qué categorías se fue el gasto del periodo.
class GraficoCategorias extends StatelessWidget {
  const GraficoCategorias({super.key, required this.gastos});

  final List<MapEntry<Categoria, int>> gastos;

  @override
  Widget build(BuildContext context) {
    final total = gastos.fold<int>(0, (s, e) => s + e.value);
    if (total == 0) return const Text('Aún no registras gastos en este periodo.');
    return Column(
      children: [
        for (final e in gastos)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Semantics(
              label:
                  '${e.key.etiqueta}: ${clp(e.value)}, ${e.value * 100 ~/ total} por ciento del gasto',
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(e.key.etiqueta)),
                        Text('${clp(e.value)} · ${e.value * 100 ~/ total} %'),
                      ],
                    ),
                    const SizedBox(height: 3),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: e.value / total,
                        minHeight: 8,
                        color: colorCategoria(e.key),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

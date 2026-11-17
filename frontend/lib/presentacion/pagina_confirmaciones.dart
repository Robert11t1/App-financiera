import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dominio/modelos.dart';
import '../estado/finanzas_controlador.dart';
import '../nucleo/formato.dart';
import '../nucleo/tema.dart';
import 'hoja_gasto.dart';
import 'hoja_ingreso.dart';
import 'widgets/aviso_error.dart';
import 'widgets/contenido_centrado.dart';

/// Pestaña Confirmar:
/// 1) Movimientos bancarios detectados vía Open Banking que esperan descripción (ingreso)
///    o categoría en 1 toque (gasto).
/// 2) Propuestas de reparto 25 % (inversión) y 15 % (estabilidad) de los ingresos confirmados.
class PaginaConfirmaciones extends StatelessWidget {
  const PaginaConfirmaciones({super.key});

  void _abrirClasificacion(BuildContext context, MovimientoPendiente m) {
    final f = context.read<FinanzasControlador>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ChangeNotifierProvider<FinanzasControlador>.value(
        value: f,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: m.esIngreso
              ? HojaIngreso(
                  pendiente: m,
                  alVerConfirmaciones: () => Navigator.of(ctx).pop(),
                )
              : HojaGasto(pendiente: m),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = context.watch<FinanzasControlador>();
    final tema = Theme.of(context);
    final sinPendientes =
        f.movimientosPendientes.isEmpty && f.pendientes.isEmpty;
    return RefreshIndicator(
      onRefresh: f.cargar,
      child: ContenidoCentrado(
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Text('Por confirmar',
                style: tema.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text(
                'El dinero nunca pasa por la app: revisa tus movimientos bancarios detectados '
                'y decide si apartas el reparto de inversión y estabilidad.'),
            const SizedBox(height: 12),
            if (f.error != null) AvisoError(f.error!),
            if (sinPendientes)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(
                    child: Text('No tienes movimientos ni confirmaciones pendientes.')),
              ),
            if (f.movimientosPendientes.isNotEmpty) ...[
              Text('Movimientos bancarios detectados',
                  style: tema.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              for (final m in f.movimientosPendientes)
                _TarjetaMovimientoPendiente(
                  movimiento: m,
                  ocupado: f.ocupado,
                  alTocar: () => _abrirClasificacion(context, m),
                  alDescartar: () => f.descartarPendiente(m),
                ),
              const SizedBox(height: 16),
            ],
            if (f.pendientes.isNotEmpty) ...[
              Text('Apartado de reparto (50/25/15/10)',
                  style: tema.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              for (final c in f.pendientes)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 22,
                              decoration: BoxDecoration(
                                color: colorCategoria(c.categoria),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                  '${c.categoria.etiqueta} (${c.categoria.porcentaje} %)',
                                  style: tema.textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                            ),
                            Text(clp(c.monto),
                                style: tema.textTheme.titleMedium),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('Propuesto el ${fechaHora(c.creadoEn)}',
                            style: tema.textTheme.bodySmall),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: f.ocupado
                                    ? null
                                    : () => f.decidir(c, confirmar: true),
                                child: const Text('Confirmar'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: f.ocupado
                                    ? null
                                    : () => f.decidir(c, confirmar: false),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                                child: const Text('Rechazar'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TarjetaMovimientoPendiente extends StatelessWidget {
  const _TarjetaMovimientoPendiente({
    required this.movimiento,
    required this.ocupado,
    required this.alTocar,
    required this.alDescartar,
  });

  final MovimientoPendiente movimiento;
  final bool ocupado;
  final VoidCallback alTocar;
  final VoidCallback alDescartar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final esIngreso = movimiento.esIngreso;
    final color = esIngreso ? Colores.inversion : Colores.estabilidad;
    final etiquetaTipo = esIngreso ? 'Ingreso' : 'Gasto';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: ocupado ? null : alTocar,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.16),
                child: Icon(
                  esIngreso ? Icons.arrow_downward : Icons.arrow_upward,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            etiquetaTipo,
                            style: TextStyle(
                              color: color,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${movimiento.tarjetaAlias} ····${movimiento.tarjetaUltimos4}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tema.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      clp(movimiento.monto),
                      style: tema.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Detectado el ${fechaCorta(movimiento.fecha)} · '
                      '${esIngreso ? 'Toca para describir' : 'Toca para clasificar'}',
                      style: tema.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Descartar',
                onPressed: ocupado ? null : alDescartar,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dominio/modelos.dart';
import '../dominio/ritmo_meta.dart';
import '../estado/dashboard_controlador.dart';
import '../estado/finanzas_controlador.dart';
import '../estado/metas_controlador.dart';
import '../nucleo/formato.dart';
import '../nucleo/tema.dart';
import 'hoja_gasto.dart';
import 'hoja_ingreso.dart';
import 'widgets/aviso_error.dart';
import 'widgets/contenido_centrado.dart';
import 'widgets/graficos.dart';

/// Resumen sincronizado por periodo, panel de gráficos con metas y accesos para registrar movimientos.
class PaginaInicio extends StatelessWidget {
  const PaginaInicio({super.key, required this.irAConfirmaciones});

  final VoidCallback irAConfirmaciones;

  void _abrirIngreso(BuildContext context) {
    final f = context.read<FinanzasControlador>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ChangeNotifierProvider<FinanzasControlador>.value(
        value: f,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: HojaIngreso(
            alVerConfirmaciones: () {
              Navigator.of(ctx).pop();
              irAConfirmaciones();
            },
          ),
        ),
      ),
    );
  }

  void _abrirGasto(BuildContext context) {
    final f = context.read<FinanzasControlador>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ChangeNotifierProvider<FinanzasControlador>.value(
        value: f,
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: const HojaGasto(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = context.watch<FinanzasControlador>();
    final d = context.watch<DashboardControlador>();
    final metasCtrl = context.watch<MetasControlador?>();
    final r = f.resumen;
    final metaActiva = metasCtrl?.metaActiva ?? r?.metaActiva ?? d.metaActiva;
    d.metaActiva = metaActiva;

    final tema = Theme.of(context);
    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          f.cargar(),
          if (metasCtrl != null) metasCtrl.cargar(),
        ]);
      },
      child: ContenidoCentrado(
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (f.error != null) AvisoError(f.error!),
            if (f.totalPorConfirmar > 0)
              Card(
                color: tema.colorScheme.secondaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.task_alt),
                  title: Text(
                    f.movimientosPendientes.isNotEmpty
                        ? 'Tienes ${f.totalPorConfirmar} movimiento(s) o decisión(es) pendiente(s)'
                        : 'Tienes ${f.pendientes.length} decisión(es) pendiente(s)',
                  ),
                  subtitle: Text(
                    f.movimientosPendientes.isNotEmpty
                        ? 'Clasifica los movimientos detectados en tus cuentas y confirma tu reparto.'
                        : 'El 25 % y el 15 % solo se apartan si tú lo confirmas.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: irAConfirmaciones,
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _abrirIngreso(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Ingreso'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _abrirGasto(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.remove),
                    label: const Text('Gasto'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (r == null && f.cargando)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (r != null) ...[
              _PanelGraficos(metaActiva: metaActiva),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(child: _Total('Ingresos', clp(r.ingresosTotal))),
                      Expanded(child: _Total('Gastos', clp(r.gastosTotal))),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              for (final c in r.categoriasSincronizadas) _TarjetaCategoria(c),
            ],
          ],
        ),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.titulo, this.valor);

  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(titulo, style: tema.labelLarge),
        const SizedBox(height: 4),
        Text(
          valor,
          style: tema.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _TarjetaCategoria extends StatelessWidget {
  const _TarjetaCategoria(this.c);

  final ResumenCategoria c;

  @override
  Widget build(BuildContext context) {
    final color = colorCategoria(c.categoria);
    final tema = Theme.of(context).textTheme;
    return Card(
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
                    color: color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${c.categoria.etiqueta} (${c.categoria.porcentaje} %)',
                    style: tema.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  clp(c.disponible),
                  style: tema.titleMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Asignado ${clp(c.asignado)} · Gastado ${clp(c.gastado)}',
              style: tema.bodyMedium,
            ),
            if (c.porConfirmar > 0)
              Text(
                'Por confirmar ${clp(c.porConfirmar)}',
                style: tema.bodyMedium?.copyWith(color: Colores.estabilidad),
              ),
            if (c.rechazado > 0)
              Text(
                'Sin apartar (rechazado) ${clp(c.rechazado)}',
                style: tema.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

/// Panel de visualización con selector centralizado (Mensual simple, Filtro Mensual 1..6 meses, Anual),
/// gráfico semicircular o de barras con línea roja de meta, calendario desplegable y alertas.
class _PanelGraficos extends StatelessWidget {
  const _PanelGraficos({this.metaActiva});

  final MetaAhorro? metaActiva;

  Future<void> _cambiarFiltro(
    BuildContext context, {
    required String periodo,
    int? meses,
  }) async {
    final dashboard = context.read<DashboardControlador>();
    final finanzas = context.read<FinanzasControlador>();
    final cantidad = meses ?? dashboard.cantidadMeses;
    await (
      dashboard.cambiarPeriodo(periodo, nuevosMeses: cantidad),
      finanzas.cambiarPeriodo(periodo, meses: cantidad),
    ).wait;
  }

  String _tituloPanel(DashboardControlador d) {
    if (d.esAnual) return 'Resumen anual';
    if (d.esComparativo) return 'Comparativa mensual';
    return 'Resumen mensual';
  }

  String _textoSaldoPeriodo(DashboardControlador d) {
    if (d.esAnual) {
      final balanceAnual = d.actual!.balance;
      return balanceAnual >= 0
          ? 'Este año te quedan ${clp(balanceAnual)} (ingresos menos gastos).'
          : 'Este año gastaste ${clp(-balanceAnual)} más de lo que ingresó.';
    }
    final saldo = d.disponiblePeriodo;
    final prefijo = (d.esComparativo && d.cantidadMeses > 1)
        ? 'En estos ${d.cantidadMeses} meses'
        : 'Este mes';
    return saldo >= 0
        ? '$prefijo te quedan ${clp(saldo)} (ingresos menos gastos).'
        : '$prefijo gastaste ${clp(-saldo)} más de lo que ingresó.';
  }

  List<MesTendencia> _sincronizarMetasPorMes(
    List<MesTendencia> base,
    List<MetaAhorro> metas,
  ) {
    if (base.isEmpty || metas.isEmpty) return base;
    final porMes = <String, int>{};
    for (final meta in metas) {
      final fl = meta.fechaLimite;
      if (fl != null && fl.length >= 7) {
        final claveMes = fl.substring(0, 7);
        porMes.putIfAbsent(claveMes, () => meta.montoObjetivo);
      }
    }
    if (porMes.isEmpty) return base;
    return [
      for (final m in base)
        m.metaObjetivo != null ? m : m.conMetaObjetivo(porMes[m.mes]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = context.watch<DashboardControlador>();
    final f = context.watch<FinanzasControlador>();
    final metasCtrl = context.watch<MetasControlador?>();
    final listaMetas = metasCtrl?.metas ?? const <MetaAhorro>[];
    final mesesSincronizados = d.esAnual
        ? d.meses
        : _sincronizarMetasPorMes(d.meses, listaMetas);
    MesTendencia? mesSeleccionadoSincronizado;
    if (mesesSincronizados.isNotEmpty) {
      final claveSel = d.mesSeleccionado?.mes;
      mesSeleccionadoSincronizado = mesesSincronizados.firstWhere(
        (m) => m.mes == claveSel,
        orElse: () => mesesSincronizados.last,
      );
    }

    final tema = Theme.of(context);
    final titulo =
        tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    final int? limiteMeta =
        metaActiva?.montoObjetivo ?? f.resumen?.montoMeta ?? d.limiteMeta;
    final DateTime? fechaMeta = d.fechaLimiteMeta ??
        (f.resumen?.fechaLimiteMeta != null
            ? DateTime.tryParse(f.resumen!.fechaLimiteMeta!)
            : null);
    final bool tieneAlgunaMetaMes =
        mesesSincronizados.any((m) => m.tieneMeta);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(_tituloPanel(d), style: titulo),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment<String>(
                      value: 'mensual',
                      label: Text('Mensual'),
                    ),
                    ButtonSegment<String>(
                      value: 'comparativo',
                      label: Text('Filtro mensual'),
                    ),
                    ButtonSegment<String>(
                      value: 'anual',
                      label: Text('Anual'),
                    ),
                  ],
                  selected: {d.periodo},
                  onSelectionChanged: (s) =>
                      _cambiarFiltro(context, periodo: s.first),
                ),
              ],
            ),
            if (d.esComparativo) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.date_range_outlined, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Rango comparativo:',
                    style: tema.textTheme.labelLarge,
                  ),
                  const SizedBox(width: 8),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: d.cantidadMeses.clamp(1, 6),
                      isDense: true,
                      items: [
                        for (var n = 1; n <= 6; n++)
                          DropdownMenuItem<int>(
                            value: n,
                            child: Text(n == 1 ? '1 mes' : '$n meses'),
                          ),
                      ],
                      onChanged: (valor) {
                        if (valor != null) {
                          _cambiarFiltro(
                            context,
                            periodo: 'comparativo',
                            meses: valor,
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (d.error != null)
              AvisoError(d.error!)
            else if (d.cargando && d.meses.isEmpty)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (d.esComparativo && mesesSincronizados.isNotEmpty)
                SelectorCalendarioMeta(
                  meses: mesesSincronizados,
                  mesSeleccionado: mesSeleccionadoSincronizado,
                  alSeleccionarMes: d.seleccionarMesCalendario,
                  metaActiva: metaActiva,
                  fechaLimiteMeta: fechaMeta,
                  metas: listaMetas,
                ),
              if (!d.hayDatos &&
                  (d.esAnual ||
                      ((limiteMeta == null || limiteMeta <= 0) &&
                          !tieneAlgunaMetaMes)))
                Text(
                  d.esAnual
                      ? 'Cuando registres ingresos y gastos, aquí verás el consolidado por año.'
                      : 'Cuando registres ingresos y gastos, aquí verás cómo van mes a mes.',
                )
              else if (d.esMensualSimple && d.actual != null)
                Center(
                  child: GraficoSemicirculo(
                    mes: d.actual!,
                    maximo: d.maximo,
                    limiteMeta: limiteMeta,
                  ),
                )
              else if (mesesSincronizados.isNotEmpty)
                GraficoTendencia(
                  meses: mesesSincronizados,
                  maximo: d.maximo,
                  limiteMeta: d.esAnual ? null : limiteMeta,
                  fechaLimiteMeta: d.esAnual ? null : fechaMeta,
                  mostrarDiasMeta: d.esComparativo && fechaMeta != null,
                ),
              if (!d.esAnual) ...[
                if (avisoMasUrgente(listaMetas, DateTime.now()) case final aviso?)
                  AvisoRitmoMeta(aviso: aviso),
              ],
              if (d.actual != null && d.hayDatos) ...[
                const SizedBox(height: 6),
                Text(_textoSaldoPeriodo(d)),
                if (d.esComparativo && d.cantidadMeses >= 2) ...[
                  const SizedBox(height: 8),
                  _ResumenComparativoMeses(
                    meses: mesesSincronizados,
                    limiteMeta: limiteMeta,
                    fechaLimiteMeta: fechaMeta,
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  d.esAnual
                      ? 'En qué se fue tu gasto este año'
                      : (d.esComparativo && d.cantidadMeses > 1
                          ? 'En qué se fue tu gasto en estos ${d.cantidadMeses} meses'
                          : 'En qué se fue tu gasto este mes'),
                  style: titulo,
                ),
                const SizedBox(height: 6),
                GraficoCategorias(gastos: d.gastosDelMes),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Bloque compacto de métricas comparativas (Mayor ganancia, Mayores pérdidas y Metas cumplidas)
/// exclusivo para la vista "Filtro mensual" de 2 a 6 meses.
class _ResumenComparativoMeses extends StatelessWidget {
  const _ResumenComparativoMeses({
    required this.meses,
    this.limiteMeta,
    this.fechaLimiteMeta,
  });

  final List<MesTendencia> meses;
  final int? limiteMeta;
  final DateTime? fechaLimiteMeta;

  int? _metaIndividualDeMes(MesTendencia m, bool tieneMetasPorMes) {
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

  String _textoMayorGanancia() {
    final positivos = meses.where((m) => m.balance > 0).toList();
    if (positivos.isEmpty) {
      return 'Mayor ganancia: Sin saldo positivo en este periodo';
    }
    positivos.sort((a, b) => b.balance.compareTo(a.balance));
    final mejor = positivos.first;
    return 'Mayor ganancia: ${mejor.etiquetaCapitalizada} (+${clp(mejor.balance)})';
  }

  String _textoMayoresPerdidas() {
    final negativos = meses.where((m) => m.balance < 0).toList();
    if (negativos.isNotEmpty) {
      negativos.sort((a, b) => a.balance.compareTo(b.balance));
      final peor = negativos.first;
      return 'Mayores pérdidas: ${peor.etiquetaCapitalizada} (${clp(peor.balance)})';
    }
    final conActividad =
        meses.where((m) => m.ingresos > 0 || m.gastos > 0).toList();
    final base = conActividad.isNotEmpty ? conActividad : meses;
    final ordenados = [...base]..sort((a, b) => a.balance.compareTo(b.balance));
    final menor = ordenados.first;
    return 'Mes con menor saldo: ${menor.etiquetaCapitalizada} (${clp(menor.balance)})';
  }

  String _textoMetasCumplidas() {
    final bool tieneMetasPorMes = meses.any((m) => m.metaObjetivo != null);
    final cumplidos = <String>[];
    for (final m in meses) {
      final metaMes = _metaIndividualDeMes(m, tieneMetasPorMes);
      if (metaMes != null &&
          metaMes > 0 &&
          (m.ingresos > 0 || m.gastos > 0) &&
          m.balance >= metaMes) {
        cumplidos.add(m.etiquetaCapitalizada);
      }
    }
    if (cumplidos.isEmpty) {
      return 'Metas cumplidas: Ninguno en este periodo';
    }
    return 'Metas cumplidas: ${cumplidos.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final estilo = tema.textTheme.bodySmall;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tema.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_textoMayorGanancia(), style: estilo),
          const SizedBox(height: 2),
          Text(_textoMayoresPerdidas(), style: estilo),
          const SizedBox(height: 2),
          Text(_textoMetasCumplidas(), style: estilo),
        ],
      ),
    );
  }
}

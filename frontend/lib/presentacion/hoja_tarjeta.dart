import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../datos/repositorio_tarjetas.dart';
import '../dominio/tarjeta.dart';
import '../estado/finanzas_controlador.dart';
import '../estado/tarjetas_controlador.dart';
import '../nucleo/config.dart';
import '../nucleo/fintoc_widget.dart';
import '../nucleo/formato.dart';
import '../nucleo/tema.dart';
import 'widgets/aviso_error.dart';
import 'widgets/tarjeta_visual.dart';

/// Hoja para agregar una tarjeta. Solo pide los últimos 4 dígitos.
class HojaNuevaTarjeta extends StatefulWidget {
  const HojaNuevaTarjeta({super.key});

  @override
  State<HojaNuevaTarjeta> createState() => _HojaNuevaTarjetaState();
}

class _HojaNuevaTarjetaState extends State<HojaNuevaTarjeta> {
  final _alias = TextEditingController();
  final _banco = TextEditingController();
  final _ultimos4 = TextEditingController();
  final _cupo = TextEditingController();
  final _dia = TextEditingController();
  bool _credito = true;
  String _color = 'azul';

  @override
  void initState() {
    super.initState();
    // Un error viejo de otra hoja no debe aparecer aquí.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<TarjetasControlador>().error = null;
    });
  }

  @override
  void dispose() {
    _alias.dispose();
    _banco.dispose();
    _ultimos4.dispose();
    _cupo.dispose();
    _dia.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final c = context.read<TarjetasControlador>();
    final ok = await c.crear(DatosTarjeta(
      alias: _alias.text,
      banco: _banco.text,
      esCredito: _credito,
      ultimos4: _ultimos4.text.trim(),
      color: _color,
      cupo: _credito ? parseMonto(_cupo.text) : null,
      diaPago: _credito ? int.tryParse(_dia.text.trim()) : null,
    ));
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<TarjetasControlador>();
    final tema = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Agregar tarjeta',
              style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Crédito')),
              ButtonSegment(value: false, label: Text('Débito')),
            ],
            selected: {_credito},
            onSelectionChanged: (v) => setState(() => _credito = v.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _alias,
            maxLength: 40,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Nombre (ej. Visa Falabella)'),
          ),
          TextField(
            controller: _banco,
            maxLength: 40,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Banco o tienda'),
          ),
          TextField(
            controller: _ultimos4,
            keyboardType: TextInputType.number,
            maxLength: 4,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Últimos 4 dígitos',
              helperText: 'Nunca escribas el número completo ni la clave de atrás.',
            ),
          ),
          if (_credito) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _cupo,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Cupo total (opcional)', prefixText: '\$ '),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dia,
              keyboardType: TextInputType.number,
              maxLength: 2,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Día del mes en que pagas (1 a 31)',
                helperText: 'Con esto calculamos lo por pagar y el cupo disponible.',
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text('Color', style: tema.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: [
              for (final e in coloresTarjeta.entries)
                Semantics(
                  button: true,
                  selected: _color == e.key,
                  label: 'Color ${e.key}',
                  child: GestureDetector(
                    onTap: () => setState(() => _color = e.key),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: e.value,
                      child: _color == e.key
                          ? const Icon(Icons.check, color: Colors.white, size: 18)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          if (c.error != null) ...[
            const SizedBox(height: 12),
            AvisoError(c.error!),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: c.ocupado ? null : _guardar,
            child: c.ocupado
                ? const SizedBox(
                    height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                : const Text('Guardar tarjeta'),
          ),
        ],
      ),
    );
  }
}

/// Hoja con la tarjeta abierta y sus últimos gastos.
class HojaDetalleTarjeta extends StatelessWidget {
  const HojaDetalleTarjeta({super.key});

  Future<void> _borrar(BuildContext context, String id) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Borrar esta tarjeta?'),
        content: const Text(
            'Tus gastos se conservan, solo dejan de estar asociados a la tarjeta. '
            'No se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (seguro != true || !context.mounted) return;
    final ok = await context.read<TarjetasControlador>().eliminar(id);
    if (ok && context.mounted) Navigator.of(context).pop();
  }

  Future<void> _vincular(BuildContext context, Tarjeta t) async {
    final c = context.read<TarjetasControlador>();
    final finanzas = context.read<FinanzasControlador?>();
    final intencion = await c.prepararVinculacionFintoc();
    if (!context.mounted) {
      c.cancelarVinculacionFintoc();
      return;
    }
    final llaveConfig = Config.fintocPublicKey.trim();
    final publicKey = llaveConfig.isNotEmpty
        ? llaveConfig
        : (intencion?.publicKey?.trim() ?? '');
    abrirWidgetFintoc(
      publicKey: publicKey,
      widgetToken: intencion?.widgetToken,
      onSuccess: (exchangeToken) async {
        final ok = await c.vincularFintoc(t.id, exchangeToken);
        if (ok && context.mounted && finanzas != null) {
          await finanzas.cargar();
        }
      },
      onExit: c.cancelarVinculacionFintoc,
      onEvent: (evento, [metadata]) {
        debugPrint('[Fintoc] Evento ($evento) en tarjeta ${t.id}');
      },
      onError: c.reportarError,
    );
  }

  Future<void> _sincronizar(BuildContext context, Tarjeta t) async {
    final c = context.read<TarjetasControlador>();
    final finanzas = context.read<FinanzasControlador?>();
    final res = await c.sincronizar(t.id);
    if (res != null && context.mounted && finanzas != null) {
      await finanzas.cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<TarjetasControlador>();
    final t = c.abierta;
    final tema = Theme.of(context);
    if (t == null) return const SizedBox.shrink();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TarjetaVisual(t),
          const SizedBox(height: 8),
          if (t.estaVinculada) ...[
            Card(
              color: tema.colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.verified_user_outlined,
                            color: Colores.inversion, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t.textoVinculacion,
                            style: tema.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: c.ocupado ? null : () => _sincronizar(context, t),
                      icon: const Icon(Icons.sync),
                      label: const Text('Sincronizar ahora'),
                    ),
                  ],
                ),
              ),
            ),
          ] else
            FilledButton.icon(
              onPressed: c.ocupado ? null : () => _vincular(context, t),
              icon: const Icon(Icons.account_balance_outlined),
              label: const Text('Vincular cuenta bancaria'),
            ),
          if (c.aviso != null) ...[
            const SizedBox(height: 8),
            Text(c.aviso!, style: tema.textTheme.bodySmall?.copyWith(color: Colores.inversion)),
          ],
          const SizedBox(height: 8),
          if (t.esCredito && t.cupo != null)
            Text('Cupo total ${clp(t.cupo!)} · gastado este mes ${clp(t.gastadoMes)}',
                style: tema.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            'Para anotar un gasto manual con esta tarjeta, usa «Registrar gasto» en Resumen y '
            'elígela en «Pagado con».',
            style: tema.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Text('Últimos ingresos', style: tema.textTheme.titleMedium),
          if (t.ingresos.isEmpty)
            const Text('Todavía no hay ingresos asociados a esta tarjeta.'),
          for (final i in t.ingresos)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(i.descripcion),
              subtitle: Text(fechaCorta(i.fecha)),
              trailing: Text(
                '+${clp(i.monto)}',
                style: const TextStyle(color: Colores.inversion, fontWeight: FontWeight.w700),
              ),
            ),
          const SizedBox(height: 12),
          Text('Últimos gastos', style: tema.textTheme.titleMedium),
          if (t.gastos.isEmpty) const Text('Todavía no anotas gastos con esta tarjeta.'),
          for (final g in t.gastos)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(g.descripcion),
              subtitle: Text(fechaCorta(g.fecha)),
              trailing: Text(clp(g.monto)),
            ),
          if (c.error != null) ...[
            const SizedBox(height: 8),
            AvisoError(c.error!),
          ],
          TextButton.icon(
            onPressed: c.ocupado ? null : () => _borrar(context, t.id),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Borrar tarjeta'),
          ),
        ],
      ),
    );
  }
}

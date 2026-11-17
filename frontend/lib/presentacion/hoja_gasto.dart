import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dominio/modelos.dart';
import '../dominio/tarjeta.dart';
import '../estado/finanzas_controlador.dart';
import '../estado/tarjetas_controlador.dart';
import '../nucleo/formato.dart';
import '../nucleo/tema.dart';
import 'widgets/aviso_error.dart';

String _isoFecha(DateTime d) {
  final limpia = DateTime(d.year, d.month, d.day);
  return '${limpia.year.toString().padLeft(4, '0')}-'
      '${limpia.month.toString().padLeft(2, '0')}-'
      '${limpia.day.toString().padLeft(2, '0')}';
}

DateTime _hoySinHora() {
  final ahora = DateTime.now();
  return DateTime(ahora.year, ahora.month, ahora.day);
}

/// Hoja para registrar un gasto manual o clasificar en 1 toque un gasto de Open Banking.
class HojaGasto extends StatefulWidget {
  const HojaGasto({super.key, this.pendiente});

  final MovimientoPendiente? pendiente;

  @override
  State<HojaGasto> createState() => _HojaGastoState();
}

class _HojaGastoState extends State<HojaGasto> {
  final _monto = TextEditingController();
  final _descripcion = TextEditingController();
  Categoria _categoria = Categoria.necesidades;
  DateTime _fecha = _hoySinHora();
  String? _tarjetaId;
  String? _error;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    final p = widget.pendiente;
    if (p != null) {
      _monto.text = p.monto.toString();
      _fecha = DateTime.tryParse(p.fecha) ?? _hoySinHora();
      _tarjetaId = p.tarjetaId;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tarjetas = context.read<TarjetasControlador?>();
      if (tarjetas != null && tarjetas.tarjetas.isEmpty && !tarjetas.cargando) {
        tarjetas.cargar();
      }
    });
  }

  @override
  void dispose() {
    _monto.dispose();
    _descripcion.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    final hoy = _hoySinHora();
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fecha.isAfter(hoy) ? hoy : _fecha,
      firstDate: DateTime(2000, 1, 1),
      lastDate: hoy,
    );
    if (elegida != null) {
      setState(() => _fecha = DateTime(elegida.year, elegida.month, elegida.day));
    }
  }

  Future<void> _confirmarCategoria(Categoria categoria) async {
    final p = widget.pendiente;
    if (p == null || _ocupado) return;
    final finanzas = context.read<FinanzasControlador>();
    final tarjetas = context.read<TarjetasControlador?>();
    final navegador = Navigator.of(context);
    setState(() {
      _ocupado = true;
      _error = null;
    });
    final ok = await finanzas.confirmarPendienteGasto(p, categoria);
    if (!mounted) return;
    if (ok) {
      tarjetas?.cargar();
      navegador.pop();
    } else {
      setState(() {
        _ocupado = false;
        _error = finanzas.error;
      });
    }
  }

  Future<void> _registrar() async {
    final monto = parseMonto(_monto.text);
    if (monto == null || monto <= 0) {
      setState(() => _error = 'Escribe un monto mayor a cero.');
      return;
    }
    final finanzas = context.read<FinanzasControlador>();
    final tarjetas = context.read<TarjetasControlador?>();
    final navegador = Navigator.of(context);
    setState(() {
      _ocupado = true;
      _error = null;
    });
    final texto = _descripcion.text.trim();
    final fechaPura = DateTime(_fecha.year, _fecha.month, _fecha.day);
    final ok = await finanzas.registrarGasto(
      monto,
      _categoria,
      texto.isEmpty ? 'Gasto' : texto,
      fecha: fechaPura,
      tarjetaId: _tarjetaId,
    );
    if (!mounted) return;
    if (ok) {
      // Lo gastado con la tarjeta cambió: se refresca su cupo y lo por pagar.
      if (_tarjetaId != null) tarjetas?.cargar();
      navegador.pop();
    } else {
      setState(() {
        _ocupado = false;
        _error = finanzas.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pendiente;
    if (p != null) return _modoConfirmacion(context, p);

    final tema = Theme.of(context);
    final tarjetas =
        context.watch<TarjetasControlador?>()?.tarjetas ?? const <Tarjeta>[];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Registrar gasto',
              style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          TextField(
            controller: _monto,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Monto (pesos)',
              prefixText: '\$ ',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<Categoria>(
            initialValue: _categoria,
            decoration: const InputDecoration(labelText: 'Categoría'),
            items: [
              for (final c in Categoria.values)
                DropdownMenuItem(value: c, child: Text(c.etiqueta)),
            ],
            onChanged: (v) => setState(() => _categoria = v ?? _categoria),
          ),
          if (tarjetas.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _tarjetaId,
              decoration: const InputDecoration(labelText: 'Pagado con (opcional)'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Sin tarjeta')),
                for (final Tarjeta t in tarjetas)
                  DropdownMenuItem<String?>(
                    value: t.id,
                    child: Text('${t.alias} ····${t.ultimos4}'),
                  ),
              ],
              onChanged: (v) => setState(() => _tarjetaId = v),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _descripcion,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _registrar(),
            decoration: const InputDecoration(labelText: 'Descripción (opcional)'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _ocupado ? null : _elegirFecha,
            icon: const Icon(Icons.event),
            label: Text('Fecha: ${fechaCorta(_isoFecha(_fecha))}'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            AvisoError(_error!),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _ocupado ? null : _registrar,
            child: _ocupado
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Text('Registrar gasto'),
          ),
        ],
      ),
    );
  }

  Widget _modoConfirmacion(BuildContext context, MovimientoPendiente p) {
    final tema = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Clasificar gasto',
              style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Card(
            color: tema.colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    clp(p.monto),
                    style: tema.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tarjeta: ${p.tarjetaAlias} ····${p.tarjetaUltimos4}',
                    style: tema.textTheme.bodyMedium,
                  ),
                  Text(
                    'Fecha: ${fechaCorta(p.fecha)}',
                    style: tema.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text('Elige una categoría para confirmarlo:',
              style: tema.textTheme.labelLarge),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _CuadroCategoria(
                  categoria: Categoria.necesidades,
                  titulo: 'Necesidad',
                  icono: Icons.shopping_bag_outlined,
                  ocupado: _ocupado,
                  alTocar: () => _confirmarCategoria(Categoria.necesidades),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _CuadroCategoria(
                  categoria: Categoria.inversion,
                  titulo: 'Inversión',
                  icono: Icons.trending_up,
                  ocupado: _ocupado,
                  alTocar: () => _confirmarCategoria(Categoria.inversion),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _CuadroCategoria(
                  categoria: Categoria.estabilidad,
                  titulo: 'Estabilidad',
                  icono: Icons.shield_outlined,
                  ocupado: _ocupado,
                  alTocar: () => _confirmarCategoria(Categoria.estabilidad),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _CuadroCategoria(
                  categoria: Categoria.entretenimiento,
                  titulo: 'Entretenimiento',
                  icono: Icons.celebration_outlined,
                  ocupado: _ocupado,
                  alTocar: () => _confirmarCategoria(Categoria.entretenimiento),
                ),
              ),
            ],
          ),
          if (_ocupado) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            AvisoError(_error!),
          ],
        ],
      ),
    );
  }
}

class _CuadroCategoria extends StatelessWidget {
  const _CuadroCategoria({
    required this.categoria,
    required this.titulo,
    required this.icono,
    required this.ocupado,
    required this.alTocar,
  });

  final Categoria categoria;
  final String titulo;
  final IconData icono;
  final bool ocupado;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final color = colorCategoria(categoria);
    return Material(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: ocupado ? null : alTocar,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
          ),
          child: Column(
            children: [
              Icon(icono, color: color, size: 28),
              const SizedBox(height: 8),
              Text(
                titulo,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const SizedBox(height: 2),
              Text(
                '${categoria.porcentaje} %',
                style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

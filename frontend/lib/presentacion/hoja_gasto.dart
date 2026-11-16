import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dominio/modelos.dart';
import '../dominio/tarjeta.dart';
import '../estado/finanzas_controlador.dart';
import '../estado/tarjetas_controlador.dart';
import '../nucleo/formato.dart';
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

/// Hoja para registrar un gasto en una categoría.
class HojaGasto extends StatefulWidget {
  const HojaGasto({super.key});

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tarjetas = context.read<TarjetasControlador>();
      if (tarjetas.tarjetas.isEmpty && !tarjetas.cargando) {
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

  Future<void> _registrar() async {
    final monto = parseMonto(_monto.text);
    if (monto == null || monto <= 0) {
      setState(() => _error = 'Escribe un monto mayor a cero.');
      return;
    }
    final finanzas = context.read<FinanzasControlador>();
    final tarjetas = context.read<TarjetasControlador>();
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
      if (_tarjetaId != null) tarjetas.cargar();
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
    final tema = Theme.of(context);
    final tarjetas = context.watch<TarjetasControlador>().tarjetas;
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
}

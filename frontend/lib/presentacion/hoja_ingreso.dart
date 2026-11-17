import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dominio/modelos.dart';
import '../estado/finanzas_controlador.dart';
import '../estado/tarjetas_controlador.dart';
import '../nucleo/formato.dart';
import 'widgets/aviso_error.dart';
import 'widgets/barra_reparto.dart';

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

/// Hoja para registrar un ingreso (manual) o confirmar un ingreso detectado por Open Banking.
class HojaIngreso extends StatefulWidget {
  const HojaIngreso({
    super.key,
    required this.alVerConfirmaciones,
    this.pendiente,
  });

  final VoidCallback alVerConfirmaciones;
  final MovimientoPendiente? pendiente;

  @override
  State<HojaIngreso> createState() => _HojaIngresoState();
}

class _HojaIngresoState extends State<HojaIngreso> {
  final _monto = TextEditingController();
  final _descripcion = TextEditingController();
  DateTime _fecha = _hoySinHora();
  IngresoRegistrado? _resultado;
  String? _error;
  bool _ocupado = false;

  bool get _esConfirmacion => widget.pendiente != null;

  @override
  void initState() {
    super.initState();
    final p = widget.pendiente;
    if (p != null) {
      _monto.text = clp(p.monto).replaceFirst('\$', '');
      _fecha = DateTime.tryParse(p.fecha) ?? _hoySinHora();
    }
  }

  @override
  void dispose() {
    _monto.dispose();
    _descripcion.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    if (_esConfirmacion) return;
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
    final p = widget.pendiente;
    final finanzas = context.read<FinanzasControlador>();

    if (p != null) {
      final texto = _descripcion.text.trim();
      if (texto.isEmpty) {
        setState(() => _error = 'Escribe qué es este ingreso.');
        return;
      }
      final tarjetas = context.read<TarjetasControlador?>();
      final navegador = Navigator.of(context);
      setState(() {
        _ocupado = true;
        _error = null;
      });
      final ok = await finanzas.confirmarPendienteIngreso(p, texto);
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
      return;
    }

    final monto = parseMonto(_monto.text);
    if (monto == null || monto <= 0) {
      setState(() => _error = 'Escribe un monto mayor a cero.');
      return;
    }
    setState(() {
      _ocupado = true;
      _error = null;
    });
    final texto = _descripcion.text.trim();
    final fechaPura = DateTime(_fecha.year, _fecha.month, _fecha.day);
    final r = await finanzas.registrarIngreso(
      monto,
      texto.isEmpty ? 'Ingreso' : texto,
      fecha: fechaPura,
    );
    if (!mounted) return;
    setState(() {
      _ocupado = false;
      _resultado = r;
      _error = r == null ? finanzas.error : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final r = _resultado;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: r == null ? _formulario(tema) : _exito(tema, r),
    );
  }

  Widget _formulario(ThemeData tema) {
    final p = widget.pendiente;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          p != null ? 'Confirmar ingreso detectado' : 'Registrar ingreso',
          style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          p != null
              ? '${p.tarjetaAlias} ····${p.tarjetaUltimos4} · Escribe qué es este ingreso.'
              : 'La app propone el reparto 50/25/15/10; tú decides.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _monto,
          autofocus: !_esConfirmacion,
          readOnly: _esConfirmacion,
          enabled: !_esConfirmacion,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Monto (pesos)',
            prefixText: '\$ ',
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: (_ocupado || _esConfirmacion) ? null : _elegirFecha,
          icon: const Icon(Icons.event),
          label: Text('Fecha: ${fechaCorta(p?.fecha ?? _isoFecha(_fecha))}'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _descripcion,
          autofocus: _esConfirmacion,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _registrar(),
          decoration: InputDecoration(
            labelText: _esConfirmacion
                ? 'Descripción (¿qué es este ingreso?)'
                : 'Descripción (opcional)',
          ),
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
              : Text(_esConfirmacion ? 'Confirmar ingreso' : 'Registrar ingreso'),
        ),
      ],
    );
  }

  Widget _exito(ThemeData tema, IngresoRegistrado r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Ingreso de ${clp(r.monto)} registrado',
            style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text(
            'Así se reparte. El 25 % y el 15 % esperan tu decisión: no se aparta nada sin tu confirmación.'),
        const SizedBox(height: 16),
        BarraReparto(reparto: r.reparto),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: widget.alVerConfirmaciones,
          child: const Text('Decidir ahora'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Después'),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../estado/tarjetas_controlador.dart';
import '../nucleo/formato.dart';
import 'hoja_tarjeta.dart';
import 'widgets/aviso_error.dart';
import 'widgets/contenido_centrado.dart';
import 'widgets/tarjeta_visual.dart';

/// El tarjetero: tus tarjetas como en una billetera, con su cupo y su fecha de pago.
class PaginaTarjetas extends StatelessWidget {
  const PaginaTarjetas({super.key});

  void _hoja(BuildContext context, Widget Function() hoja) {
    final c = context.read<TarjetasControlador>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ChangeNotifierProvider<TarjetasControlador>.value(
        value: c,
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: hoja(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<TarjetasControlador>();
    final tema = Theme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: c.llegoAlMaximo
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _hoja(context, () => const HojaNuevaTarjeta()),
              icon: const Icon(Icons.add_card),
              label: const Text('Agregar tarjeta'),
            ),
      body: RefreshIndicator(
        onRefresh: c.cargar,
        child: ContenidoCentrado(
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            children: [
              Text('Tus tarjetas',
                  style: tema.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text(
                  'Guardamos solo los últimos 4 dígitos. La app no paga ni mueve dinero: '
                  'el cupo y lo por pagar se calculan con los gastos que anotas con cada tarjeta.'),
              const SizedBox(height: 12),
              if (c.error != null && c.tarjetas.isEmpty) AvisoError(c.error!),
              if (c.cargando && c.tarjetas.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (c.tarjetas.isEmpty)
                const _SinTarjetas()
              else ...[
                Card(
                  color: tema.colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        const Expanded(child: Text('Gastado este mes con tarjetas')),
                        Text(clp(c.gastadoMesTotal),
                            style: tema.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ),
                for (final t in c.tarjetas)
                  TarjetaVisual(
                    t,
                    alTocar: () async {
                      if (await c.abrir(t.id) && context.mounted) {
                        _hoja(context, () => const HojaDetalleTarjeta());
                      }
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SinTarjetas extends StatelessWidget {
  const _SinTarjetas();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.credit_card_outlined, size: 40),
            SizedBox(height: 8),
            Text('Aún no tienes tarjetas', style: TextStyle(fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text(
              'Agrega tus tarjetas de débito y crédito para ver cuánto gastas con cada una '
              'y cuándo toca pagar.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../dominio/tarjeta.dart';
import '../estado/finanzas_controlador.dart';
import '../estado/tarjetas_controlador.dart';
import '../nucleo/config.dart';
import '../nucleo/fintoc_widget.dart';
import '../nucleo/formato.dart';
import '../nucleo/tema.dart';
import 'hoja_tarjeta.dart';
import 'widgets/aviso_error.dart';
import 'widgets/contenido_centrado.dart';
import 'widgets/tarjeta_visual.dart';

/// El tarjetero: tus tarjetas como en una billetera, con Open Banking, cupo y fecha de pago.
class PaginaTarjetas extends StatelessWidget {
  const PaginaTarjetas({super.key});

  void _hoja(BuildContext context, Widget Function() hoja) {
    final finanzas = context.read<FinanzasControlador?>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final contenido = Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: hoja(),
        );
        if (finanzas == null) return contenido;
        return ChangeNotifierProvider<FinanzasControlador>.value(
          value: finanzas,
          child: contenido,
        );
      },
    );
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
                  'Guardamos solo los últimos 4 dígitos. Puedes vincular tu cuenta vía Open Banking '
                  '(Fintoc) para recibir ingresos y gastos ocurridos desde la vinculación.'),
              const SizedBox(height: 12),
              if (c.error != null) AvisoError(c.error!),
              if (c.aviso != null) _AvisoExito(c.aviso!),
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
                for (final t in c.tarjetas) ...[
                  TarjetaVisual(
                    t,
                    alTocar: () async {
                      if (await c.abrir(t.id) && context.mounted) {
                        _hoja(context, () => const HojaDetalleTarjeta());
                      }
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: t.estaVinculada
                        ? Row(
                            children: [
                              const Icon(Icons.verified_user_outlined,
                                  size: 16, color: Colores.inversion),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  t.textoVinculacion,
                                  style: tema.textTheme.bodySmall,
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: c.ocupado ? null : () => _sincronizar(context, t),
                                icon: const Icon(Icons.sync, size: 18),
                                label: const Text('Sincronizar ahora'),
                              ),
                            ],
                          )
                        : Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonalIcon(
                              onPressed: c.ocupado ? null : () => _vincular(context, t),
                              icon: const Icon(Icons.account_balance_outlined, size: 18),
                              label: const Text('Vincular cuenta bancaria'),
                            ),
                          ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AvisoExito extends StatelessWidget {
  const _AvisoExito(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colores.inversion.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colores.inversion.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_outline, color: Colores.inversion, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(texto)),
        ],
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

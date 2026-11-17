import 'package:flutter/material.dart';

import '../../dominio/tarjeta.dart';
import '../../nucleo/formato.dart';

/// La tarjeta dibujada como en una billetera del celular: color, banco, últimos 4 dígitos,
/// estado Open Banking y, en las de crédito, cupo disponible y próximo pago.
class TarjetaVisual extends StatelessWidget {
  const TarjetaVisual(this.tarjeta, {super.key, this.alTocar});

  final Tarjeta tarjeta;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final base = colorDeTarjeta(tarjeta.color);
    final t = tarjeta;
    const blanco = Colors.white;
    final suave = Colors.white.withValues(alpha: 0.82);
    return Semantics(
      button: alTocar != null,
      label: '${t.alias}, ${t.tipoEtiqueta}, terminada en ${t.ultimos4}',
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [base, Color.lerp(base, Colors.black, 0.35)!],
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: alTocar,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t.alias,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: blanco, fontSize: 18, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(t.tipoEtiqueta,
                            style: const TextStyle(color: blanco, fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(t.banco, style: TextStyle(color: suave)),
                  if (t.estaVinculada) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.greenAccent.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.link, color: Colors.greenAccent, size: 14),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              t.textoVinculacion,
                              style: const TextStyle(
                                color: blanco,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Text('••••  ••••  ••••  ${t.ultimos4}',
                      style: const TextStyle(
                          color: blanco,
                          fontSize: 20,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 16),
                  if (t.esCredito && t.cupoDisponible != null) ...[
                    Text('Cupo disponible (estimado)',
                        style: TextStyle(color: suave, fontSize: 12)),
                    Text(clp(t.cupoDisponible!),
                        style: const TextStyle(
                            color: blanco, fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: t.usoDelCupo,
                        minHeight: 6,
                        backgroundColor: Colors.white.withValues(alpha: 0.25),
                        valueColor: const AlwaysStoppedAnimation<Color>(blanco),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Por pagar ${clp(t.porPagar ?? 0)} · paga ${t.textoDiasParaPago!.toLowerCase()}'
                      ' (${fechaCorta(t.proximoPago!)})',
                      style: TextStyle(color: suave, fontSize: 13),
                    ),
                  ] else if (t.esCredito && t.porPagar != null) ...[
                    Text('Por pagar (estimado)', style: TextStyle(color: suave, fontSize: 12)),
                    Text(clp(t.porPagar!),
                        style: const TextStyle(
                            color: blanco, fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text(
                      'Paga ${t.textoDiasParaPago!.toLowerCase()} (${fechaCorta(t.proximoPago!)})',
                      style: TextStyle(color: suave, fontSize: 13),
                    ),
                  ] else ...[
                    Text('Gastado este mes', style: TextStyle(color: suave, fontSize: 12)),
                    Text(clp(t.gastadoMes),
                        style: const TextStyle(
                            color: blanco, fontSize: 22, fontWeight: FontWeight.w800)),
                  ],
                  if (t.estaVinculada || t.ingresadoMes > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Ingresos este mes: ${clp(t.ingresadoMes)} · Gastos este mes: ${clp(t.gastadoMes)}',
                      style: TextStyle(color: suave, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

"""Puerto de los movimientos pendientes: dónde se guardan y cómo se resuelven."""

from typing import Protocol
from uuid import UUID

from app.dominio.movimiento_pendiente import (
    EstadoPendiente,
    MovimientoPendiente,
    PendienteConTarjeta,
)


class RepositorioPendientes(Protocol):
    def agregar_si_no_existe(self, pendiente: MovimientoPendiente) -> bool:
        """Guarda el pendiente salvo que ese movimiento de Fintoc ya exista (en cualquier estado).

        True si se guardó; False si ya estaba. Así un movimiento nunca se duplica, aunque
        lleguen a la vez el webhook y una sincronización manual.
        """
        ...

    def listar_pendientes(self, usuario_id: UUID) -> list[PendienteConTarjeta]:
        """Los pendientes por clasificar de ESA persona, el más reciente primero."""
        ...

    def buscar(self, usuario_id: UUID, pendiente_id: UUID) -> PendienteConTarjeta | None:
        """None si no existe o si su tarjeta pertenece a otra persona."""
        ...

    def cambiar_estado(
        self, pendiente_id: UUID, desde: EstadoPendiente, hacia: EstadoPendiente
    ) -> bool:
        """Cambia el estado solo si seguía en `desde`. False si otro llegó primero."""
        ...

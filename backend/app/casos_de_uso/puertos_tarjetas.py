"""Puerto del tarjetero: dónde se guardan las tarjetas y cómo se suman sus gastos."""

from datetime import date
from typing import Protocol
from uuid import UUID

from app.dominio.tarjeta import GastoDeTarjeta, Tarjeta


class RepositorioTarjetas(Protocol):
    def guardar_tarjeta(self, tarjeta: Tarjeta) -> None: ...

    def listar_tarjetas(self, usuario_id: UUID) -> list[Tarjeta]:
        """Las tarjetas de ESA persona, la más antigua primero."""
        ...

    def buscar_tarjeta(self, usuario_id: UUID, tarjeta_id: UUID) -> Tarjeta | None:
        """None si no existe o si pertenece a otra persona."""
        ...

    def eliminar_tarjeta(self, usuario_id: UUID, tarjeta_id: UUID) -> bool:
        """Borra la tarjeta y desvincula sus gastos (los gastos NO se borran).

        False si no existía o era de otra persona.
        """
        ...

    def gastado_en_tarjeta(
        self, usuario_id: UUID, tarjeta_id: UUID, desde: date, hasta: date
    ) -> int:
        """Suma de los gastos anotados contra esa tarjeta entre dos fechas (ambas incluidas)."""
        ...

    def ultimos_gastos(
        self, usuario_id: UUID, tarjeta_id: UUID, limite: int
    ) -> list[GastoDeTarjeta]:
        """Los gastos más recientes de esa tarjeta."""
        ...

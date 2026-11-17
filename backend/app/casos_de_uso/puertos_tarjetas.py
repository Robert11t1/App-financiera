"""Puerto del tarjetero: dónde se guardan las tarjetas y cómo se suman sus gastos."""

from datetime import date, datetime
from typing import Protocol
from uuid import UUID

from app.dominio.tarjeta import GastoDeTarjeta, IngresoDeTarjeta, Tarjeta, VinculoFintoc


class RepositorioTarjetas(Protocol):
    def guardar_tarjeta(self, tarjeta: Tarjeta) -> None: ...

    def listar_tarjetas(self, usuario_id: UUID) -> list[Tarjeta]:
        """Las tarjetas de ESA persona, la más antigua primero."""
        ...

    def buscar_tarjeta(self, usuario_id: UUID, tarjeta_id: UUID) -> Tarjeta | None:
        """None si no existe o si pertenece a otra persona."""
        ...

    def buscar_tarjeta_por_id(self, tarjeta_id: UUID) -> Tarjeta | None:
        """Sin mirar de quién es: solo para procesos internos (sincronización, webhook)."""
        ...

    def buscar_tarjeta_por_cuenta_fintoc(self, fintoc_account_id: str) -> Tarjeta | None:
        """La tarjeta vinculada a esa cuenta de Fintoc, o None."""
        ...

    def vincular_tarjeta(
        self,
        usuario_id: UUID,
        tarjeta_id: UUID,
        link_token_cifrado: str,
        fintoc_account_id: str,
        fecha_vinculacion: datetime,
    ) -> bool:
        """Marca la tarjeta como vinculada (solo si aún no lo estaba). False si no pudo."""
        ...

    def obtener_vinculo(self, tarjeta_id: UUID) -> VinculoFintoc | None:
        """El enlace (cifrado) de una tarjeta vinculada; None si no está vinculada."""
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

    def ingresado_en_tarjeta(
        self, usuario_id: UUID, tarjeta_id: UUID, desde: date, hasta: date
    ) -> int:
        """Suma de los ingresos confirmados contra esa tarjeta entre dos fechas (incluidas)."""
        ...

    def ultimos_ingresos(
        self, usuario_id: UUID, tarjeta_id: UUID, limite: int
    ) -> list[IngresoDeTarjeta]:
        """Los ingresos más recientes de esa tarjeta."""
        ...

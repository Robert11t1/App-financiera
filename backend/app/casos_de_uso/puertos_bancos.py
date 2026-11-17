"""Puertos de la conexión bancaria: dónde se guarda el enlace y quién consulta al banco."""

from datetime import date
from typing import Protocol
from uuid import UUID

from app.dominio.banco import CuentaBancaria, EnlaceFintoc, MovimientoBancario


class RepositorioEnlaces(Protocol):
    def guardar(self, usuario_id: UUID, link_token: str) -> None:
        """Guarda (o reemplaza) el enlace de esa persona."""
        ...

    def obtener(self, usuario_id: UUID) -> str | None:
        """El enlace en claro, o None si no hay. Nunca sale de la capa de casos de uso."""
        ...

    def eliminar(self, usuario_id: UUID) -> bool:
        """True si había un enlace y se borró."""
        ...


class ProveedorBancario(Protocol):
    def crear_intencion(self) -> str:
        """Pide al proveedor un widget_token para abrir su ventana de conexión."""
        ...

    def intercambiar(self, exchange_token: str) -> str:
        """Cambia el código de un solo uso que entrega el widget por el link_token permanente."""
        ...

    def intercambiar_con_cuentas(self, exchange_token: str) -> EnlaceFintoc:
        """Lo mismo que `intercambiar`, y además devuelve las cuentas que trae el link."""
        ...

    def listar_cuentas(self, link_token: str) -> list[CuentaBancaria]: ...

    def listar_movimientos(
        self, link_token: str, cuenta_id: str, desde: date | None = None
    ) -> list[MovimientoBancario]:
        """Los movimientos de la cuenta; con `desde`, solo los publicados desde ese día."""
        ...


class Cifrador(Protocol):
    """Cifra y descifra textos secretos (como el link_token) antes de guardarlos."""

    def cifrar(self, texto: str) -> str: ...

    def descifrar(self, cifrado: str) -> str: ...

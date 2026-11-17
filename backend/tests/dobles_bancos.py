"""Doble de prueba del banco: responde lo que la prueba le ordene, sin salir a Internet."""

from datetime import date

from app.dominio.banco import (
    BancoNoDisponible,
    CuentaBancaria,
    EnlaceBancarioInvalido,
    EnlaceFintoc,
    MovimientoBancario,
)

CUENTA = CuentaBancaria(
    id="acc_1",
    nombre="Cuenta corriente",
    numero_enmascarado="····1234",
    moneda="CLP",
    saldo=500000,
)
ABONO = MovimientoBancario("mov_1", date(2026, 10, 1), 1_000_000, "Sueldo octubre", "CLP")
CARGO = MovimientoBancario("mov_2", date(2026, 10, 2), -45_000, "Supermercado", "CLP")


class ProveedorBancarioFalso:
    def __init__(self) -> None:
        self.link_valido = "link_ok"
        self.caido = False
        self.cuentas = [CUENTA]
        self.movimientos = [ABONO, CARGO]
        self.consultas: list[str] = []
        self.exchange_valido = "exch_ok"
        self.exchanges_usados: list[str] = []
        self.intenciones = 0
        self.desdes: list[date | None] = []

    def crear_intencion(self) -> str:
        if self.caido:
            raise BancoNoDisponible("Fintoc no está disponible en este momento")
        self.intenciones += 1
        return "widget_token_prueba"

    def intercambiar(self, exchange_token: str) -> str:
        return self.intercambiar_con_cuentas(exchange_token).link_token

    def intercambiar_con_cuentas(self, exchange_token: str) -> EnlaceFintoc:
        if self.caido:
            raise BancoNoDisponible("Fintoc no está disponible en este momento")
        # Como en Fintoc, el código sirve una sola vez.
        if exchange_token != self.exchange_valido or exchange_token in self.exchanges_usados:
            raise EnlaceBancarioInvalido("El código del banco no es válido o ya se usó")
        self.exchanges_usados.append(exchange_token)
        return EnlaceFintoc(self.link_valido, list(self.cuentas))

    def _revisar(self, link_token: str) -> None:
        self.consultas.append(link_token)
        if self.caido:
            raise BancoNoDisponible("Fintoc no está disponible en este momento")
        if link_token != self.link_valido:
            raise EnlaceBancarioInvalido("Fintoc rechazó la solicitud")

    def listar_cuentas(self, link_token: str) -> list[CuentaBancaria]:
        self._revisar(link_token)
        return list(self.cuentas)

    def listar_movimientos(
        self, link_token: str, cuenta_id: str, desde: date | None = None
    ) -> list[MovimientoBancario]:
        self._revisar(link_token)
        self.desdes.append(desde)
        return list(self.movimientos)


class EnlacesEnMemoria:
    def __init__(self) -> None:
        self.datos: dict = {}

    def guardar(self, usuario_id, link_token: str) -> None:
        self.datos[usuario_id] = link_token

    def obtener(self, usuario_id):
        return self.datos.get(usuario_id)

    def eliminar(self, usuario_id) -> bool:
        return self.datos.pop(usuario_id, None) is not None

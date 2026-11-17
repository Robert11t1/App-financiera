"""Tarjetero: tarjetas de débito y crédito anotadas por la persona. Dominio puro.

La aplicación NUNCA guarda el número completo de una tarjeta ni su clave de seguridad (CVV):
solo los últimos 4 dígitos, para que la persona reconozca cuál es. Tampoco paga ni mueve
dinero: el cupo disponible y lo "por pagar" son estimaciones hechas con los gastos que la
propia persona anotó contra esa tarjeta.
"""

import calendar
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from enum import Enum
from uuid import UUID

from app.dominio.errores import TarjetaInvalida
from app.dominio.movimiento import MONTO_MAXIMO

TEXTO_MAXIMO = 40
MAXIMO_TARJETAS = 10
COLORES = ("azul", "verde", "naranjo", "morado", "rojo", "negro")


class TipoTarjeta(str, Enum):
    DEBITO = "debito"
    CREDITO = "credito"


@dataclass(frozen=True)
class Tarjeta:
    id: UUID
    usuario_id: UUID
    alias: str  # cómo la llama la persona: "Visa Falabella"
    banco: str
    tipo: TipoTarjeta
    ultimos4: str  # solo los últimos 4 dígitos
    color: str  # uno de COLORES
    cupo: int | None  # solo crédito, pesos chilenos enteros
    dia_pago: int | None  # solo crédito, día del mes (1 a 31)
    creada_en: datetime
    # Open Banking (Fintoc). El link_token cifrado NO vive aquí: el dominio no lo necesita.
    esta_vinculada: bool = False
    fecha_vinculacion: datetime | None = None  # el instante exacto en que se vinculó (UTC)
    fintoc_account_id: str | None = None  # id de la cuenta en Fintoc (no es un número de tarjeta)


@dataclass(frozen=True)
class GastoDeTarjeta:
    id: UUID
    monto: int
    categoria: str | None
    descripcion: str
    fecha: date


@dataclass(frozen=True)
class IngresoDeTarjeta:
    """Un abono confirmado por la persona que llegó a esta tarjeta/cuenta vía Open Banking."""

    id: UUID
    monto: int
    descripcion: str
    fecha: date


@dataclass(frozen=True)
class VinculoFintoc:
    """Lo necesario para consultar a Fintoc por una tarjeta. El link_token sigue CIFRADO."""

    tarjeta_id: UUID
    link_token_cifrado: str
    fintoc_account_id: str
    fecha_vinculacion: datetime


def _texto(valor: str, que: str) -> str:
    limpio = valor.strip()
    if not limpio:
        raise TarjetaInvalida(f"El {que} no puede estar vacío")
    if len(limpio) > TEXTO_MAXIMO:
        raise TarjetaInvalida(f"El {que} admite hasta {TEXTO_MAXIMO} caracteres")
    return limpio


def validar_alias(alias: str) -> str:
    return _texto(alias, "nombre de la tarjeta")


def validar_banco(banco: str) -> str:
    return _texto(banco, "banco")


def validar_tipo(tipo: object) -> TipoTarjeta:
    if not isinstance(tipo, TipoTarjeta):
        raise TarjetaInvalida("El tipo de tarjeta no es válido")
    return tipo


def validar_ultimos4(ultimos4: str) -> str:
    limpio = ultimos4.strip()
    if len(limpio) != 4 or not limpio.isascii() or not limpio.isdigit():
        raise TarjetaInvalida(
            "Anota solo los últimos 4 dígitos: nunca guardamos el número completo"
        )
    return limpio


def validar_color(color: str) -> str:
    if color not in COLORES:
        raise TarjetaInvalida("El color no es válido")
    return color


def validar_cupo(cupo: object, tipo: TipoTarjeta) -> int | None:
    if cupo is None:
        return None
    if tipo is TipoTarjeta.DEBITO:
        raise TarjetaInvalida("El cupo es solo para tarjetas de crédito")
    # bool es un int en Python (True == 1): se descarta a propósito.
    if isinstance(cupo, bool) or not isinstance(cupo, int):
        raise TarjetaInvalida("El cupo debe ser un número entero de pesos")
    if cupo <= 0:
        raise TarjetaInvalida("El cupo debe ser mayor que cero")
    if cupo > MONTO_MAXIMO:
        raise TarjetaInvalida("El cupo es demasiado grande")
    return cupo


def validar_dia_pago(dia: object, tipo: TipoTarjeta) -> int | None:
    if dia is None:
        return None
    if tipo is TipoTarjeta.DEBITO:
        raise TarjetaInvalida("La fecha de pago es solo para tarjetas de crédito")
    if isinstance(dia, bool) or not isinstance(dia, int):
        raise TarjetaInvalida("El día de pago debe ser un número entero")
    if not 1 <= dia <= 31:
        raise TarjetaInvalida("El día de pago debe estar entre 1 y 31")
    return dia


def _fecha_de_pago(anio: int, mes: int, dia_pago: int) -> date:
    """El día de pago de ese mes; si el mes es más corto (31 en febrero), el último día."""
    ultimo = calendar.monthrange(anio, mes)[1]
    return date(anio, mes, min(dia_pago, ultimo))


def proximo_pago(dia_pago: int, hoy: date) -> date:
    """La próxima fecha de pago, contando hoy si hoy es el día de pago."""
    este_mes = _fecha_de_pago(hoy.year, hoy.month, dia_pago)
    if este_mes >= hoy:
        return este_mes
    anio, mes = (hoy.year + 1, 1) if hoy.month == 12 else (hoy.year, hoy.month + 1)
    return _fecha_de_pago(anio, mes, dia_pago)


def inicio_del_ciclo(dia_pago: int, hoy: date) -> date:
    """El primer día de lo que aún está 'por pagar': el día siguiente al pago anterior."""
    siguiente = proximo_pago(dia_pago, hoy)
    if siguiente.month == 1:
        anio, mes = siguiente.year - 1, 12
    else:
        anio, mes = siguiente.year, siguiente.month - 1
    return _fecha_de_pago(anio, mes, dia_pago) + timedelta(days=1)

"""Movimientos que el banco informó (vía Fintoc) y que la persona aún debe clasificar.

Dominio puro. De cada movimiento solo se guarda lo imprescindible: monto, si entró o salió
dinero, cuándo, y el id que Fintoc le puso (para no registrarlo dos veces). NUNCA se guardan la
glosa, el nombre de la contraparte, el RUT ni números de cuenta o de tarjeta.
"""

from dataclasses import dataclass
from datetime import date, datetime
from enum import Enum
from uuid import UUID

from app.dominio.banco import MovimientoBancario
from app.dominio.movimiento import MONTO_MAXIMO
from app.dominio.reloj import ZONA_CHILE, a_utc


class TipoPendiente(str, Enum):
    INGRESO = "INGRESO"
    GASTO = "GASTO"


class EstadoPendiente(str, Enum):
    PENDIENTE = "PENDIENTE"
    CONFIRMADO = "CONFIRMADO"
    DESCARTADO = "DESCARTADO"


@dataclass(frozen=True)
class MovimientoPendiente:
    id: UUID
    tarjeta_id: UUID
    fintoc_movement_id: str
    monto: int  # siempre positivo, pesos chilenos enteros; el sentido lo da `tipo`
    tipo: TipoPendiente
    fecha: datetime  # UTC, tal como la informó el banco
    estado: EstadoPendiente = EstadoPendiente.PENDIENTE


@dataclass(frozen=True)
class PendienteConTarjeta:
    """Un pendiente más los datos de su tarjeta de origen, para mostrarlo en la lista."""

    pendiente: MovimientoPendiente
    tarjeta_alias: str
    tarjeta_ultimos4: str


def _es_solo_fecha(momento: datetime) -> bool:
    """Los bancos suelen informar solo el día: llega como medianoche exacta."""
    return (momento.hour, momento.minute, momento.second, momento.microsecond) == (0, 0, 0, 0)


def fecha_de_calendario(momento: datetime) -> date:
    """El día (calendario de Chile) al que corresponde un instante informado por el banco.

    Si el banco solo dio el día (medianoche UTC), ese ES el día: convertirlo a hora de Chile lo
    llevaría erróneamente al día anterior.
    """
    momento = a_utc(momento)
    if _es_solo_fecha(momento):
        return momento.date()
    return momento.astimezone(ZONA_CHILE).date()


def es_posterior_a_vinculacion(movimiento: datetime, fecha_vinculacion: datetime) -> bool:
    """False si el movimiento ocurrió ANTES de vincular la cuenta (se ignora: solo lo nuevo).

    Si el banco informó solo el día, se compara por día (un movimiento de hoy, vinculando hoy, es
    nuevo); si informó la hora, se compara el instante exacto.
    """
    movimiento = a_utc(movimiento)
    vinculacion = a_utc(fecha_vinculacion)
    if _es_solo_fecha(movimiento):
        return movimiento.date() >= vinculacion.astimezone(ZONA_CHILE).date()
    return movimiento >= vinculacion


def pendiente_desde_banco(
    movimiento: MovimientoBancario, tarjeta_id: UUID, nuevo_id: UUID
) -> MovimientoPendiente | None:
    """Convierte un movimiento del banco: amount > 0 es INGRESO, amount < 0 es GASTO (en positivo).

    Devuelve None para montos en cero, fuera de rango o sin id (no hay nada que clasificar).
    """
    if not movimiento.id or movimiento.monto == 0:
        return None
    monto = abs(movimiento.monto)
    if monto > MONTO_MAXIMO:
        return None
    momento = movimiento.fecha_hora or datetime.combine(movimiento.fecha, datetime.min.time())
    return MovimientoPendiente(
        id=nuevo_id,
        tarjeta_id=tarjeta_id,
        fintoc_movement_id=movimiento.id,
        monto=monto,
        tipo=TipoPendiente.INGRESO if movimiento.monto > 0 else TipoPendiente.GASTO,
        fecha=a_utc(momento),
    )

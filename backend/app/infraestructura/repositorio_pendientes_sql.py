"""Guarda los movimientos pendientes (tabla `movimientos_pendientes`) en una base SQL."""

from uuid import UUID

from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.dominio.movimiento_pendiente import (
    EstadoPendiente,
    MovimientoPendiente,
    PendienteConTarjeta,
)
from app.dominio.reloj import a_utc
from app.infraestructura.repositorio_tarjetas_sql import (
    MovimientoPendienteTabla,
    TarjetaTabla,
)


def _a_dominio(fila: MovimientoPendienteTabla) -> MovimientoPendiente:
    return MovimientoPendiente(
        id=fila.id,
        tarjeta_id=fila.tarjeta_id,
        fintoc_movement_id=fila.fintoc_movement_id,
        monto=int(fila.monto),
        tipo=fila.tipo,
        fecha=a_utc(fila.fecha),
        estado=fila.estado,
    )


def _con_tarjeta(fila: MovimientoPendienteTabla, tarjeta: TarjetaTabla) -> PendienteConTarjeta:
    return PendienteConTarjeta(
        pendiente=_a_dominio(fila),
        tarjeta_alias=tarjeta.alias,
        tarjeta_ultimos4=tarjeta.ultimos4,
    )


class RepositorioPendientesSQL:
    def __init__(self, sesion: Session) -> None:
        self._sesion = sesion

    def agregar_si_no_existe(self, pendiente: MovimientoPendiente) -> bool:
        existe = self._sesion.scalar(
            select(MovimientoPendienteTabla.id).where(
                MovimientoPendienteTabla.fintoc_movement_id == pendiente.fintoc_movement_id
            )
        )
        if existe is not None:
            return False
        try:
            self._sesion.add(
                MovimientoPendienteTabla(
                    id=pendiente.id,
                    tarjeta_id=pendiente.tarjeta_id,
                    fintoc_movement_id=pendiente.fintoc_movement_id,
                    monto=pendiente.monto,
                    tipo=pendiente.tipo,
                    fecha=pendiente.fecha,
                    estado=pendiente.estado,
                )
            )
            self._sesion.commit()
        except IntegrityError:
            # Otra petición lo guardó entre la revisión y el guardado: la base lo impide (unique).
            self._sesion.rollback()
            return False
        except Exception:
            self._sesion.rollback()
            raise
        return True

    def listar_pendientes(self, usuario_id: UUID) -> list[PendienteConTarjeta]:
        filas = self._sesion.execute(
            select(MovimientoPendienteTabla, TarjetaTabla)
            .join(TarjetaTabla, TarjetaTabla.id == MovimientoPendienteTabla.tarjeta_id)
            .where(
                TarjetaTabla.usuario_id == usuario_id,
                MovimientoPendienteTabla.estado == EstadoPendiente.PENDIENTE,
            )
            .order_by(MovimientoPendienteTabla.fecha.desc(), MovimientoPendienteTabla.id)
        )
        return [_con_tarjeta(p, t) for p, t in filas]

    def buscar(self, usuario_id: UUID, pendiente_id: UUID) -> PendienteConTarjeta | None:
        fila = self._sesion.execute(
            select(MovimientoPendienteTabla, TarjetaTabla)
            .join(TarjetaTabla, TarjetaTabla.id == MovimientoPendienteTabla.tarjeta_id)
            .where(
                MovimientoPendienteTabla.id == pendiente_id,
                TarjetaTabla.usuario_id == usuario_id,
            )
        ).first()
        return None if fila is None else _con_tarjeta(fila[0], fila[1])

    def cambiar_estado(
        self, pendiente_id: UUID, desde: EstadoPendiente, hacia: EstadoPendiente
    ) -> bool:
        try:
            resultado = self._sesion.execute(
                update(MovimientoPendienteTabla)
                .where(
                    MovimientoPendienteTabla.id == pendiente_id,
                    MovimientoPendienteTabla.estado == desde,
                )
                .values(estado=hacia)
            )
            self._sesion.commit()
        except Exception:
            self._sesion.rollback()
            raise
        return resultado.rowcount == 1

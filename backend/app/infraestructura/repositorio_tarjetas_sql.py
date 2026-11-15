"""Guarda las tarjetas del tarjetero en una base SQL.

La tabla `tarjetas` se define aquí mismo; modelos.py importa este archivo para que SQLAlchemy
(y Alembic) se enteren de que existe. Los gastos se vinculan a una tarjeta con la columna
`movimientos.tarjeta_id`, que se define junto a los movimientos.
"""

from datetime import date, datetime
from uuid import UUID

from sqlalchemy import (
    BigInteger,
    DateTime,
    ForeignKey,
    Integer,
    String,
    Uuid,
    delete,
    func,
    select,
    update,
)
from sqlalchemy.orm import Mapped, Session, mapped_column

from app.dominio.tarjeta import GastoDeTarjeta, Tarjeta, TipoTarjeta
from app.infraestructura.base_de_datos import Base
from app.infraestructura.repositorio_movimientos_sql import MovimientoTabla


class TarjetaTabla(Base):
    __tablename__ = "tarjetas"

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    usuario_id: Mapped[UUID] = mapped_column(ForeignKey("usuarios.id"), index=True)
    alias: Mapped[str] = mapped_column(String(40))
    banco: Mapped[str] = mapped_column(String(40))
    tipo: Mapped[str] = mapped_column(String(10))
    ultimos4: Mapped[str] = mapped_column(String(4))
    color: Mapped[str] = mapped_column(String(12))
    cupo: Mapped[int | None] = mapped_column(BigInteger, nullable=True)
    dia_pago: Mapped[int | None] = mapped_column(Integer, nullable=True)
    creada_en: Mapped[datetime] = mapped_column(DateTime(timezone=True))


def _a_dominio(fila: TarjetaTabla) -> Tarjeta:
    return Tarjeta(
        id=fila.id,
        usuario_id=fila.usuario_id,
        alias=fila.alias,
        banco=fila.banco,
        tipo=TipoTarjeta(fila.tipo),
        ultimos4=fila.ultimos4,
        color=fila.color,
        cupo=fila.cupo,
        dia_pago=fila.dia_pago,
        creada_en=fila.creada_en,
    )


class RepositorioTarjetasSQL:
    def __init__(self, sesion: Session) -> None:
        self._sesion = sesion

    def guardar_tarjeta(self, tarjeta: Tarjeta) -> None:
        try:
            self._sesion.add(
                TarjetaTabla(
                    id=tarjeta.id,
                    usuario_id=tarjeta.usuario_id,
                    alias=tarjeta.alias,
                    banco=tarjeta.banco,
                    tipo=tarjeta.tipo.value,
                    ultimos4=tarjeta.ultimos4,
                    color=tarjeta.color,
                    cupo=tarjeta.cupo,
                    dia_pago=tarjeta.dia_pago,
                    creada_en=tarjeta.creada_en,
                )
            )
            self._sesion.commit()
        except Exception:
            self._sesion.rollback()
            raise

    def listar_tarjetas(self, usuario_id: UUID) -> list[Tarjeta]:
        filas = self._sesion.scalars(
            select(TarjetaTabla)
            .where(TarjetaTabla.usuario_id == usuario_id)
            .order_by(TarjetaTabla.creada_en.asc())
        )
        return [_a_dominio(fila) for fila in filas]

    def buscar_tarjeta(self, usuario_id: UUID, tarjeta_id: UUID) -> Tarjeta | None:
        fila = self._sesion.get(TarjetaTabla, tarjeta_id)
        if fila is None or fila.usuario_id != usuario_id:
            return None
        return _a_dominio(fila)

    def eliminar_tarjeta(self, usuario_id: UUID, tarjeta_id: UUID) -> bool:
        if self.buscar_tarjeta(usuario_id, tarjeta_id) is None:
            return False
        try:
            # Los gastos se conservan, solo dejan de apuntar a la tarjeta borrada.
            self._sesion.execute(
                update(MovimientoTabla)
                .where(
                    MovimientoTabla.usuario_id == usuario_id,
                    MovimientoTabla.tarjeta_id == tarjeta_id,
                )
                .values(tarjeta_id=None)
            )
            self._sesion.execute(delete(TarjetaTabla).where(TarjetaTabla.id == tarjeta_id))
            self._sesion.commit()  # las dos cosas juntas: o se hace todo o nada
        except Exception:
            self._sesion.rollback()
            raise
        return True

    def gastado_en_tarjeta(
        self, usuario_id: UUID, tarjeta_id: UUID, desde: date, hasta: date
    ) -> int:
        total = self._sesion.scalar(
            select(func.coalesce(func.sum(MovimientoTabla.monto), 0)).where(
                MovimientoTabla.usuario_id == usuario_id,
                MovimientoTabla.tarjeta_id == tarjeta_id,
                MovimientoTabla.tipo == "gasto",
                MovimientoTabla.fecha >= desde,
                MovimientoTabla.fecha <= hasta,
            )
        )
        return int(total or 0)

    def ultimos_gastos(
        self, usuario_id: UUID, tarjeta_id: UUID, limite: int
    ) -> list[GastoDeTarjeta]:
        filas = self._sesion.scalars(
            select(MovimientoTabla)
            .where(
                MovimientoTabla.usuario_id == usuario_id,
                MovimientoTabla.tarjeta_id == tarjeta_id,
                MovimientoTabla.tipo == "gasto",
            )
            .order_by(MovimientoTabla.fecha.desc(), MovimientoTabla.creado_en.desc())
            .limit(limite)
        )
        return [
            GastoDeTarjeta(
                id=f.id,
                monto=f.monto,
                categoria=f.categoria,
                descripcion=f.descripcion,
                fecha=f.fecha,
            )
            for f in filas
        ]

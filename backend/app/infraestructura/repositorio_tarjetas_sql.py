"""Guarda las tarjetas del tarjetero en una base SQL.

La tabla `tarjetas` se define aquí mismo; modelos.py importa este archivo para que SQLAlchemy
(y Alembic) se enteren de que existe. Los gastos se vinculan a una tarjeta con la columna
`movimientos.tarjeta_id`, que se define junto a los movimientos.
"""

from datetime import date, datetime
from uuid import UUID

from sqlalchemy import (
    BigInteger,
    Boolean,
    CheckConstraint,
    DateTime,
    Enum,
    ForeignKey,
    Integer,
    String,
    Uuid,
    delete,
    false,
    func,
    select,
    update,
)
from sqlalchemy.orm import Mapped, Session, mapped_column

from app.dominio.movimiento_pendiente import EstadoPendiente, TipoPendiente
from app.dominio.reloj import a_utc
from app.dominio.tarjeta import (
    GastoDeTarjeta,
    IngresoDeTarjeta,
    Tarjeta,
    TipoTarjeta,
    VinculoFintoc,
)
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
    # --- Open Banking (Fintoc) ---
    # Regla de seguridad: aquí NUNCA va un número de tarjeta, un RUT ni credenciales del banco.
    # Solo el link_token CIFRADO (Fernet), el id de la cuenta en Fintoc y el momento exacto
    # en que se vinculó (desde ahí, y solo desde ahí, se leen los movimientos).
    esta_vinculada: Mapped[bool] = mapped_column(
        Boolean, default=False, server_default=false(), nullable=False
    )
    fecha_vinculacion: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    link_token_cifrado: Mapped[str | None] = mapped_column(String(500), nullable=True)
    # unique: una cuenta de Fintoc se vincula a una sola tarjeta (y el webhook la encuentra).
    fintoc_account_id: Mapped[str | None] = mapped_column(
        String(100), nullable=True, unique=True, index=True
    )


class MovimientoPendienteTabla(Base):
    """Movimientos que Fintoc informó y que la persona todavía debe clasificar.

    Se define aquí (junto a `tarjetas`) porque depende de ella y al borrar una tarjeta se borran
    también sus pendientes. Guarda solo lo imprescindible: nada de glosas, RUT ni cuentas.
    """

    __tablename__ = "movimientos_pendientes"
    __table_args__ = (CheckConstraint("monto > 0", name="movimientos_pendientes_monto_positivo"),)

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True)
    tarjeta_id: Mapped[UUID] = mapped_column(ForeignKey("tarjetas.id"), index=True)
    # unique: si Fintoc repite un movimiento (webhook + sincronización), no se duplica.
    fintoc_movement_id: Mapped[str] = mapped_column(String(100), unique=True)
    monto: Mapped[int] = mapped_column(BigInteger)
    tipo: Mapped[TipoPendiente] = mapped_column(
        Enum(TipoPendiente, native_enum=False, length=10)
    )
    fecha: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    estado: Mapped[EstadoPendiente] = mapped_column(
        Enum(EstadoPendiente, native_enum=False, length=12), index=True
    )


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
        creada_en=a_utc(fila.creada_en),
        esta_vinculada=bool(fila.esta_vinculada),
        fecha_vinculacion=(
            None if fila.fecha_vinculacion is None else a_utc(fila.fecha_vinculacion)
        ),
        fintoc_account_id=fila.fintoc_account_id,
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
                    esta_vinculada=tarjeta.esta_vinculada,
                    fecha_vinculacion=tarjeta.fecha_vinculacion,
                    fintoc_account_id=tarjeta.fintoc_account_id,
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

    def buscar_tarjeta_por_id(self, tarjeta_id: UUID) -> Tarjeta | None:
        fila = self._sesion.get(TarjetaTabla, tarjeta_id)
        return None if fila is None else _a_dominio(fila)

    def buscar_tarjeta_por_cuenta_fintoc(self, fintoc_account_id: str) -> Tarjeta | None:
        fila = self._sesion.scalars(
            select(TarjetaTabla).where(TarjetaTabla.fintoc_account_id == fintoc_account_id)
        ).first()
        return None if fila is None else _a_dominio(fila)

    def vincular_tarjeta(
        self,
        usuario_id: UUID,
        tarjeta_id: UUID,
        link_token_cifrado: str,
        fintoc_account_id: str,
        fecha_vinculacion: datetime,
    ) -> bool:
        try:
            # "AND NOT esta_vinculada": si dos peticiones llegan a la vez, solo una gana.
            resultado = self._sesion.execute(
                update(TarjetaTabla)
                .where(
                    TarjetaTabla.id == tarjeta_id,
                    TarjetaTabla.usuario_id == usuario_id,
                    TarjetaTabla.esta_vinculada.is_(False),
                )
                .values(
                    esta_vinculada=True,
                    fecha_vinculacion=fecha_vinculacion,
                    link_token_cifrado=link_token_cifrado,
                    fintoc_account_id=fintoc_account_id,
                )
            )
            self._sesion.commit()
        except Exception:
            self._sesion.rollback()
            raise
        return resultado.rowcount == 1

    def obtener_vinculo(self, tarjeta_id: UUID) -> VinculoFintoc | None:
        fila = self._sesion.get(TarjetaTabla, tarjeta_id)
        if (
            fila is None
            or not fila.esta_vinculada
            or not fila.link_token_cifrado
            or not fila.fintoc_account_id
            or fila.fecha_vinculacion is None
        ):
            return None
        return VinculoFintoc(
            tarjeta_id=fila.id,
            link_token_cifrado=fila.link_token_cifrado,
            fintoc_account_id=fila.fintoc_account_id,
            fecha_vinculacion=a_utc(fila.fecha_vinculacion),
        )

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
            # Lo que seguía esperando clasificación se va con la tarjeta (y con su enlace).
            self._sesion.execute(
                delete(MovimientoPendienteTabla).where(
                    MovimientoPendienteTabla.tarjeta_id == tarjeta_id
                )
            )
            self._sesion.execute(delete(TarjetaTabla).where(TarjetaTabla.id == tarjeta_id))
            self._sesion.commit()  # todo junto: o se hace todo o nada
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

    def ingresado_en_tarjeta(
        self, usuario_id: UUID, tarjeta_id: UUID, desde: date, hasta: date
    ) -> int:
        total = self._sesion.scalar(
            select(func.coalesce(func.sum(MovimientoTabla.monto), 0)).where(
                MovimientoTabla.usuario_id == usuario_id,
                MovimientoTabla.tarjeta_id == tarjeta_id,
                MovimientoTabla.tipo == "ingreso",
                MovimientoTabla.fecha >= desde,
                MovimientoTabla.fecha <= hasta,
            )
        )
        return int(total or 0)

    def ultimos_ingresos(
        self, usuario_id: UUID, tarjeta_id: UUID, limite: int
    ) -> list[IngresoDeTarjeta]:
        filas = self._sesion.scalars(
            select(MovimientoTabla)
            .where(
                MovimientoTabla.usuario_id == usuario_id,
                MovimientoTabla.tarjeta_id == tarjeta_id,
                MovimientoTabla.tipo == "ingreso",
            )
            .order_by(MovimientoTabla.fecha.desc(), MovimientoTabla.creado_en.desc())
            .limit(limite)
        )
        return [
            IngresoDeTarjeta(id=f.id, monto=f.monto, descripcion=f.descripcion, fecha=f.fecha)
            for f in filas
        ]

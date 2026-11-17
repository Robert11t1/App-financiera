"""Casos de uso del tarjetero: tarjetas, cupo, fecha de pago y gasto por tarjeta."""

from dataclasses import dataclass
from datetime import date, datetime, timezone
from uuid import UUID, uuid4

from app.casos_de_uso.puertos_tarjetas import RepositorioTarjetas
from app.dominio.errores import TarjetaInvalida, TarjetaNoEncontrada
from app.dominio.reloj import hoy_en_chile
from app.dominio.tarjeta import (
    MAXIMO_TARJETAS,
    GastoDeTarjeta,
    IngresoDeTarjeta,
    Tarjeta,
    TipoTarjeta,
    inicio_del_ciclo,
    proximo_pago,
    validar_alias,
    validar_banco,
    validar_color,
    validar_cupo,
    validar_dia_pago,
    validar_tipo,
    validar_ultimos4,
)

GASTOS_EN_DETALLE = 30


@dataclass(frozen=True)
class ResumenTarjeta:
    tarjeta: Tarjeta
    gastado_mes: int  # gastos anotados con esta tarjeta en el mes calendario de hoy
    por_pagar: int | None  # crédito con fecha de pago: gastos desde el último pago
    cupo_disponible: int | None  # crédito con cupo y fecha de pago: cupo - por_pagar (estimado)
    proximo_pago: date | None
    dias_para_pago: int | None
    ingresado_mes: int = 0  # ingresos confirmados que llegaron a esta tarjeta/cuenta este mes


@dataclass(frozen=True)
class DetalleTarjeta:
    resumen: ResumenTarjeta
    gastos: list[GastoDeTarjeta]
    ingresos: list[IngresoDeTarjeta]


def crear_tarjeta(
    usuario_id: UUID,
    alias: str,
    banco: str,
    tipo: TipoTarjeta,
    ultimos4: str,
    color: str,
    cupo: int | None,
    dia_pago: int | None,
    repositorio: RepositorioTarjetas,
    hoy: date | None = None,
) -> ResumenTarjeta:
    if len(repositorio.listar_tarjetas(usuario_id)) >= MAXIMO_TARJETAS:
        raise TarjetaInvalida(f"Puedes guardar hasta {MAXIMO_TARJETAS} tarjetas")
    tipo = validar_tipo(tipo)
    ahora = datetime.now(timezone.utc)
    tarjeta = Tarjeta(
        id=uuid4(),
        usuario_id=usuario_id,
        alias=validar_alias(alias),
        banco=validar_banco(banco),
        tipo=tipo,
        ultimos4=validar_ultimos4(ultimos4),
        color=validar_color(color),
        cupo=validar_cupo(cupo, tipo),
        dia_pago=validar_dia_pago(dia_pago, tipo),
        creada_en=ahora,
    )
    repositorio.guardar_tarjeta(tarjeta)
    return _resumir(tarjeta, repositorio, hoy or hoy_en_chile(ahora))


def _resumir(tarjeta: Tarjeta, repositorio: RepositorioTarjetas, hoy: date) -> ResumenTarjeta:
    gastado_mes = repositorio.gastado_en_tarjeta(
        tarjeta.usuario_id, tarjeta.id, hoy.replace(day=1), hoy
    )
    ingresado_mes = repositorio.ingresado_en_tarjeta(
        tarjeta.usuario_id, tarjeta.id, hoy.replace(day=1), hoy
    )
    if tarjeta.dia_pago is None:
        return ResumenTarjeta(tarjeta, gastado_mes, None, None, None, None, ingresado_mes)
    proximo = proximo_pago(tarjeta.dia_pago, hoy)
    por_pagar = repositorio.gastado_en_tarjeta(
        tarjeta.usuario_id, tarjeta.id, inicio_del_ciclo(tarjeta.dia_pago, hoy), hoy
    )
    disponible = None if tarjeta.cupo is None else tarjeta.cupo - por_pagar
    return ResumenTarjeta(
        tarjeta, gastado_mes, por_pagar, disponible, proximo, (proximo - hoy).days, ingresado_mes
    )


def listar_tarjetas(
    usuario_id: UUID, repositorio: RepositorioTarjetas, hoy: date | None = None
) -> list[ResumenTarjeta]:
    hoy = hoy or hoy_en_chile()
    return [_resumir(t, repositorio, hoy) for t in repositorio.listar_tarjetas(usuario_id)]


def obtener_tarjeta(
    usuario_id: UUID, tarjeta_id: UUID, repositorio: RepositorioTarjetas, hoy: date | None = None
) -> DetalleTarjeta:
    tarjeta = repositorio.buscar_tarjeta(usuario_id, tarjeta_id)
    if tarjeta is None:
        raise TarjetaNoEncontrada("No existe esa tarjeta")
    return DetalleTarjeta(
        resumen=_resumir(tarjeta, repositorio, hoy or hoy_en_chile()),
        gastos=repositorio.ultimos_gastos(usuario_id, tarjeta_id, GASTOS_EN_DETALLE),
        ingresos=repositorio.ultimos_ingresos(usuario_id, tarjeta_id, GASTOS_EN_DETALLE),
    )


def eliminar_tarjeta(
    usuario_id: UUID, tarjeta_id: UUID, repositorio: RepositorioTarjetas
) -> None:
    if not repositorio.eliminar_tarjeta(usuario_id, tarjeta_id):
        raise TarjetaNoEncontrada("No existe esa tarjeta")

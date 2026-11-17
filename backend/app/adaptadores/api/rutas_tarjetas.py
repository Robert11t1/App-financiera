"""Adaptador HTTP del tarjetero. Todas las rutas exigen token.

La aplicación no guarda números completos de tarjeta ni claves de seguridad, y tampoco
paga ni mueve dinero: solo lleva la cuenta de lo que la persona anota.
"""

from datetime import date, datetime
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, Field

from app.adaptadores.api.dependencias_auth import obtener_usuario_actual_id
from app.adaptadores.api.dependencias_tarjetas import obtener_repositorio_tarjetas
from app.casos_de_uso.puertos_tarjetas import RepositorioTarjetas
from app.casos_de_uso.tarjetas import (
    DetalleTarjeta,
    ResumenTarjeta,
    crear_tarjeta,
    eliminar_tarjeta,
    listar_tarjetas,
    obtener_tarjeta,
)
from app.dominio.errores import TarjetaInvalida, TarjetaNoEncontrada
from app.dominio.tarjeta import TipoTarjeta

router = APIRouter(prefix="/tarjetas")

UsuarioActual = Annotated[UUID, Depends(obtener_usuario_actual_id)]
Repositorio = Annotated[RepositorioTarjetas, Depends(obtener_repositorio_tarjetas)]

_RESPUESTAS = {
    401: {"description": "Falta el token o es inválido o está vencido"},
    422: {"description": "Los datos no cumplen las reglas (nombre, 4 dígitos, cupo...)"},
}
_NO_ENCONTRADA = {404: {"description": "No existe esa tarjeta (o es de otra persona)"}}

# strict=True: rechaza "1000" y 1000.5; solo acepta enteros. Los topes reales viven en el dominio.
Cupo = Annotated[int, Field(strict=True, gt=0, le=1_000_000_000)]
DiaPago = Annotated[int, Field(strict=True, ge=1, le=31)]
Texto = Annotated[str, Field(min_length=1, max_length=40)]
# Solo 4 dígitos: así un número completo ni siquiera llega al dominio.
Ultimos4 = Annotated[str, Field(pattern=r"^\d{4}$")]


class SolicitudTarjeta(BaseModel):
    alias: Texto
    banco: Texto
    tipo: TipoTarjeta
    ultimos4: Ultimos4
    color: str = "azul"
    cupo: Cupo | None = None  # solo crédito
    dia_pago: DiaPago | None = None  # solo crédito


class RespuestaTarjeta(BaseModel):
    id: UUID
    alias: str
    banco: str
    tipo: TipoTarjeta
    ultimos4: str
    color: str
    cupo: int | None
    dia_pago: int | None
    gastado_mes: int
    por_pagar: int | None
    cupo_disponible: int | None
    proximo_pago: date | None
    dias_para_pago: int | None
    # Open Banking: el link_token y el id de cuenta nunca salen del servidor.
    esta_vinculada: bool = False
    fecha_vinculacion: datetime | None = None
    ingresado_mes: int = 0  # ingresos confirmados que llegaron a esta tarjeta este mes


class RespuestaGastoDeTarjeta(BaseModel):
    id: UUID
    monto: int
    categoria: str | None
    descripcion: str
    fecha: date


class RespuestaIngresoDeTarjeta(BaseModel):
    id: UUID
    monto: int
    descripcion: str
    fecha: date


class RespuestaDetalleTarjeta(RespuestaTarjeta):
    gastos: list[RespuestaGastoDeTarjeta]
    ingresos: list[RespuestaIngresoDeTarjeta] = []


def _a_respuesta(resumen: ResumenTarjeta) -> RespuestaTarjeta:
    t = resumen.tarjeta
    return RespuestaTarjeta(
        id=t.id,
        alias=t.alias,
        banco=t.banco,
        tipo=t.tipo,
        ultimos4=t.ultimos4,
        color=t.color,
        cupo=t.cupo,
        dia_pago=t.dia_pago,
        gastado_mes=resumen.gastado_mes,
        por_pagar=resumen.por_pagar,
        cupo_disponible=resumen.cupo_disponible,
        proximo_pago=resumen.proximo_pago,
        dias_para_pago=resumen.dias_para_pago,
        esta_vinculada=t.esta_vinculada,
        fecha_vinculacion=t.fecha_vinculacion,
        ingresado_mes=resumen.ingresado_mes,
    )


def _a_detalle(detalle: DetalleTarjeta) -> RespuestaDetalleTarjeta:
    base = _a_respuesta(detalle.resumen)
    return RespuestaDetalleTarjeta(
        **base.model_dump(),
        gastos=[
            RespuestaGastoDeTarjeta(
                id=g.id,
                monto=g.monto,
                categoria=g.categoria,
                descripcion=g.descripcion,
                fecha=g.fecha,
            )
            for g in detalle.gastos
        ],
        ingresos=[
            RespuestaIngresoDeTarjeta(
                id=i.id, monto=i.monto, descripcion=i.descripcion, fecha=i.fecha
            )
            for i in detalle.ingresos
        ],
    )


@router.post("", response_model=RespuestaTarjeta, status_code=201, responses=_RESPUESTAS)
def post_tarjeta(
    solicitud: SolicitudTarjeta, usuario_id: UsuarioActual, repositorio: Repositorio
) -> RespuestaTarjeta:
    """Guarda una tarjeta (solo 4 dígitos); si es de crédito, también su cupo y día de pago."""
    try:
        resumen = crear_tarjeta(
            usuario_id,
            solicitud.alias,
            solicitud.banco,
            solicitud.tipo,
            solicitud.ultimos4,
            solicitud.color,
            solicitud.cupo,
            solicitud.dia_pago,
            repositorio,
        )
    except TarjetaInvalida as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    return _a_respuesta(resumen)


@router.get("", response_model=list[RespuestaTarjeta], responses={401: _RESPUESTAS[401]})
def get_tarjetas(usuario_id: UsuarioActual, repositorio: Repositorio) -> list[RespuestaTarjeta]:
    """Tus tarjetas con lo gastado en el mes y, en las de crédito, lo por pagar y el cupo."""
    return [_a_respuesta(r) for r in listar_tarjetas(usuario_id, repositorio)]


@router.get(
    "/{tarjeta_id}",
    response_model=RespuestaDetalleTarjeta,
    responses={401: _RESPUESTAS[401], **_NO_ENCONTRADA},
)
def get_tarjeta(
    tarjeta_id: UUID, usuario_id: UsuarioActual, repositorio: Repositorio
) -> RespuestaDetalleTarjeta:
    """Una tarjeta con sus últimos gastos."""
    try:
        return _a_detalle(obtener_tarjeta(usuario_id, tarjeta_id, repositorio))
    except TarjetaNoEncontrada as error:
        raise HTTPException(status_code=404, detail=str(error)) from error


@router.delete(
    "/{tarjeta_id}",
    status_code=204,
    responses={401: _RESPUESTAS[401], **_NO_ENCONTRADA},
)
def delete_tarjeta(
    tarjeta_id: UUID, usuario_id: UsuarioActual, repositorio: Repositorio
) -> Response:
    """Borra una tarjeta tuya. Sus gastos se conservan, solo dejan de estar vinculados a ella."""
    try:
        eliminar_tarjeta(usuario_id, tarjeta_id, repositorio)
    except TarjetaNoEncontrada as error:
        raise HTTPException(status_code=404, detail=str(error)) from error
    return Response(status_code=204)

"""Open Banking con Fintoc: vincular una tarjeta, sincronizar y clasificar movimientos.

Las rutas de personas exigen token. `/webhooks/fintoc` NO lo exige (Fintoc no tiene cuenta aquí):
se protege comprobando la firma HMAC de cada evento.
"""

import json
from datetime import date, datetime
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Request
from pydantic import BaseModel, Field

from app.adaptadores.api.dependencias_auth import obtener_usuario_actual_id
from app.adaptadores.api.dependencias_bancos import obtener_proveedor_bancario
from app.adaptadores.api.dependencias_fintoc import (
    obtener_cifrador_link_token,
    obtener_repositorio_pendientes,
    obtener_secreto_webhook,
)
from app.adaptadores.api.dependencias_movimientos import obtener_repositorio_movimientos
from app.adaptadores.api.dependencias_tarjetas import obtener_repositorio_tarjetas
from app.casos_de_uso.fintoc_service import (
    ResultadoSincronizacion,
    recibir_evento_de_cuenta,
    sincronizar_tarjeta_de_usuario,
    vincular_tarjeta_fintoc,
)
from app.casos_de_uso.movimientos_pendientes import (
    confirmar_movimiento_pendiente,
    descartar_movimiento_pendiente,
    listar_movimientos_pendientes,
)
from app.casos_de_uso.puertos import RepositorioMovimientos
from app.casos_de_uso.puertos_bancos import Cifrador, ProveedorBancario
from app.casos_de_uso.puertos_pendientes import RepositorioPendientes
from app.casos_de_uso.puertos_tarjetas import RepositorioTarjetas
from app.configuracion import fintoc_public_key
from app.dominio.banco import BancoNoDisponible, EnlaceBancarioInvalido
from app.dominio.categorias import Categoria
from app.dominio.errores import (
    MovimientoInvalido,
    MovimientoPendienteNoEncontrado,
    MovimientoPendienteYaResuelto,
    TarjetaNoEncontrada,
    TarjetaNoVinculada,
    TarjetaYaVinculada,
)
from app.dominio.movimiento_pendiente import PendienteConTarjeta, fecha_de_calendario
from app.infraestructura.webhook_fintoc import (
    CABECERA_FIRMA,
    EVENTOS_DE_MOVIMIENTOS,
    cuenta_del_evento,
    firma_valida,
    movimientos_del_evento,
)

router = APIRouter()

UsuarioActual = Annotated[UUID, Depends(obtener_usuario_actual_id)]
Tarjetas = Annotated[RepositorioTarjetas, Depends(obtener_repositorio_tarjetas)]
Pendientes = Annotated[RepositorioPendientes, Depends(obtener_repositorio_pendientes)]
Movimientos = Annotated[RepositorioMovimientos, Depends(obtener_repositorio_movimientos)]
Proveedor = Annotated[ProveedorBancario, Depends(obtener_proveedor_bancario)]
CifradorDep = Annotated[Cifrador, Depends(obtener_cifrador_link_token)]

MAXIMO_CUERPO_WEBHOOK = 1_000_000  # 1 MB: un evento real pesa unos pocos KB

_RESPUESTAS = {
    401: {"description": "Falta el token o es inválido o está vencido"},
    404: {"description": "No existe esa tarjeta o ese movimiento (o es de otra persona)"},
    409: {"description": "Estado incompatible (ya vinculada, sin vincular, ya clasificado)"},
    422: {"description": "Datos inválidos o Fintoc no reconoce el código"},
    502: {"description": "Fintoc no respondió"},
    503: {"description": "Open Banking no está configurado en el servidor"},
}


class SolicitudVinculacion(BaseModel):
    exchange_token: Annotated[str, Field(min_length=1, max_length=200)]


class RespuestaIntencionFintoc(BaseModel):
    widget_token: str
    public_key: str | None = None


class RespuestaVinculacion(BaseModel):
    tarjeta_id: UUID
    esta_vinculada: bool
    fecha_vinculacion: datetime | None


class RespuestaSincronizacion(BaseModel):
    nuevos: int
    anteriores_ignorados: int
    ya_registrados: int


class RespuestaPendiente(BaseModel):
    id: UUID
    tarjeta_id: UUID
    tarjeta_alias: str
    tarjeta_ultimos4: str
    monto: int
    tipo: Literal["INGRESO", "GASTO"]
    fecha: date  # el día que informó el banco
    estado: Literal["PENDIENTE", "CONFIRMADO", "DESCARTADO"]


class SolicitudConfirmacion(BaseModel):
    """Lo que la persona completa: la descripción (ingreso) o la categoría (gasto)."""

    descripcion: Annotated[str, Field(max_length=200)] | None = None
    categoria: Categoria | None = None


class RespuestaConfirmacion(BaseModel):
    id: UUID  # el ingreso o gasto definitivo que se creó
    tipo: Literal["ingreso", "gasto"]
    monto: int
    fecha: date
    descripcion: str
    categoria: Categoria | None


def _error_http(error: Exception) -> HTTPException:
    if isinstance(error, TarjetaNoEncontrada | MovimientoPendienteNoEncontrado):
        return HTTPException(404, str(error))
    if isinstance(
        error, TarjetaYaVinculada | TarjetaNoVinculada | MovimientoPendienteYaResuelto
    ):
        return HTTPException(409, str(error))
    if isinstance(error, EnlaceBancarioInvalido | MovimientoInvalido):
        return HTTPException(422, str(error))
    return HTTPException(502, str(error))  # BancoNoDisponible


_ERRORES = (
    TarjetaNoEncontrada,
    TarjetaYaVinculada,
    TarjetaNoVinculada,
    EnlaceBancarioInvalido,
    BancoNoDisponible,
    MovimientoPendienteNoEncontrado,
    MovimientoPendienteYaResuelto,
    MovimientoInvalido,
)


def _sincronizacion(r: ResultadoSincronizacion) -> RespuestaSincronizacion:
    return RespuestaSincronizacion(
        nuevos=r.nuevos,
        anteriores_ignorados=r.anteriores_ignorados,
        ya_registrados=r.ya_registrados,
    )


def _pendiente(p: PendienteConTarjeta) -> RespuestaPendiente:
    m = p.pendiente
    return RespuestaPendiente(
        id=m.id,
        tarjeta_id=m.tarjeta_id,
        tarjeta_alias=p.tarjeta_alias,
        tarjeta_ultimos4=p.tarjeta_ultimos4,
        monto=m.monto,
        tipo=m.tipo.value,
        fecha=fecha_de_calendario(m.fecha),
        estado=m.estado.value,
    )


@router.post(
    "/tarjetas/intencion-fintoc",
    response_model=RespuestaIntencionFintoc,
    responses=_RESPUESTAS,
)
def post_intencion_fintoc(
    usuario_id: UsuarioActual,
    proveedor: Proveedor,
) -> RespuestaIntencionFintoc:
    """Crea un Link Intent en Fintoc (`POST /v1/link_intents`) para que el widget muestre los bancos."""
    try:
        widget_token = proveedor.crear_intencion()
    except _ERRORES as error:
        raise _error_http(error) from error
    return RespuestaIntencionFintoc(
        widget_token=widget_token,
        public_key=fintoc_public_key(),
    )


@router.post(
    "/tarjetas/{tarjeta_id}/vincular-fintoc",
    response_model=RespuestaVinculacion,
    responses=_RESPUESTAS,
)
def post_vincular_fintoc(
    tarjeta_id: UUID,
    solicitud: SolicitudVinculacion,
    usuario_id: UsuarioActual,
    tarjetas: Tarjetas,
    proveedor: Proveedor,
    cifrador: CifradorDep,
) -> RespuestaVinculacion:
    """Completa la vinculación: cambia el exchange_token del widget por el link_token (que se
    guarda CIFRADO) y fija desde cuándo se leen los movimientos."""
    try:
        tarjeta = vincular_tarjeta_fintoc(
            usuario_id, tarjeta_id, solicitud.exchange_token, tarjetas, proveedor, cifrador
        )
    except _ERRORES as error:
        raise _error_http(error) from error
    return RespuestaVinculacion(
        tarjeta_id=tarjeta.id,
        esta_vinculada=tarjeta.esta_vinculada,
        fecha_vinculacion=tarjeta.fecha_vinculacion,
    )


@router.post(
    "/tarjetas/{tarjeta_id}/sincronizar",
    response_model=RespuestaSincronizacion,
    responses=_RESPUESTAS,
)
def post_sincronizar(
    tarjeta_id: UUID,
    usuario_id: UsuarioActual,
    tarjetas: Tarjetas,
    pendientes: Pendientes,
    proveedor: Proveedor,
    cifrador: CifradorDep,
) -> RespuestaSincronizacion:
    """Consulta ahora mismo a Fintoc los movimientos nuevos de la tarjeta vinculada."""
    try:
        resultado = sincronizar_tarjeta_de_usuario(
            usuario_id, tarjeta_id, tarjetas, pendientes, proveedor, cifrador
        )
    except _ERRORES as error:
        raise _error_http(error) from error
    return _sincronizacion(resultado)


@router.get(
    "/movimientos-pendientes",
    response_model=list[RespuestaPendiente],
    responses={401: _RESPUESTAS[401]},
)
def get_movimientos_pendientes(
    usuario_id: UsuarioActual, pendientes: Pendientes
) -> list[RespuestaPendiente]:
    """Los movimientos del banco que esperan que los clasifiques (el más reciente primero)."""
    return [_pendiente(p) for p in listar_movimientos_pendientes(usuario_id, pendientes)]


@router.post(
    "/movimientos-pendientes/{pendiente_id}/confirmar",
    response_model=RespuestaConfirmacion,
    responses=_RESPUESTAS,
)
def post_confirmar_pendiente(
    pendiente_id: UUID,
    solicitud: SolicitudConfirmacion,
    usuario_id: UsuarioActual,
    pendientes: Pendientes,
    movimientos: Movimientos,
) -> RespuestaConfirmacion:
    """Ingreso: envía `descripcion`. Gasto: envía `categoria`. Crea el registro definitivo."""
    try:
        m = confirmar_movimiento_pendiente(
            usuario_id,
            pendiente_id,
            solicitud.descripcion,
            solicitud.categoria,
            pendientes,
            movimientos,
        )
    except _ERRORES as error:
        raise _error_http(error) from error
    return RespuestaConfirmacion(
        id=m.id,
        tipo=m.tipo.value,
        monto=m.monto,
        fecha=m.fecha,
        descripcion=m.descripcion,
        categoria=m.categoria,
    )


@router.post(
    "/movimientos-pendientes/{pendiente_id}/descartar",
    status_code=204,
    responses=_RESPUESTAS,
)
def post_descartar_pendiente(
    pendiente_id: UUID, usuario_id: UsuarioActual, pendientes: Pendientes
) -> None:
    """«Esto no lo quiero anotar»: no se crea ningún ingreso ni gasto."""
    try:
        descartar_movimiento_pendiente(usuario_id, pendiente_id, pendientes)
    except _ERRORES as error:
        raise _error_http(error) from error


async def _cuerpo_crudo(request: Request) -> bytes:
    """El cuerpo EXACTO recibido: la firma se calcula sobre esos bytes, no sobre el JSON."""
    return await request.body()


@router.post(
    "/webhooks/fintoc",
    responses={
        400: {"description": "El cuerpo no es un evento válido"},
        401: {"description": "La firma no es válida"},
        413: {"description": "El cuerpo es demasiado grande"},
        502: {"description": "No se pudo consultar a Fintoc (Fintoc reintentará)"},
        503: {"description": "Los webhooks no están configurados"},
    },
)
def post_webhook_fintoc(
    cuerpo: Annotated[bytes, Depends(_cuerpo_crudo)],
    secreto: Annotated[str | None, Depends(obtener_secreto_webhook)],
    tarjetas: Tarjetas,
    pendientes: Pendientes,
    proveedor: Proveedor,
    cifrador: CifradorDep,
    firma: Annotated[str | None, Header(alias=CABECERA_FIRMA)] = None,
) -> dict:
    """Recibe `account.movements.created` y registra los movimientos nuevos como pendientes.

    No hay token de usuario: la autenticidad se prueba con la firma HMAC de Fintoc.
    """
    if len(cuerpo) > MAXIMO_CUERPO_WEBHOOK:
        raise HTTPException(413, "Cuerpo demasiado grande")
    if secreto is not None:
        if not firma_valida(secreto, cuerpo, firma):
            raise HTTPException(401, "Firma inválida")
    elif firma is not None:
        raise HTTPException(401, "Firma inválida")
    try:
        evento = json.loads(cuerpo)
    except ValueError as error:
        raise HTTPException(400, "El evento no es JSON") from error
    if not isinstance(evento, dict):
        raise HTTPException(400, "El evento no es un objeto")
    datos = evento.get("data")
    if evento.get("type") not in EVENTOS_DE_MOVIMIENTOS or not isinstance(datos, dict):
        return {"estado": "ignorado"}  # 200: otros eventos no nos interesan (y no se reintentan)
    cuenta = cuenta_del_evento(datos)
    if cuenta is None:
        return {"estado": "ignorado"}
    try:
        resultado = recibir_evento_de_cuenta(
            cuenta, movimientos_del_evento(datos), tarjetas, pendientes, proveedor, cifrador
        )
    except BancoNoDisponible as error:
        raise HTTPException(502, str(error)) from error  # Fintoc reintenta más tarde
    except (EnlaceBancarioInvalido, TarjetaNoVinculada):
        return {"estado": "ignorado"}  # reintentar no arregla un enlace vencido
    if resultado is None:
        return {"estado": "ignorado"}  # esa cuenta no es de ninguna tarjeta nuestra
    return {"estado": "ok", "nuevos": resultado.nuevos}

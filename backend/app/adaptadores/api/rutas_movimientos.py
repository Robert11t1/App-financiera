"""Adaptador HTTP de ingresos, gastos y resumen (HU-28). Todas las rutas exigen token."""

from datetime import date
from typing import Annotated, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Response
from pydantic import BaseModel, Field

from app.adaptadores.api.dependencias_auth import obtener_usuario_actual_id
from app.adaptadores.api.dependencias_metas import obtener_repositorio_metas
from app.adaptadores.api.dependencias_movimientos import obtener_repositorio_movimientos
from app.adaptadores.api.dependencias_tarjetas import obtener_repositorio_tarjetas
from app.adaptadores.api.rutas_confirmaciones import RespuestaConfirmacion, a_respuesta
from app.casos_de_uso.editar_movimiento import editar_movimiento
from app.casos_de_uso.eliminar_movimiento import eliminar_movimiento
from app.casos_de_uso.listar_movimientos import listar_movimientos
from app.casos_de_uso.metas import obtener_meta_activa
from app.casos_de_uso.obtener_resumen import obtener_resumen
from app.casos_de_uso.obtener_tendencia import (
    MESES_MAXIMOS,
    MESES_MAXIMOS_COMPARATIVO,
    obtener_tendencia,
    ultimos_periodos,
)
from app.casos_de_uso.puertos import RepositorioMovimientos
from app.casos_de_uso.puertos_metas import RepositorioMetas
from app.casos_de_uso.puertos_tarjetas import RepositorioTarjetas
from app.casos_de_uso.registrar_gasto import registrar_gasto
from app.casos_de_uso.registrar_ingreso import registrar_ingreso
from app.dominio.categorias import Categoria
from app.dominio.errores import (
    EdicionNoPermitida,
    MovimientoInvalido,
    MovimientoNoEncontrado,
)
from app.dominio.meta import ProgresoMeta
from app.dominio.movimiento import Movimiento
from app.dominio.periodo import Periodo
from app.dominio.reloj import hoy_en_chile

router = APIRouter()

TipoPeriodo = Literal["mensual", "comparativo", "anual"]

UsuarioActual = Annotated[UUID, Depends(obtener_usuario_actual_id)]
Repositorio = Annotated[RepositorioMovimientos, Depends(obtener_repositorio_movimientos)]
RepositorioMetasDep = Annotated[RepositorioMetas, Depends(obtener_repositorio_metas)]
RepositorioTarjetasDep = Annotated[RepositorioTarjetas, Depends(obtener_repositorio_tarjetas)]

_RESPUESTAS_PROTEGIDAS = {
    401: {"description": "Falta el token o es inválido o está vencido"},
    422: {"description": "Los datos no cumplen las reglas (monto, fecha, texto...)"},
}

# strict=True: rechaza "1000" y 1000.5; solo acepta enteros. Los topes reales viven en el dominio.
Monto = Annotated[int, Field(strict=True, gt=0, le=1_000_000_000)]
Descripcion = Annotated[str, Field(min_length=1, max_length=200)]
# Formato AAAA-MM. Un mes mal escrito se rechaza con 422 antes de llegar al dominio.
MesConsulta = Annotated[
    str | None,
    Query(
        pattern=r"^\d{4}-(0[1-9]|1[0-2])$",
        description="Mes en formato AAAA-MM (por ejemplo 2026-10). Si se omite, se usan todos.",
        examples=["2026-10"],
    ),
]


class SolicitudIngreso(BaseModel):
    monto: Monto
    descripcion: Descripcion
    fecha: date | None = None  # si se omite, se usa la fecha de hoy


class SolicitudGasto(BaseModel):
    monto: Monto
    categoria: Categoria
    descripcion: Descripcion
    fecha: date | None = None
    tarjeta_id: UUID | None = None  # con qué tarjeta del tarjetero se pagó (opcional)


class RespuestaReparto(BaseModel):
    necesidades: int
    inversion: int
    estabilidad: int
    entretenimiento: int


class RespuestaIngreso(BaseModel):
    id: UUID
    monto: int
    descripcion: str
    fecha: date
    reparto: RespuestaReparto  # es una PROPUESTA: inversión y estabilidad esperan tu decisión
    por_confirmar: list[RespuestaConfirmacion]


class RespuestaGasto(BaseModel):
    id: UUID
    monto: int
    categoria: Categoria
    descripcion: str
    fecha: date


class RespuestaMovimiento(BaseModel):
    id: UUID
    tipo: str
    monto: int
    categoria: Categoria | None
    descripcion: str
    fecha: date


class SolicitudEdicion(BaseModel):
    """Solo se cambia lo que envíes; lo que omitas queda igual."""

    monto: Monto | None = None
    categoria: Categoria | None = None  # solo para gastos
    descripcion: Descripcion | None = None
    fecha: date | None = None


class RespuestaEdicion(RespuestaMovimiento):
    # Propuestas de un ingreso que siguen esperando tu decisión (vacío en los gastos).
    por_confirmar: list[RespuestaConfirmacion] = []


class RespuestaLinea(BaseModel):
    categoria: Categoria
    asignado: int  # ya decidido o calculado según el filtro
    gastado: int
    disponible: int
    por_confirmar: int  # propuesto, esperando tu decisión
    rechazado: int  # propuesto y rechazado: ese dinero queda sin apartar


class RespuestaMesTendencia(BaseModel):
    mes: str  # AAAA-MM (mensual / comparativo) o AAAA (anual)
    ingresos: int
    gastos: int
    balance: int
    gastos_por_categoria: dict[Categoria, int]
    meta_objetivo: int | None = None


class RespuestaMetaActiva(BaseModel):
    id: UUID
    nombre: str
    monto_objetivo: int
    fecha_limite: date | None
    ahorrado: int
    falta: int
    porcentaje: int
    cumplida: bool


class RespuestaResumen(BaseModel):
    mes: str | None  # el mes/rango consultado (AAAA-MM), o null si se resumió todo
    periodo: str | None = None
    meses: int | None = None
    ingresos_total: int
    gastos_total: int
    categorias: list[RespuestaLinea]
    serie: list[RespuestaMesTendencia] = []
    meta_activa: RespuestaMetaActiva | None = None
    monto_meta: int | None = None
    fecha_limite_meta: date | None = None


def _periodo(mes: str | None) -> Periodo | None:
    """Convierte el texto AAAA-MM; si no sirve, responde 422 en vez de fallar."""
    if mes is None:
        return None
    try:
        return Periodo.desde_texto(mes)
    except MovimientoInvalido as error:
        raise HTTPException(status_code=422, detail=str(error)) from error


def _a_respuesta(movimiento: Movimiento) -> RespuestaMovimiento:
    return RespuestaMovimiento(
        id=movimiento.id,
        tipo=movimiento.tipo.value,
        monto=movimiento.monto,
        categoria=movimiento.categoria,
        descripcion=movimiento.descripcion,
        fecha=movimiento.fecha,
    )


@router.post(
    "/ingresos",
    response_model=RespuestaIngreso,
    status_code=201,
    responses=_RESPUESTAS_PROTEGIDAS,
)
def post_ingreso(
    solicitud: SolicitudIngreso, usuario_id: UsuarioActual, repositorio: Repositorio
) -> RespuestaIngreso:
    """Registra un ingreso y PROPONE su reparto 50/25/15/10 (25 % y 15 % quedan pendientes)."""
    try:
        resultado = registrar_ingreso(
            usuario_id,
            solicitud.monto,
            solicitud.descripcion,
            solicitud.fecha,
            repositorio,
        )
    except MovimientoInvalido as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    movimiento = resultado.movimiento
    return RespuestaIngreso(
        id=movimiento.id,
        monto=movimiento.monto,
        descripcion=movimiento.descripcion,
        fecha=movimiento.fecha,
        reparto=RespuestaReparto(**{c.value: m for c, m in resultado.reparto.items()}),
        por_confirmar=[a_respuesta(c) for c in resultado.confirmaciones],
    )


@router.post(
    "/gastos",
    response_model=RespuestaGasto,
    status_code=201,
    responses={
        **_RESPUESTAS_PROTEGIDAS,
        404: {"description": "La tarjeta indicada no existe (o es de otra persona)"},
    },
)
def post_gasto(
    solicitud: SolicitudGasto,
    usuario_id: UsuarioActual,
    repositorio: Repositorio,
    tarjetas: RepositorioTarjetasDep,
) -> RespuestaGasto:
    """Registra un gasto contra una de las cuatro categorías (y, si quieres, una tarjeta)."""
    if (
        solicitud.tarjeta_id is not None
        and tarjetas.buscar_tarjeta(usuario_id, solicitud.tarjeta_id) is None
    ):
        raise HTTPException(status_code=404, detail="No existe esa tarjeta")
    try:
        movimiento = registrar_gasto(
            usuario_id,
            solicitud.monto,
            solicitud.categoria,
            solicitud.descripcion,
            solicitud.fecha,
            repositorio,
            tarjeta_id=solicitud.tarjeta_id,
        )
    except MovimientoInvalido as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    assert movimiento.categoria is not None  # un gasto siempre trae categoría
    return RespuestaGasto(
        id=movimiento.id,
        monto=movimiento.monto,
        categoria=movimiento.categoria,
        descripcion=movimiento.descripcion,
        fecha=movimiento.fecha,
    )


@router.get(
    "/movimientos",
    response_model=list[RespuestaMovimiento],
    responses={401: _RESPUESTAS_PROTEGIDAS[401]},
)
def get_movimientos(
    usuario_id: UsuarioActual, repositorio: Repositorio, mes: MesConsulta = None
) -> list[RespuestaMovimiento]:
    """Tus ingresos y gastos, el más reciente primero (todos, o solo los de un mes)."""
    periodo = _periodo(mes)
    return [_a_respuesta(m) for m in listar_movimientos(usuario_id, repositorio, periodo)]


@router.patch(
    "/movimientos/{movimiento_id}",
    response_model=RespuestaEdicion,
    responses={
        **_RESPUESTAS_PROTEGIDAS,
        404: {"description": "No existe ese movimiento (o es de otra persona)"},
        409: {"description": "Ese ingreso ya tiene partes decididas: no se puede cambiar su monto"},
    },
)
def patch_movimiento(
    movimiento_id: UUID,
    solicitud: SolicitudEdicion,
    usuario_id: UsuarioActual,
    repositorio: Repositorio,
) -> RespuestaEdicion:
    """Corrige un movimiento. Si cambias el monto de un ingreso, se vuelve a proponer su reparto."""
    try:
        resultado = editar_movimiento(
            usuario_id,
            movimiento_id,
            repositorio,
            monto=solicitud.monto,
            categoria=solicitud.categoria,
            descripcion=solicitud.descripcion,
            fecha=solicitud.fecha,
        )
    except MovimientoNoEncontrado as error:
        raise HTTPException(status_code=404, detail=str(error)) from error
    except EdicionNoPermitida as error:
        raise HTTPException(status_code=409, detail=str(error)) from error
    except MovimientoInvalido as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    base = _a_respuesta(resultado.movimiento)
    return RespuestaEdicion(
        **base.model_dump(), por_confirmar=[a_respuesta(c) for c in resultado.pendientes]
    )


@router.delete(
    "/movimientos/{movimiento_id}",
    status_code=204,
    responses={
        401: _RESPUESTAS_PROTEGIDAS[401],
        404: {"description": "No existe ese movimiento (o es de otra persona)"},
    },
)
def delete_movimiento(
    movimiento_id: UUID, usuario_id: UsuarioActual, repositorio: Repositorio
) -> Response:
    """Borra un movimiento tuyo. Si es un ingreso, se borran también sus propuestas."""
    try:
        eliminar_movimiento(usuario_id, movimiento_id, repositorio)
    except MovimientoNoEncontrado as error:
        raise HTTPException(status_code=404, detail=str(error)) from error
    return Response(status_code=204)


def _a_meta_activa(progreso: ProgresoMeta | None) -> RespuestaMetaActiva | None:
    if progreso is None:
        return None
    meta = progreso.meta
    return RespuestaMetaActiva(
        id=meta.id,
        nombre=meta.nombre,
        monto_objetivo=meta.monto_objetivo,
        fecha_limite=meta.fecha_limite,
        ahorrado=progreso.ahorrado,
        falta=progreso.falta,
        porcentaje=progreso.porcentaje,
        cumplida=progreso.cumplida,
    )


def _construir_respuesta_resumen(
    usuario_id: UUID,
    repositorio: RepositorioMovimientos,
    repositorio_metas: RepositorioMetas,
    mes: str | None = None,
    periodo: TipoPeriodo | None = None,
    meses: int = 6,
) -> RespuestaResumen:
    periodo_mes = _periodo(mes)
    anio_filtro: int | None = None
    periodos_rango: list[Periodo] | None = None
    reparto_porcentual = False
    etiqueta: str | None = None
    meses_aplicados: int | None = None
    hoy = hoy_en_chile()

    if periodo_mes is not None:
        etiqueta = str(periodo_mes)
        meses_aplicados = 1
        serie_dom = obtener_tendencia(
            usuario_id,
            repositorio,
            meses=1,
            hoy=date(periodo_mes.anio, periodo_mes.mes, 1),
            periodo="mensual",
            repositorio_metas=repositorio_metas,
        )
    elif periodo == "mensual":
        periodo_mes = Periodo(hoy.year, hoy.month)
        etiqueta = str(periodo_mes)
        meses_aplicados = 1
        reparto_porcentual = True
        serie_dom = obtener_tendencia(
            usuario_id,
            repositorio,
            meses=1,
            hoy=hoy,
            periodo="mensual",
            repositorio_metas=repositorio_metas,
        )
    elif periodo == "comparativo":
        periodos_rango = ultimos_periodos(Periodo(hoy.year, hoy.month), meses)
        etiqueta = (
            f"{periodos_rango[0]}..{periodos_rango[-1]}"
            if len(periodos_rango) > 1
            else str(periodos_rango[0])
        )
        meses_aplicados = meses
        reparto_porcentual = True
        serie_dom = obtener_tendencia(
            usuario_id,
            repositorio,
            meses=meses,
            hoy=hoy,
            periodo="comparativo",
            repositorio_metas=repositorio_metas,
        )
    elif periodo == "anual":
        anio_filtro = hoy.year
        etiqueta = f"{hoy.year:04d}"
        meses_aplicados = meses
        reparto_porcentual = True
        serie_dom = obtener_tendencia(
            usuario_id,
            repositorio,
            meses=meses,
            hoy=hoy,
            periodo="anual",
            repositorio_metas=repositorio_metas,
        )
    else:
        serie_dom = obtener_tendencia(
            usuario_id,
            repositorio,
            meses=meses,
            hoy=hoy,
            periodo="mensual",
            repositorio_metas=repositorio_metas,
        )

    resumen = obtener_resumen(
        usuario_id,
        repositorio,
        periodo=periodo_mes,
        anio=anio_filtro,
        periodos=periodos_rango,
        reparto_porcentual=reparto_porcentual,
    )
    meta_activa = _a_meta_activa(obtener_meta_activa(usuario_id, repositorio_metas))
    return RespuestaResumen(
        mes=etiqueta,
        periodo=periodo,
        meses=meses_aplicados,
        ingresos_total=resumen.ingresos_total,
        gastos_total=resumen.gastos_total,
        categorias=[
            RespuestaLinea(
                categoria=linea.categoria,
                asignado=linea.asignado,
                gastado=linea.gastado,
                disponible=linea.disponible,
                por_confirmar=linea.por_confirmar,
                rechazado=linea.rechazado,
            )
            for linea in resumen.lineas
        ],
        serie=[
            RespuestaMesTendencia(
                mes=str(m.periodo),
                ingresos=m.ingresos,
                gastos=m.gastos,
                balance=m.balance,
                gastos_por_categoria=m.gastos_por_categoria,
                meta_objetivo=m.meta_objetivo,
            )
            for m in serie_dom
        ],
        meta_activa=meta_activa,
        monto_meta=None if meta_activa is None else meta_activa.monto_objetivo,
        fecha_limite_meta=None if meta_activa is None else meta_activa.fecha_limite,
    )


@router.get(
    "/resumen",
    response_model=RespuestaResumen,
    responses={401: _RESPUESTAS_PROTEGIDAS[401]},
)
def get_resumen(
    usuario_id: UsuarioActual,
    repositorio: Repositorio,
    repositorio_metas: RepositorioMetasDep,
    mes: MesConsulta = None,
    periodo: Annotated[TipoPeriodo | None, Query()] = None,
    meses: Annotated[int, Query(ge=1, le=MESES_MAXIMOS_COMPARATIVO)] = 6,
) -> RespuestaResumen:
    """Por categoría: cuánto se asignó, cuánto gastaste y cuánto te queda, más serie y meta activa."""
    return _construir_respuesta_resumen(
        usuario_id, repositorio, repositorio_metas, mes=mes, periodo=periodo, meses=meses
    )


@router.get(
    "/dashboard",
    response_model=RespuestaResumen,
    responses={401: _RESPUESTAS_PROTEGIDAS[401]},
)
def get_dashboard(
    usuario_id: UsuarioActual,
    repositorio: Repositorio,
    repositorio_metas: RepositorioMetasDep,
    periodo: Annotated[TipoPeriodo, Query()] = "mensual",
    meses: Annotated[int, Query(ge=1, le=MESES_MAXIMOS_COMPARATIVO)] = 6,
) -> RespuestaResumen:
    """Endpoint unificado de Dashboard y Resumen para vistas mensual, comparativo (1..6) y anual."""
    return _construir_respuesta_resumen(
        usuario_id, repositorio, repositorio_metas, periodo=periodo, meses=meses
    )


@router.get(
    "/tendencia",
    response_model=list[RespuestaMesTendencia],
    responses={401: _RESPUESTAS_PROTEGIDAS[401]},
)
def get_tendencia(
    usuario_id: UsuarioActual,
    repositorio: Repositorio,
    repositorio_metas: RepositorioMetasDep,
    meses: Annotated[int, Query(ge=1, le=MESES_MAXIMOS)] = 6,
    periodo: Annotated[TipoPeriodo, Query()] = "mensual",
) -> list[RespuestaMesTendencia]:
    """Ingresos y gastos agrupados por periodo (mensual, comparativo o anual), para los gráficos."""
    try:
        tendencia = obtener_tendencia(
            usuario_id,
            repositorio,
            meses,
            periodo=periodo,
            repositorio_metas=repositorio_metas,
        )
    except MovimientoInvalido as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    return [
        RespuestaMesTendencia(
            mes=str(mes.periodo),
            ingresos=mes.ingresos,
            gastos=mes.gastos,
            balance=mes.balance,
            gastos_por_categoria=mes.gastos_por_categoria,
            meta_objetivo=mes.meta_objetivo,
        )
        for mes in tendencia
    ]

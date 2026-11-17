"""Clasificar los movimientos que llegaron del banco: confirmarlos o descartarlos.

La persona completa lo que falta (la descripción de un ingreso, la categoría de un gasto) y recién
entonces se crea el ingreso o gasto definitivo. Confirmar un ingreso propone su reparto
50/25/15/10 como cualquier otro ingreso: el 25 % y el 15 % esperan su decisión.
"""

from datetime import date
from uuid import UUID

from app.casos_de_uso.puertos import RepositorioMovimientos
from app.casos_de_uso.puertos_pendientes import RepositorioPendientes
from app.casos_de_uso.registrar_gasto import registrar_gasto
from app.casos_de_uso.registrar_ingreso import registrar_ingreso
from app.dominio.categorias import Categoria
from app.dominio.errores import (
    MovimientoInvalido,
    MovimientoPendienteNoEncontrado,
    MovimientoPendienteYaResuelto,
)
from app.dominio.movimiento import Movimiento, validar_descripcion
from app.dominio.movimiento_pendiente import (
    EstadoPendiente,
    PendienteConTarjeta,
    TipoPendiente,
    fecha_de_calendario,
)
from app.dominio.reloj import hoy_en_chile


def listar_movimientos_pendientes(
    usuario_id: UUID, pendientes: RepositorioPendientes
) -> list[PendienteConTarjeta]:
    return pendientes.listar_pendientes(usuario_id)


def _buscar_por_clasificar(
    usuario_id: UUID, pendiente_id: UUID, pendientes: RepositorioPendientes
) -> PendienteConTarjeta:
    encontrado = pendientes.buscar(usuario_id, pendiente_id)
    if encontrado is None:
        raise MovimientoPendienteNoEncontrado("No existe ese movimiento")
    if encontrado.pendiente.estado is not EstadoPendiente.PENDIENTE:
        raise MovimientoPendienteYaResuelto("Ese movimiento ya fue clasificado")
    return encontrado


def confirmar_movimiento_pendiente(
    usuario_id: UUID,
    pendiente_id: UUID,
    descripcion: str | None,
    categoria: Categoria | None,
    pendientes: RepositorioPendientes,
    movimientos: RepositorioMovimientos,
    hoy: date | None = None,
) -> Movimiento:
    """Crea el ingreso o gasto definitivo y marca el pendiente como CONFIRMADO.

    INGRESO: exige `descripcion` (qué es ese ingreso). GASTO: exige `categoria`.
    El monto, el tipo, la fecha y la tarjeta son los que informó el banco: no se pueden cambiar.
    """
    encontrado = _buscar_por_clasificar(usuario_id, pendiente_id, pendientes)
    p = encontrado.pendiente
    hoy = hoy or hoy_en_chile()
    # Se valida todo ANTES de tocar nada.
    if p.tipo is TipoPendiente.INGRESO:
        texto = validar_descripcion(descripcion or "")
    else:
        if not isinstance(categoria, Categoria):
            raise MovimientoInvalido("Elige una categoría para este gasto")
        texto = validar_descripcion(
            descripcion or f"Gasto con {encontrado.tarjeta_alias} ····{encontrado.tarjeta_ultimos4}"
        )
    fecha = min(fecha_de_calendario(p.fecha), hoy)  # un movimiento no puede ser "del futuro"

    # Se reclama el pendiente primero: si dos confirmaciones llegan a la vez, solo una gana.
    if not pendientes.cambiar_estado(p.id, EstadoPendiente.PENDIENTE, EstadoPendiente.CONFIRMADO):
        raise MovimientoPendienteYaResuelto("Ese movimiento ya fue clasificado")
    try:
        if p.tipo is TipoPendiente.INGRESO:
            return registrar_ingreso(
                usuario_id, p.monto, texto, fecha, movimientos, hoy=hoy, tarjeta_id=p.tarjeta_id
            ).movimiento
        assert categoria is not None  # validado arriba
        return registrar_gasto(
            usuario_id, p.monto, categoria, texto, fecha, movimientos, hoy=hoy,
            tarjeta_id=p.tarjeta_id,
        )
    except Exception:
        # Si no se pudo crear, el movimiento vuelve a la lista para reintentar.
        pendientes.cambiar_estado(p.id, EstadoPendiente.CONFIRMADO, EstadoPendiente.PENDIENTE)
        raise


def descartar_movimiento_pendiente(
    usuario_id: UUID, pendiente_id: UUID, pendientes: RepositorioPendientes
) -> None:
    """La persona dice «esto no lo quiero anotar»: no se crea ningún ingreso ni gasto."""
    encontrado = _buscar_por_clasificar(usuario_id, pendiente_id, pendientes)
    p = encontrado.pendiente
    if not pendientes.cambiar_estado(p.id, EstadoPendiente.PENDIENTE, EstadoPendiente.DESCARTADO):
        raise MovimientoPendienteYaResuelto("Ese movimiento ya fue clasificado")

"""Caso de uso: cuánto se asignó, cuánto se gastó y cuánto queda en cada categoría.

Solo cuenta como ASIGNADO lo que ya está decidido: necesidades y entretenimiento se asignan
al registrar el ingreso; inversión y estabilidad, solo cuando la persona los confirma.

Con `periodo` se resume un solo mes: cuentan los movimientos de ese mes y las propuestas de
los ingresos de ese mes. Cada mes se mira por separado: lo que sobra no pasa al siguiente.
"""

from dataclasses import dataclass
from uuid import UUID

from app.casos_de_uso.puertos import RepositorioMovimientos
from app.dominio.categorias import Categoria
from app.dominio.confirmacion import CATEGORIAS_CON_CONFIRMACION, EstadoConfirmacion
from app.dominio.movimiento import TipoMovimiento, repartir
from app.dominio.periodo import Periodo


@dataclass(frozen=True)
class LineaResumen:
    categoria: Categoria
    asignado: int
    gastado: int
    por_confirmar: int  # propuesto, esperando que la persona decida
    rechazado: int  # propuesto y rechazado: el dinero queda sin apartar

    @property
    def disponible(self) -> int:
        """Puede ser negativo: significa que ya te pasaste en esa categoría."""
        return self.asignado - self.gastado


@dataclass(frozen=True)
class Resumen:
    ingresos_total: int
    gastos_total: int
    lineas: tuple[LineaResumen, ...]


def obtener_resumen(
    usuario_id: UUID,
    repositorio: RepositorioMovimientos,
    periodo: Periodo | None = None,
    anio: int | None = None,
    periodos: list[Periodo] | None = None,
    reparto_porcentual: bool = False,
) -> Resumen:
    asignado = {categoria: 0 for categoria in Categoria}
    gastado = {categoria: 0 for categoria in Categoria}
    por_confirmar = {categoria: 0 for categoria in Categoria}
    rechazado = {categoria: 0 for categoria in Categoria}
    ingresos_total = 0
    gastos_total = 0

    conjunto_periodos = set(periodos) if periodos is not None else None
    filtro_acotado = periodo is not None or anio is not None or conjunto_periodos is not None
    listador_periodos = getattr(repositorio, "listar_por_periodos", None)
    listador_periodo = getattr(repositorio, "listar_por_periodo", None)
    if callable(listador_periodos) and periodos is not None:
        movimientos = listador_periodos(usuario_id, periodos)
    elif callable(listador_periodo) and periodo is not None:
        movimientos = listador_periodo(usuario_id, periodo.anio, periodo.mes)
    elif callable(listador_periodo) and anio is not None:
        movimientos = listador_periodo(usuario_id, anio, None)
    else:
        movimientos = [
            m
            for m in repositorio.listar_por_usuario(usuario_id)
            if (periodo is None or periodo.contiene(m.fecha))
            and (anio is None or m.fecha.year == anio)
            and (
                conjunto_periodos is None
                or Periodo(m.fecha.year, m.fecha.month) in conjunto_periodos
            )
        ]

    ingresos_del_periodo: set[UUID] = set()
    for movimiento in movimientos:
        if movimiento.tipo is TipoMovimiento.INGRESO:
            ingresos_del_periodo.add(movimiento.id)
            ingresos_total += movimiento.monto
            if not reparto_porcentual:
                # Cada ingreso se reparte por separado, para que los pesos sobrantes
                # de cada reparto se traten igual que al registrarlo.
                for categoria, parte in repartir(movimiento.monto).items():
                    if categoria not in CATEGORIAS_CON_CONFIRMACION:
                        asignado[categoria] += parte
        elif movimiento.categoria is not None:
            gastos_total += movimiento.monto
            gastado[movimiento.categoria] += movimiento.monto

    for confirmacion in repositorio.listar_confirmaciones_por_usuario(usuario_id):
        if filtro_acotado and confirmacion.ingreso_id not in ingresos_del_periodo:
            continue
        if confirmacion.estado is EstadoConfirmacion.CONFIRMADA:
            if not reparto_porcentual:
                asignado[confirmacion.categoria] += confirmacion.monto
        elif confirmacion.estado is EstadoConfirmacion.PENDIENTE:
            por_confirmar[confirmacion.categoria] += confirmacion.monto
        else:
            rechazado[confirmacion.categoria] += confirmacion.monto

    if reparto_porcentual and ingresos_total > 0:
        for categoria, parte in repartir(ingresos_total).items():
            asignado[categoria] = parte

    lineas = tuple(
        LineaResumen(c, asignado[c], gastado[c], por_confirmar[c], rechazado[c]) for c in Categoria
    )
    return Resumen(ingresos_total, gastos_total, lineas)

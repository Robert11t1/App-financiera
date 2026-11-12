"""Caso de uso: ingresos y gastos de los últimos meses, para los gráficos del panel (CU-09).

Cada mes se mira por separado y siempre aparecen todos los meses pedidos, también los que no
tienen movimientos (en cero), para que el gráfico no tenga huecos.
"""

from dataclasses import dataclass
from datetime import date
from uuid import UUID

from app.casos_de_uso.puertos import RepositorioMovimientos
from app.casos_de_uso.puertos_metas import RepositorioMetas
from app.dominio.categorias import Categoria
from app.dominio.errores import MovimientoInvalido
from app.dominio.movimiento import TipoMovimiento
from app.dominio.periodo import Periodo
from app.dominio.reloj import hoy_en_chile

MESES_MAXIMOS = 12
MESES_MAXIMOS_COMPARATIVO = 6


@dataclass(frozen=True)
class MesTendencia:
    periodo: Periodo | str
    ingresos: int
    gastos: int
    gastos_por_categoria: dict[Categoria, int]
    meta_objetivo: int | None = None

    @property
    def balance(self) -> int:
        """Ingresos menos gastos del periodo. Negativo = gastaste más de lo que entró."""
        return self.ingresos - self.gastos


def _metas_por_periodo(
    usuario_id: UUID,
    repositorio_metas: RepositorioMetas | None,
) -> dict[Periodo, int]:
    """Asocia cada periodo mensual (AAAA-MM) con el monto objetivo de la meta correspondiente."""
    if repositorio_metas is None:
        return {}
    metas = repositorio_metas.listar_metas(usuario_id)
    por_periodo: dict[Periodo, int] = {}
    for meta in metas:
        if meta.fecha_limite is not None:
            periodo_meta = Periodo(meta.fecha_limite.year, meta.fecha_limite.month)
            por_periodo.setdefault(periodo_meta, meta.monto_objetivo)
    for meta in metas:
        if meta.fecha_limite is None and meta.creada_en is not None:
            fecha_creacion = hoy_en_chile(meta.creada_en)
            periodo_meta = Periodo(fecha_creacion.year, fecha_creacion.month)
            por_periodo.setdefault(periodo_meta, meta.monto_objetivo)
    return por_periodo


def ultimos_periodos(hasta: Periodo, cantidad: int) -> list[Periodo]:
    """Los `cantidad` meses que terminan en `hasta`, del más antiguo al más reciente."""
    indice_final = hasta.anio * 12 + (hasta.mes - 1)
    periodos = []
    for indice in range(indice_final - cantidad + 1, indice_final + 1):
        periodos.append(Periodo(indice // 12, indice % 12 + 1))
    return periodos


def ultimos_anios(hasta_anio: int, cantidad: int) -> list[int]:
    """Los `cantidad` años que terminan en `hasta_anio`, del más antiguo al más reciente."""
    return [hasta_anio - i for i in range(cantidad - 1, -1, -1)]


def obtener_tendencia(
    usuario_id: UUID,
    repositorio: RepositorioMovimientos,
    meses: int = 6,
    hoy: date | None = None,
    periodo: str = "mensual",
    repositorio_metas: RepositorioMetas | None = None,
) -> list[MesTendencia]:
    if periodo not in ("mensual", "comparativo", "anual"):
        raise MovimientoInvalido("El periodo debe ser 'mensual', 'comparativo' o 'anual'")
    tope_meses = MESES_MAXIMOS_COMPARATIVO if periodo == "comparativo" else MESES_MAXIMOS
    if isinstance(meses, bool) or not isinstance(meses, int) or not 1 <= meses <= tope_meses:
        raise MovimientoInvalido(f"Pide entre 1 y {tope_meses} meses")
    hoy = hoy or hoy_en_chile()

    if periodo == "anual":
        anios = ultimos_anios(hoy.year, meses)
        ingresos_anual = {a: 0 for a in anios}
        gastos_anual = {a: 0 for a in anios}
        por_cat_anual = {a: {c: 0 for c in Categoria} for a in anios}
        agrupador = getattr(repositorio, "agrupar_por_periodo", None)
        if callable(agrupador):
            for anio, _mes, tipo, cat, total in agrupador(usuario_id, "anual", anios[0]):
                if anio not in ingresos_anual:
                    continue
                if tipo == TipoMovimiento.INGRESO.value:
                    ingresos_anual[anio] += total
                elif cat is not None:
                    categoria = Categoria(cat)
                    gastos_anual[anio] += total
                    por_cat_anual[anio][categoria] += total
        else:
            for movimiento in repositorio.listar_por_usuario(usuario_id):
                anio = movimiento.fecha.year
                if anio not in ingresos_anual:
                    continue
                if movimiento.tipo is TipoMovimiento.INGRESO:
                    ingresos_anual[anio] += movimiento.monto
                elif movimiento.categoria is not None:
                    gastos_anual[anio] += movimiento.monto
                    por_cat_anual[anio][movimiento.categoria] += movimiento.monto
        return [
            MesTendencia(f"{a:04d}", ingresos_anual[a], gastos_anual[a], por_cat_anual[a])
            for a in anios
        ]

    periodos = ultimos_periodos(Periodo(hoy.year, hoy.month), meses)
    ingresos = {p: 0 for p in periodos}
    gastos = {p: 0 for p in periodos}
    por_categoria = {p: {c: 0 for c in Categoria} for p in periodos}

    agrupador = getattr(repositorio, "agrupar_por_periodo", None)
    if callable(agrupador):
        for anio, mes, tipo, cat, total in agrupador(usuario_id, "mensual", periodos[0].anio):
            if mes is None:
                continue
            p = Periodo(anio, mes)
            if p not in ingresos:
                continue
            if tipo == TipoMovimiento.INGRESO.value:
                ingresos[p] += total
            elif cat is not None:
                categoria = Categoria(cat)
                gastos[p] += total
                por_categoria[p][categoria] += total
    else:
        for movimiento in repositorio.listar_por_usuario(usuario_id):
            p = Periodo(movimiento.fecha.year, movimiento.fecha.month)
            if p not in ingresos:
                continue
            if movimiento.tipo is TipoMovimiento.INGRESO:
                ingresos[p] += movimiento.monto
            elif movimiento.categoria is not None:
                gastos[p] += movimiento.monto
                por_categoria[p][movimiento.categoria] += movimiento.monto

    metas_mes = _metas_por_periodo(usuario_id, repositorio_metas)
    return [
        MesTendencia(
            p,
            ingresos[p],
            gastos[p],
            por_categoria[p],
            meta_objetivo=metas_mes.get(p),
        )
        for p in periodos
    ]

"""Prueba el repositorio de tarjetas contra SQLite en memoria."""

from datetime import date, datetime, timezone
from uuid import uuid4

import pytest

from app.dominio.categorias import Categoria
from app.dominio.movimiento import Movimiento, TipoMovimiento
from app.dominio.tarjeta import Tarjeta, TipoTarjeta
from app.infraestructura.base_de_datos import crear_fabrica_sesiones, crear_motor, crear_tablas
from app.infraestructura.repositorio_movimientos_sql import RepositorioMovimientosSQL
from app.infraestructura.repositorio_tarjetas_sql import RepositorioTarjetasSQL

ANA = uuid4()
LUIS = uuid4()


@pytest.fixture
def repos():
    motor = crear_motor("sqlite+pysqlite:///:memory:")
    crear_tablas(motor)
    with crear_fabrica_sesiones(motor)() as sesion:
        yield RepositorioTarjetasSQL(sesion), RepositorioMovimientosSQL(sesion)


def una_tarjeta(usuario=ANA, alias="Visa"):
    return Tarjeta(
        id=uuid4(),
        usuario_id=usuario,
        alias=alias,
        banco="Banco",
        tipo=TipoTarjeta.CREDITO,
        ultimos4="1234",
        color="azul",
        cupo=500_000,
        dia_pago=15,
        creada_en=datetime.now(timezone.utc),
    )


def test_guardar_y_buscar_respeta_al_dueno(repos):
    tarjetas, _ = repos
    t = una_tarjeta()
    tarjetas.guardar_tarjeta(t)
    assert tarjetas.buscar_tarjeta(ANA, t.id) == t
    assert tarjetas.buscar_tarjeta(LUIS, t.id) is None
    assert tarjetas.listar_tarjetas(LUIS) == []


def test_eliminar_solo_borra_la_propia(repos):
    tarjetas, _ = repos
    t = una_tarjeta()
    tarjetas.guardar_tarjeta(t)
    assert tarjetas.eliminar_tarjeta(LUIS, t.id) is False
    assert tarjetas.eliminar_tarjeta(ANA, t.id) is True
    assert tarjetas.listar_tarjetas(ANA) == []


def un_gasto(tarjeta_id, monto, dia, usuario=ANA):
    return Movimiento(
        id=uuid4(),
        usuario_id=usuario,
        tipo=TipoMovimiento.GASTO,
        monto=monto,
        categoria=Categoria.NECESIDADES,
        descripcion="Compra",
        fecha=date(2026, 11, dia),
        creado_en=datetime.now(timezone.utc),
        tarjeta_id=tarjeta_id,
    )


def test_suma_solo_gastos_de_esa_tarjeta_y_rango(repos):
    tarjetas, movimientos = repos
    t, otra = una_tarjeta(), una_tarjeta(alias="Otra")
    tarjetas.guardar_tarjeta(t)
    tarjetas.guardar_tarjeta(otra)
    movimientos.guardar(un_gasto(t.id, 10_000, 2))
    movimientos.guardar(un_gasto(t.id, 5_000, 10))
    movimientos.guardar(un_gasto(otra.id, 99_000, 10))
    movimientos.guardar(un_gasto(t.id, 77_000, 10, usuario=LUIS))
    assert tarjetas.gastado_en_tarjeta(ANA, t.id, date(2026, 11, 1), date(2026, 11, 30)) == 15_000
    assert tarjetas.gastado_en_tarjeta(ANA, t.id, date(2026, 11, 5), date(2026, 11, 30)) == 5_000
    assert tarjetas.gastado_en_tarjeta(ANA, t.id, date(2026, 12, 1), date(2026, 12, 31)) == 0


def test_ultimos_gastos_van_del_mas_reciente_al_mas_antiguo(repos):
    tarjetas, movimientos = repos
    t = una_tarjeta()
    tarjetas.guardar_tarjeta(t)
    for dia in (3, 12, 7):
        movimientos.guardar(un_gasto(t.id, dia * 1_000, dia))
    assert [g.fecha.day for g in tarjetas.ultimos_gastos(ANA, t.id, 2)] == [12, 7]


def test_borrar_la_tarjeta_deja_los_gastos_sin_tarjeta(repos):
    tarjetas, movimientos = repos
    t = una_tarjeta()
    tarjetas.guardar_tarjeta(t)
    movimientos.guardar(un_gasto(t.id, 4_000, 4))
    tarjetas.eliminar_tarjeta(ANA, t.id)
    [gasto] = movimientos.listar_por_usuario(ANA)
    assert gasto.tarjeta_id is None

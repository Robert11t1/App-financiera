"""Prueba las rutas del tarjetero y el gasto con tarjeta, con SQLite en memoria."""

from uuid import uuid4

import pytest

from tests.apoyo_api import crear_cliente


@pytest.fixture
def cliente():
    return crear_cliente()


def entrar(cliente, email="ana@correo.cl"):
    datos = {"email": email, "contrasena": "Clave1234"}
    cliente.post("/registro", json=datos)
    token = cliente.post("/login", json=datos).json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


CREDITO = {
    "alias": "Visa Falabella",
    "banco": "Banco Falabella",
    "tipo": "credito",
    "ultimos4": "4321",
    "color": "verde",
    "cupo": 1_000_000,
    "dia_pago": 20,
}
DEBITO = {"alias": "Cuenta RUT", "banco": "BancoEstado", "tipo": "debito", "ultimos4": "0099"}


def crear(cliente, cabecera, datos=CREDITO):
    respuesta = cliente.post("/tarjetas", json=datos, headers=cabecera)
    assert respuesta.status_code == 201, respuesta.text
    return respuesta.json()


def test_las_rutas_exigen_token(cliente):
    tarjeta_id = uuid4()
    assert cliente.post("/tarjetas", json=CREDITO).status_code == 401
    assert cliente.get("/tarjetas").status_code == 401
    assert cliente.get(f"/tarjetas/{tarjeta_id}").status_code == 401
    assert cliente.delete(f"/tarjetas/{tarjeta_id}").status_code == 401


def test_crear_credito_devuelve_cupo_y_proximo_pago(cliente):
    cabecera = entrar(cliente)
    t = crear(cliente, cabecera)
    assert t["ultimos4"] == "4321"
    assert t["cupo"] == 1_000_000 and t["cupo_disponible"] == 1_000_000
    assert t["por_pagar"] == 0 and t["gastado_mes"] == 0
    assert t["dia_pago"] == 20 and t["proximo_pago"] is not None
    assert 0 <= t["dias_para_pago"] <= 31


def test_crear_debito_no_tiene_cupo_ni_pago(cliente):
    cabecera = entrar(cliente)
    t = crear(cliente, cabecera, DEBITO)
    assert t["cupo"] is None and t["por_pagar"] is None and t["proximo_pago"] is None


def test_la_respuesta_nunca_incluye_numero_completo_ni_cvv(cliente):
    cabecera = entrar(cliente)
    t = crear(cliente, cabecera)
    assert not ({"numero", "cvv", "numero_completo"} & set(t))


@pytest.mark.parametrize(
    "cambio",
    [
        {"ultimos4": "1234567812345678"},
        {"ultimos4": "12345"},
        {"ultimos4": "abcd"},
        {"alias": ""},
        {"alias": "x" * 41},
        {"color": "dorado"},
        {"tipo": "prepago"},
        {"cupo": 0},
        {"cupo": "1000"},
        {"cupo": 1.5},
        {"dia_pago": 0},
        {"dia_pago": 32},
    ],
)
def test_datos_invalidos_dan_422(cliente, cambio):
    cabecera = entrar(cliente)
    respuesta = cliente.post("/tarjetas", json={**CREDITO, **cambio}, headers=cabecera)
    assert respuesta.status_code == 422


def test_debito_con_cupo_o_dia_de_pago_da_422(cliente):
    cabecera = entrar(cliente)
    for extra in ({"cupo": 5_000}, {"dia_pago": 5}):
        respuesta = cliente.post("/tarjetas", json={**DEBITO, **extra}, headers=cabecera)
        assert respuesta.status_code == 422


def test_maximo_de_diez_tarjetas(cliente):
    cabecera = entrar(cliente)
    for _ in range(10):
        crear(cliente, cabecera)
    assert cliente.post("/tarjetas", json=CREDITO, headers=cabecera).status_code == 422


def test_lista_solo_las_tarjetas_propias(cliente):
    ana, luis = entrar(cliente), entrar(cliente, "luis@correo.cl")
    crear(cliente, ana)
    assert len(cliente.get("/tarjetas", headers=ana).json()) == 1
    assert cliente.get("/tarjetas", headers=luis).json() == []


def test_detalle_y_borrado_de_tarjeta_ajena_dan_404(cliente):
    ana, luis = entrar(cliente), entrar(cliente, "luis@correo.cl")
    t = crear(cliente, ana)
    assert cliente.get(f"/tarjetas/{t['id']}", headers=luis).status_code == 404
    assert cliente.delete(f"/tarjetas/{t['id']}", headers=luis).status_code == 404
    assert cliente.get(f"/tarjetas/{t['id']}", headers=ana).status_code == 200


def test_gasto_con_tarjeta_suma_en_gastado_mes_por_pagar_y_cupo(cliente):
    cabecera = entrar(cliente)
    t = crear(cliente, cabecera)
    gasto = {
        "monto": 25_000,
        "categoria": "necesidades",
        "descripcion": "Supermercado",
        "tarjeta_id": t["id"],
    }
    assert cliente.post("/gastos", json=gasto, headers=cabecera).status_code == 201
    # Un gasto sin tarjeta no debe contar en ella.
    otro = {"monto": 9_000, "categoria": "necesidades", "descripcion": "Efectivo"}
    assert cliente.post("/gastos", json=otro, headers=cabecera).status_code == 201

    detalle = cliente.get(f"/tarjetas/{t['id']}", headers=cabecera).json()
    assert detalle["gastado_mes"] == 25_000
    assert detalle["por_pagar"] == 25_000
    assert detalle["cupo_disponible"] == 975_000
    assert [g["monto"] for g in detalle["gastos"]] == [25_000]


def test_gasto_con_tarjeta_de_otra_persona_o_inexistente_da_404(cliente):
    ana, luis = entrar(cliente), entrar(cliente, "luis@correo.cl")
    t = crear(cliente, ana)
    base = {"monto": 5_000, "categoria": "necesidades", "descripcion": "Pan"}
    ajena = cliente.post("/gastos", json={**base, "tarjeta_id": t["id"]}, headers=luis)
    inexistente = cliente.post("/gastos", json={**base, "tarjeta_id": str(uuid4())}, headers=ana)
    assert ajena.status_code == 404
    assert inexistente.status_code == 404


def test_borrar_la_tarjeta_conserva_los_gastos(cliente):
    cabecera = entrar(cliente)
    t = crear(cliente, cabecera)
    gasto = {
        "monto": 7_000,
        "categoria": "necesidades",
        "descripcion": "Café",
        "tarjeta_id": t["id"],
    }
    cliente.post("/gastos", json=gasto, headers=cabecera)
    assert cliente.delete(f"/tarjetas/{t['id']}", headers=cabecera).status_code == 204
    assert cliente.get(f"/tarjetas/{t['id']}", headers=cabecera).status_code == 404
    movimientos = cliente.get("/movimientos", headers=cabecera).json()
    assert any(m["monto"] == 7_000 for m in movimientos)

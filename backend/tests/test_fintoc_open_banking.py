"""Pruebas de Open Banking con Fintoc: vinculación, sincronización, webhook y confirmación."""

import json
import time
from datetime import datetime, timedelta
from uuid import UUID

from cryptography.fernet import Fernet
from sqlalchemy import text

from app.core import config as core_config
from app.dominio.banco import CuentaBancaria, MovimientoBancario
from app.infraestructura.cifrador import CifradorFernet
from app.infraestructura.webhook_fintoc import CABECERA_FIRMA, firmar
from app.services.fintoc_service import sincronizar_movimientos
from tests.apoyo_api import CLAVE_CIFRADO, SECRETO_WEBHOOK, crear_cliente


def _entrar(cliente, email="ana@correo.cl"):
    datos = {"email": email, "contrasena": "Clave1234"}
    cliente.post("/registro", json=datos)
    token = cliente.post("/login", json=datos).json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def _crear_tarjeta(cliente, cabecera, ultimos4="4321", tipo="credito"):
    cuerpo = {
        "alias": "Visa Test",
        "banco": "Banco Chile",
        "tipo": tipo,
        "ultimos4": ultimos4,
        "color": "azul",
    }
    if tipo == "credito":
        cuerpo["cupo"] = 1_000_000
        cuerpo["dia_pago"] = 20
    r = cliente.post("/tarjetas", json=cuerpo, headers=cabecera)
    assert r.status_code == 201, r.text
    return r.json()


def test_core_config_cifra_y_descifra_con_link_token_y_secret_key(monkeypatch):
    clave = Fernet.generate_key().decode("ascii")
    monkeypatch.setenv("LINK_TOKEN", clave)
    monkeypatch.delenv("FINTOC_CLAVE_CIFRADO", raising=False)
    cifrado = core_config.cifrar_link_token("link_secreto_123")
    assert "link_secreto_123" not in cifrado
    assert core_config.descifrar_link_token(cifrado) == "link_secreto_123"

    monkeypatch.delenv("LINK_TOKEN", raising=False)
    monkeypatch.setenv("SECRET_KEY", "secreto_largo_de_prueba")
    cifrado2 = core_config.cifrar_link_token("link_otro_456")
    assert "link_otro_456" not in cifrado2
    assert core_config.descifrar_link_token(cifrado2) == "link_otro_456"


def test_vincular_fintoc_cifra_link_token_y_fija_fecha_vinculacion():
    cliente = crear_cliente()
    cabecera = _entrar(cliente)
    cliente.banco.cuentas = [
        CuentaBancaria("acc_otra", "Vista", "····9999", "CLP", 10_000),
        CuentaBancaria("acc_4321", "Corriente", "····4321", "CLP", 250_000),
    ]
    tarjeta = _crear_tarjeta(cliente, cabecera, ultimos4="4321")

    assert cliente.post(
        f"/tarjetas/{tarjeta['id']}/vincular-fintoc",
        json={"exchange_token": "exch_ok"},
    ).status_code == 401

    resp = cliente.post(
        f"/tarjetas/{tarjeta['id']}/vincular-fintoc",
        json={"exchange_token": "exch_ok"},
        headers=cabecera,
    )
    assert resp.status_code == 200, resp.text
    datos = resp.json()
    assert datos["tarjeta_id"] == tarjeta["id"]
    assert datos["esta_vinculada"] is True
    assert datos["fecha_vinculacion"] is not None
    assert "link_ok" not in resp.text
    assert "acc_4321" not in resp.text

    with cliente.fabrica() as sesion:
        fila = sesion.execute(
            text(
                "SELECT esta_vinculada, link_token_cifrado, fintoc_account_id "
                "FROM tarjetas WHERE id = :id"
            ),
            {"id": tarjeta["id"].replace("-", "")},
        ).first()
        assert fila is not None
        assert bool(fila[0]) is True
        assert fila[1] is not None and "link_ok" not in fila[1]
        assert CifradorFernet(CLAVE_CIFRADO).descifrar(fila[1]) == "link_ok"
        assert fila[2] == "acc_4321"

    # Reintentar vincular la misma tarjeta falla con 409 y no consume el exchange_token
    cliente.banco.exchange_valido = "exch_nuevo"
    r_rep = cliente.post(
        f"/tarjetas/{tarjeta['id']}/vincular-fintoc",
        json={"exchange_token": "exch_nuevo"},
        headers=cabecera,
    )
    assert r_rep.status_code == 409
    assert "exch_nuevo" not in cliente.banco.exchanges_usados

    # Vincular otra tarjeta a la misma cuenta Fintoc también da 409
    otra = _crear_tarjeta(cliente, cabecera, ultimos4="4321")
    assert cliente.post(
        f"/tarjetas/{otra['id']}/vincular-fintoc",
        json={"exchange_token": "exch_nuevo"},
        headers=cabecera,
    ).status_code == 409


def test_sincronizar_filtra_por_fecha_vinculacion_mapea_signos_y_no_duplica():
    cliente = crear_cliente()
    cabecera = _entrar(cliente)
    cliente.banco.cuentas = [CuentaBancaria("acc_1", "Corriente", "····4321", "CLP", 500_000)]
    tarjeta = _crear_tarjeta(cliente, cabecera, ultimos4="4321")

    # Sin vincular devuelve 409
    assert (
        cliente.post(f"/tarjetas/{tarjeta['id']}/sincronizar", headers=cabecera).status_code
        == 409
    )

    vinc = cliente.post(
        f"/tarjetas/{tarjeta['id']}/vincular-fintoc",
        json={"exchange_token": "exch_ok"},
        headers=cabecera,
    ).json()
    fecha_vinc = datetime.fromisoformat(vinc["fecha_vinculacion"].replace("Z", "+00:00"))

    ayer = fecha_vinc - timedelta(days=1)
    hace_un_min = fecha_vinc - timedelta(minutes=1)
    despues_1 = fecha_vinc + timedelta(seconds=1)
    despues_2 = fecha_vinc + timedelta(seconds=2)

    cliente.banco.movimientos = [
        MovimientoBancario(
            "mov_ayer", ayer.date(), -15_000, "Antiguo ayer", "CLP", fecha_hora=ayer
        ),
        MovimientoBancario(
            "mov_min_antes",
            hace_un_min.date(),
            50_000,
            "Antiguo por hora",
            "CLP",
            fecha_hora=hace_un_min,
        ),
        MovimientoBancario(
            "mov_ingreso",
            despues_1.date(),
            250_000,
            "Transferencia recibida",
            "CLP",
            fecha_hora=despues_1,
        ),
        MovimientoBancario(
            "mov_gasto",
            despues_2.date(),
            -32_500,
            "Compra comercio",
            "CLP",
            fecha_hora=despues_2,
        ),
    ]

    r_sync = cliente.post(f"/tarjetas/{tarjeta['id']}/sincronizar", headers=cabecera)
    assert r_sync.status_code == 200, r_sync.text
    assert r_sync.json() == {"nuevos": 2, "anteriores_ignorados": 2, "ya_registrados": 0}
    assert len(cliente.banco.desdes) == 1 and cliente.banco.desdes[0] is not None

    # Segunda sincronización no duplica
    r_sync2 = cliente.post(f"/tarjetas/{tarjeta['id']}/sincronizar", headers=cabecera)
    assert r_sync2.status_code == 200
    assert r_sync2.json() == {"nuevos": 0, "anteriores_ignorados": 2, "ya_registrados": 2}

    pend = cliente.get("/movimientos-pendientes", headers=cabecera)
    assert pend.status_code == 200
    items = pend.json()
    assert len(items) == 2
    por_tipo = {i["tipo"]: i for i in items}
    assert por_tipo["INGRESO"]["monto"] == 250_000
    assert por_tipo["GASTO"]["monto"] == 32_500
    assert por_tipo["GASTO"]["tarjeta_id"] == tarjeta["id"]
    assert por_tipo["GASTO"]["tarjeta_ultimos4"] == "4321"

    # Aislamiento: otro usuario no ve los pendientes
    otro = _entrar(cliente, "luis@correo.cl")
    assert cliente.get("/movimientos-pendientes", headers=otro).json() == []


def test_confirmar_ingreso_y_gasto_y_descartar_pendiente():
    cliente = crear_cliente()
    cabecera = _entrar(cliente)
    cliente.banco.cuentas = [CuentaBancaria("acc_1", "Corriente", "····4321", "CLP", 500_000)]
    tarjeta = _crear_tarjeta(cliente, cabecera, ultimos4="4321", tipo="credito")
    vinc = cliente.post(
        f"/tarjetas/{tarjeta['id']}/vincular-fintoc",
        json={"exchange_token": "exch_ok"},
        headers=cabecera,
    ).json()
    fecha_vinc = datetime.fromisoformat(vinc["fecha_vinculacion"].replace("Z", "+00:00"))
    despues = fecha_vinc + timedelta(seconds=5)
    cliente.banco.movimientos = [
        MovimientoBancario("mov_in", despues.date(), 400_000, "Abono", "CLP", fecha_hora=despues),
        MovimientoBancario("mov_out", despues.date(), -20_000, "Cargo", "CLP", fecha_hora=despues),
        MovimientoBancario(
            "mov_drop", despues.date(), -5_000, "Descartar", "CLP", fecha_hora=despues
        ),
    ]
    cliente.post(f"/tarjetas/{tarjeta['id']}/sincronizar", headers=cabecera)
    pendientes = cliente.get("/movimientos-pendientes", headers=cabecera).json()
    assert len(pendientes) == 3

    p_ing = next(p for p in pendientes if p["tipo"] == "INGRESO")
    gastos_pend = [p for p in pendientes if p["tipo"] == "GASTO"]
    p_gasto = next(p for p in gastos_pend if p["monto"] == 20_000)
    p_desc = next(p for p in gastos_pend if p["monto"] == 5_000)

    # Ingreso sin descripción falla 422
    assert (
        cliente.post(
            f"/movimientos-pendientes/{p_ing['id']}/confirmar",
            json={"descripcion": "   "},
            headers=cabecera,
        ).status_code
        == 422
    )
    # Confirmar ingreso crea el ingreso, su reparto 50/25/15/10 y lo asocia a la tarjeta
    r_ing = cliente.post(
        f"/movimientos-pendientes/{p_ing['id']}/confirmar",
        json={"descripcion": "Pago proyecto freelance"},
        headers=cabecera,
    )
    assert r_ing.status_code == 200, r_ing.text
    assert r_ing.json()["tipo"] == "ingreso"
    assert r_ing.json()["monto"] == 400_000
    assert r_ing.json()["descripcion"] == "Pago proyecto freelance"

    # Reconfirmar da 409
    assert (
        cliente.post(
            f"/movimientos-pendientes/{p_ing['id']}/confirmar",
            json={"descripcion": "Repetido"},
            headers=cabecera,
        ).status_code
        == 409
    )

    # Gasto sin categoría da 422
    assert (
        cliente.post(
            f"/movimientos-pendientes/{p_gasto['id']}/confirmar",
            json={},
            headers=cabecera,
        ).status_code
        == 422
    )
    # Confirmar gasto crea el gasto en la categoría elegida
    r_gas = cliente.post(
        f"/movimientos-pendientes/{p_gasto['id']}/confirmar",
        json={"categoria": "entretenimiento"},
        headers=cabecera,
    )
    assert r_gas.status_code == 200, r_gas.text
    assert r_gas.json()["tipo"] == "gasto"
    assert r_gas.json()["categoria"] == "entretenimiento"

    # Descartar
    assert (
        cliente.post(
            f"/movimientos-pendientes/{p_desc['id']}/descartar", headers=cabecera
        ).status_code
        == 204
    )
    assert cliente.get("/movimientos-pendientes", headers=cabecera).json() == []

    # La tarjeta refleja ambos: ingresos y gastos
    det = cliente.get(f"/tarjetas/{tarjeta['id']}", headers=cabecera).json()
    assert det["esta_vinculada"] is True
    assert det["ingresado_mes"] == 400_000
    assert det["gastado_mes"] == 20_000
    assert len(det["ingresos"]) == 1
    assert det["ingresos"][0]["descripcion"] == "Pago proyecto freelance"
    assert len(det["gastos"]) == 1
    assert det["gastos"][0]["categoria"] == "entretenimiento"

    # El ingreso confirmado propuso las confirmaciones de inversión y estabilidad
    confs = cliente.get("/confirmaciones/pendientes", headers=cabecera).json()
    assert sorted(c["categoria"] for c in confs) == ["estabilidad", "inversion"]


def test_webhook_fintoc_valida_firma_y_registra_movimientos():
    cliente = crear_cliente()
    cabecera = _entrar(cliente)
    cliente.banco.cuentas = [CuentaBancaria("acc_wh", "Corriente", "····4321", "CLP", 500_000)]
    tarjeta = _crear_tarjeta(cliente, cabecera, ultimos4="4321")
    vinc = cliente.post(
        f"/tarjetas/{tarjeta['id']}/vincular-fintoc",
        json={"exchange_token": "exch_ok"},
        headers=cabecera,
    ).json()
    fecha_vinc = datetime.fromisoformat(vinc["fecha_vinculacion"].replace("Z", "+00:00"))
    despues = (fecha_vinc + timedelta(seconds=10)).isoformat()
    antes = (fecha_vinc - timedelta(minutes=5)).isoformat()

    payload = {
        "type": "account.movements.created",
        "data": {
            "account_id": "acc_wh",
            "movements": [
                {"id": "wh_ant", "amount": -1000, "post_date": antes},
                {"id": "wh_nuevo", "amount": -12500, "post_date": despues},
            ],
        },
    }
    cuerpo = json.dumps(payload).encode("utf-8")

    # Sin firma -> 401
    assert (
        cliente.post(
            "/webhooks/fintoc",
            content=cuerpo,
            headers={"Content-Type": "application/json"},
        ).status_code
        == 401
    )
    # Firma inválida -> 401
    assert (
        cliente.post(
            "/webhooks/fintoc",
            content=cuerpo,
            headers={CABECERA_FIRMA: "t=1,v1=bad", "Content-Type": "application/json"},
        ).status_code
        == 401
    )

    # Firma válida -> 200 y solo guarda el movimiento posterior
    firma = firmar(SECRETO_WEBHOOK, cuerpo, int(time.time()))
    r_ok = cliente.post(
        "/webhooks/fintoc",
        content=cuerpo,
        headers={CABECERA_FIRMA: firma, "Content-Type": "application/json"},
    )
    assert r_ok.status_code == 200, r_ok.text
    assert r_ok.json() == {"estado": "ok", "nuevos": 1}

    pend = cliente.get("/movimientos-pendientes", headers=cabecera).json()
    assert len(pend) == 1
    assert pend[0]["monto"] == 12_500
    assert pend[0]["tipo"] == "GASTO"


def test_servicio_sincronizar_movimientos_directo_y_eliminar_cuenta():
    from app.infraestructura.repositorio_pendientes_sql import RepositorioPendientesSQL
    from app.infraestructura.repositorio_tarjetas_sql import RepositorioTarjetasSQL

    cliente = crear_cliente()
    cabecera = _entrar(cliente)
    cliente.banco.cuentas = [CuentaBancaria("acc_srv", "Vista", "····0011", "CLP", 10_000)]
    tarjeta = _crear_tarjeta(cliente, cabecera, ultimos4="0011", tipo="debito")
    vinc = cliente.post(
        f"/tarjetas/{tarjeta['id']}/vincular-fintoc",
        json={"exchange_token": "exch_ok"},
        headers=cabecera,
    ).json()
    fecha_vinc = datetime.fromisoformat(vinc["fecha_vinculacion"].replace("Z", "+00:00"))
    despues = fecha_vinc + timedelta(seconds=3)
    cliente.banco.movimientos = [
        MovimientoBancario("mov_srv", despues.date(), 90_000, "Sueldo", "CLP", fecha_hora=despues)
    ]

    with cliente.fabrica() as sesion:
        res = sincronizar_movimientos(
            UUID(tarjeta["id"]),
            tarjetas=RepositorioTarjetasSQL(sesion),
            pendientes=RepositorioPendientesSQL(sesion),
            proveedor=cliente.banco,
            cifrador=CifradorFernet(CLAVE_CIFRADO),
        )
        assert res.nuevos == 1

    # Eliminar la cuenta borra tarjetas y movimientos_pendientes sin violar FK
    r_del = cliente.post("/yo/eliminar", json={"contrasena": "Clave1234"}, headers=cabecera)
    assert r_del.status_code == 204

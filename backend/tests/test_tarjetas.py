"""Prueba las reglas del tarjetero (dominio) y sus casos de uso, sin base de datos."""

from datetime import date
from uuid import UUID, uuid4

import pytest

from app.casos_de_uso.tarjetas import (
    crear_tarjeta,
    eliminar_tarjeta,
    listar_tarjetas,
    obtener_tarjeta,
)
from app.dominio.errores import TarjetaInvalida, TarjetaNoEncontrada
from app.dominio.tarjeta import (
    GastoDeTarjeta,
    Tarjeta,
    TipoTarjeta,
    inicio_del_ciclo,
    proximo_pago,
    validar_cupo,
    validar_dia_pago,
    validar_ultimos4,
)

ANA = uuid4()
LUIS = uuid4()
HOY = date(2026, 11, 14)


class RepositorioTarjetasEnMemoria:
    """Doble de prueba: guarda tarjetas y gastos (fecha, monto) en memoria."""

    def __init__(self) -> None:
        self.tarjetas: dict[UUID, Tarjeta] = {}
        self.gastos: list[tuple[UUID, UUID, date, int]] = []  # usuario, tarjeta, fecha, monto

    def guardar_tarjeta(self, tarjeta: Tarjeta) -> None:
        self.tarjetas[tarjeta.id] = tarjeta

    def listar_tarjetas(self, usuario_id: UUID) -> list[Tarjeta]:
        propias = [t for t in self.tarjetas.values() if t.usuario_id == usuario_id]
        return sorted(propias, key=lambda t: t.creada_en)

    def buscar_tarjeta(self, usuario_id: UUID, tarjeta_id: UUID) -> Tarjeta | None:
        t = self.tarjetas.get(tarjeta_id)
        return t if t is not None and t.usuario_id == usuario_id else None

    def eliminar_tarjeta(self, usuario_id: UUID, tarjeta_id: UUID) -> bool:
        if self.buscar_tarjeta(usuario_id, tarjeta_id) is None:
            return False
        del self.tarjetas[tarjeta_id]
        return True

    def gastado_en_tarjeta(
        self, usuario_id: UUID, tarjeta_id: UUID, desde: date, hasta: date
    ) -> int:
        return sum(
            monto
            for u, t, f, monto in self.gastos
            if u == usuario_id and t == tarjeta_id and desde <= f <= hasta
        )

    def ultimos_gastos(
        self, usuario_id: UUID, tarjeta_id: UUID, limite: int
    ) -> list[GastoDeTarjeta]:
        filas = [
            (f, monto)
            for u, t, f, monto in self.gastos
            if u == usuario_id and t == tarjeta_id
        ]
        filas.sort(reverse=True)
        return [
            GastoDeTarjeta(id=uuid4(), monto=m, categoria="necesidades", descripcion="x", fecha=f)
            for f, m in filas[:limite]
        ]

    def ingresado_en_tarjeta(
        self, usuario_id: UUID, tarjeta_id: UUID, desde: date, hasta: date
    ) -> int:
        return 0  # estas pruebas solo ven gastos

    def ultimos_ingresos(self, usuario_id: UUID, tarjeta_id: UUID, limite: int) -> list:
        return []


def credito(repo, **extra):
    datos = {
        "alias": "Visa Falabella",
        "banco": "Banco Falabella",
        "tipo": TipoTarjeta.CREDITO,
        "ultimos4": "1234",
        "color": "verde",
        "cupo": 1_000_000,
        "dia_pago": 20,
    }
    datos.update(extra)
    return crear_tarjeta(
        ANA,
        datos["alias"],
        datos["banco"],
        datos["tipo"],
        datos["ultimos4"],
        datos["color"],
        datos["cupo"],
        datos["dia_pago"],
        repo,
        hoy=HOY,
    )


# --- fechas de pago ---------------------------------------------------------------------------


def test_proximo_pago_este_mes_si_aun_no_llega():
    assert proximo_pago(20, date(2026, 11, 14)) == date(2026, 11, 20)


def test_proximo_pago_hoy_cuenta_como_este_mes():
    assert proximo_pago(14, date(2026, 11, 14)) == date(2026, 11, 14)


def test_proximo_pago_pasa_al_mes_siguiente_si_ya_paso():
    assert proximo_pago(10, date(2026, 11, 14)) == date(2026, 12, 10)


def test_proximo_pago_cruza_de_diciembre_a_enero():
    assert proximo_pago(5, date(2026, 12, 20)) == date(2027, 1, 5)


def test_dia_31_se_ajusta_al_ultimo_dia_de_un_mes_corto():
    assert proximo_pago(31, date(2026, 2, 10)) == date(2026, 2, 28)
    assert proximo_pago(31, date(2026, 4, 10)) == date(2026, 4, 30)


def test_inicio_del_ciclo_es_el_dia_siguiente_al_pago_anterior():
    # Hoy 14-nov, paga el 20: el pago anterior fue el 20-oct, el ciclo parte el 21-oct.
    assert inicio_del_ciclo(20, date(2026, 11, 14)) == date(2026, 10, 21)
    # Hoy 14-nov, paga el 10: el próximo es 10-dic, el anterior fue 10-nov, parte el 11-nov.
    assert inicio_del_ciclo(10, date(2026, 11, 14)) == date(2026, 11, 11)


def test_inicio_del_ciclo_en_enero_mira_diciembre():
    assert inicio_del_ciclo(15, date(2027, 1, 5)) == date(2026, 12, 16)


# --- validaciones -----------------------------------------------------------------------------


@pytest.mark.parametrize(
    "valor", ["123", "12345", "abcd", "12 4", "", "1234 5678 9012 3456", "١٢٣٤"]
)
def test_solo_se_aceptan_exactamente_cuatro_digitos(valor):
    with pytest.raises(TarjetaInvalida):
        validar_ultimos4(valor)


def test_cuatro_digitos_validos():
    assert validar_ultimos4(" 0042 ") == "0042"


def test_debito_no_admite_cupo_ni_dia_de_pago():
    with pytest.raises(TarjetaInvalida):
        validar_cupo(500_000, TipoTarjeta.DEBITO)
    with pytest.raises(TarjetaInvalida):
        validar_dia_pago(10, TipoTarjeta.DEBITO)


@pytest.mark.parametrize("dia", [0, 32, -1, True, 10.5])
def test_dia_de_pago_fuera_de_rango(dia):
    with pytest.raises(TarjetaInvalida):
        validar_dia_pago(dia, TipoTarjeta.CREDITO)


@pytest.mark.parametrize("cupo", [0, -5, True, 1.5, 1_000_000_001])
def test_cupo_invalido(cupo):
    with pytest.raises(TarjetaInvalida):
        validar_cupo(cupo, TipoTarjeta.CREDITO)


# --- casos de uso -----------------------------------------------------------------------------


def test_crear_credito_calcula_proximo_pago_y_cupo_completo():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo)
    assert r.tarjeta.ultimos4 == "1234"
    assert r.proximo_pago == date(2026, 11, 20)
    assert r.dias_para_pago == 6
    assert (r.gastado_mes, r.por_pagar, r.cupo_disponible) == (0, 0, 1_000_000)


def test_credito_sin_dia_de_pago_no_calcula_ciclo():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo, dia_pago=None)
    assert (r.proximo_pago, r.por_pagar, r.cupo_disponible) == (None, None, None)


def test_debito_solo_informa_lo_gastado_en_el_mes():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo, tipo=TipoTarjeta.DEBITO, cupo=None, dia_pago=None)
    assert r.por_pagar is None and r.cupo_disponible is None and r.gastado_mes == 0


def test_por_pagar_cuenta_desde_el_pago_anterior_y_el_mes_cuenta_el_calendario():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo)
    tid = r.tarjeta.id
    repo.gastos += [
        (ANA, tid, date(2026, 10, 20), 40_000),  # antes del ciclo (el pago fue el 20-oct)
        (ANA, tid, date(2026, 10, 25), 100_000),  # en el ciclo, pero de octubre
        (ANA, tid, date(2026, 11, 3), 60_000),  # en el ciclo y en noviembre
        (LUIS, tid, date(2026, 11, 3), 999_999),  # de otra persona: no cuenta
    ]
    [resumen] = listar_tarjetas(ANA, repo, hoy=HOY)
    assert resumen.por_pagar == 160_000
    assert resumen.gastado_mes == 60_000
    assert resumen.cupo_disponible == 840_000


def test_el_cupo_disponible_puede_quedar_negativo_y_no_se_oculta():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo, cupo=100_000)
    repo.gastos.append((ANA, r.tarjeta.id, date(2026, 11, 1), 150_000))
    [resumen] = listar_tarjetas(ANA, repo, hoy=HOY)
    assert resumen.cupo_disponible == -50_000


def test_maximo_de_diez_tarjetas():
    repo = RepositorioTarjetasEnMemoria()
    for _ in range(10):
        credito(repo)
    with pytest.raises(TarjetaInvalida):
        credito(repo)


def test_detalle_trae_los_gastos_mas_recientes_primero():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo)
    repo.gastos += [(ANA, r.tarjeta.id, date(2026, 11, d), d * 1000) for d in (2, 9, 5)]
    detalle = obtener_tarjeta(ANA, r.tarjeta.id, repo, hoy=HOY)
    assert [g.fecha.day for g in detalle.gastos] == [9, 5, 2]


def test_tarjeta_de_otra_persona_no_se_ve_ni_se_borra():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo)
    with pytest.raises(TarjetaNoEncontrada):
        obtener_tarjeta(LUIS, r.tarjeta.id, repo)
    with pytest.raises(TarjetaNoEncontrada):
        eliminar_tarjeta(LUIS, r.tarjeta.id, repo)
    assert listar_tarjetas(LUIS, repo) == []


def test_eliminar_tarjeta_propia():
    repo = RepositorioTarjetasEnMemoria()
    r = credito(repo)
    eliminar_tarjeta(ANA, r.tarjeta.id, repo)
    assert listar_tarjetas(ANA, repo) == []


def test_la_tarjeta_guardada_no_tiene_campos_para_numero_completo_ni_cvv():
    campos = set(Tarjeta.__dataclass_fields__)
    assert not ({"numero", "cvv", "clave", "numero_completo"} & campos)

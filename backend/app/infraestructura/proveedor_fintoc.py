"""Adaptador de Fintoc (solo lectura): cuentas y movimientos de un enlace.

La clave secreta (FINTOC_SECRET_KEY) vive solo en el servidor; nunca viaja al teléfono ni a la
página. Usa la librería estándar (urllib) para no sumar dependencias.
"""

import json
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable
from datetime import date, datetime, time, timezone

from app.dominio.banco import (
    BancoNoDisponible,
    CuentaBancaria,
    EnlaceBancarioInvalido,
    EnlaceFintoc,
    MovimientoBancario,
)

URL_BASE = "https://api.fintoc.com/v1"
SEGUNDOS_DE_ESPERA = 10
POR_PAGINA = 100

# (url, clave secreta) -> (código HTTP, cuerpo). Se puede reemplazar en las pruebas.
Pedir = Callable[[str, str], tuple[int, str]]
# (url, clave secreta, cuerpo JSON) -> (código HTTP, cuerpo). Para las llamadas POST.
Enviar = Callable[[str, str, dict], tuple[int, str]]


def pedir_por_internet(url: str, clave: str) -> tuple[int, str]:
    # urlopen también acepta file:// y otros esquemas: solo se habla con la API de Fintoc.
    if not url.startswith(URL_BASE):
        raise ValueError("La dirección no pertenece a la API de Fintoc")
    peticion = urllib.request.Request(
        url,
        headers={
            "Authorization": clave.strip(),
            "Accept": "application/json",
            "User-Agent": "HelpFinance/1.0",
        },
    )
    try:
        # La dirección se validó arriba: siempre es https://api.fintoc.com.
        with urllib.request.urlopen(  # nosec B310
            peticion, timeout=SEGUNDOS_DE_ESPERA
        ) as respuesta:
            return respuesta.status, respuesta.read().decode("utf-8")
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode("utf-8", errors="replace")
    except (urllib.error.URLError, TimeoutError, OSError) as error:
        raise BancoNoDisponible("No se pudo conectar con Fintoc") from error


def enviar_por_internet(url: str, clave: str, cuerpo: dict) -> tuple[int, str]:
    if not url.startswith(URL_BASE):
        raise ValueError("La dirección no pertenece a la API de Fintoc")
    peticion = urllib.request.Request(
        url,
        data=json.dumps(cuerpo).encode("utf-8"),
        method="POST",
        headers={
            "Authorization": clave.strip(),
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": "HelpFinance/1.0",
        },
    )
    try:
        # La dirección se validó arriba: siempre es https://api.fintoc.com.
        with urllib.request.urlopen(  # nosec B310
            peticion, timeout=SEGUNDOS_DE_ESPERA
        ) as respuesta:
            return respuesta.status, respuesta.read().decode("utf-8")
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode("utf-8", errors="replace")
    except (urllib.error.URLError, TimeoutError, OSError) as error:
        raise BancoNoDisponible("No se pudo conectar con Fintoc") from error


class ProveedorFintoc:
    def __init__(
        self,
        clave_secreta: str,
        pedir: Pedir = pedir_por_internet,
        enviar: Enviar = enviar_por_internet,
    ) -> None:
        self._clave = clave_secreta
        self._pedir = pedir
        self._enviar = enviar

    def crear_intencion(self) -> str:
        codigo, cuerpo = self._enviar(
            f"{URL_BASE}/link_intents",
            self._clave,
            {"country": "cl", "holder_type": "individual", "product": "movements"},
        )
        datos = _objeto(codigo, cuerpo, "Fintoc rechazó la solicitud: revisa la clave secreta")
        token = datos.get("widget_token")
        if not isinstance(token, str) or not token:
            raise BancoNoDisponible("Fintoc respondió algo inesperado")
        return token

    def intercambiar(self, exchange_token: str) -> str:
        return self._intercambiar(exchange_token)[0]

    def intercambiar_con_cuentas(self, exchange_token: str) -> EnlaceFintoc:
        """Cambia el código de un solo uso del widget por el link_token y las cuentas del link.

        GET /v1/links/exchange?exchange_token=...  (Authorization: <clave secreta>)
        """
        link, datos = self._intercambiar(exchange_token)
        filas = datos.get("accounts")
        if not isinstance(filas, list):
            return EnlaceFintoc(link, self.listar_cuentas(link))
        try:
            return EnlaceFintoc(link, [_a_cuenta(f) for f in filas if isinstance(f, dict)])
        except (ValueError, TypeError, AttributeError) as error:
            raise BancoNoDisponible("Fintoc respondió cuentas inesperadas") from error

    def _intercambiar(self, exchange_token: str) -> tuple[str, dict]:
        consulta = urllib.parse.urlencode({"exchange_token": exchange_token})
        url = f"{URL_BASE}/links/exchange?{consulta}"
        codigo, cuerpo = self._pedir(url, self._clave)
        datos = _objeto(codigo, cuerpo, "El código del banco no es válido o ya se usó")
        link = datos.get("link_token")
        if not isinstance(link, str) or not link:
            raise BancoNoDisponible("Fintoc respondió algo inesperado")
        return link, datos

    def _get(self, ruta: str, parametros: dict[str, str | int]) -> list[dict]:
        url = f"{URL_BASE}{ruta}?{urllib.parse.urlencode(parametros)}"
        codigo, cuerpo = self._pedir(url, self._clave)
        if codigo >= 500:
            raise BancoNoDisponible("Fintoc no está disponible en este momento")
        if codigo != 200:
            raise EnlaceBancarioInvalido(
                "Fintoc rechazó la solicitud: revisa el link_token y la clave secreta"
            )
        try:
            datos = json.loads(cuerpo)
        except ValueError as error:
            raise BancoNoDisponible("Fintoc respondió algo inesperado") from error
        if not isinstance(datos, list):
            raise BancoNoDisponible("Fintoc respondió algo inesperado")
        return datos

    def listar_cuentas(self, link_token: str) -> list[CuentaBancaria]:
        filas = self._get("/accounts", {"link_token": link_token})
        try:
            return [_a_cuenta(fila) for fila in filas]
        except (ValueError, TypeError, AttributeError) as error:
            raise BancoNoDisponible("Fintoc respondió cuentas inesperadas") from error

    def listar_movimientos(
        self, link_token: str, cuenta_id: str, desde: date | None = None
    ) -> list[MovimientoBancario]:
        """Los movimientos de una cuenta; con `desde`, solo los publicados desde ese día."""
        cuenta = urllib.parse.quote(cuenta_id, safe="")
        parametros: dict[str, str | int] = {"link_token": link_token, "per_page": POR_PAGINA}
        if desde is not None:
            parametros["since"] = desde.isoformat()
        filas = self._get(f"/accounts/{cuenta}/movements", parametros)
        try:
            return [a_movimiento(fila) for fila in filas]
        except (ValueError, TypeError) as error:
            raise BancoNoDisponible("Fintoc respondió movimientos inesperados") from error


def _objeto(codigo: int, cuerpo: str, rechazo: str) -> dict:
    """Lee una respuesta de Fintoc que debe ser un objeto JSON."""
    if codigo >= 500:
        raise BancoNoDisponible("Fintoc no está disponible en este momento")
    if codigo not in (200, 201):
        raise EnlaceBancarioInvalido(rechazo)
    try:
        datos = json.loads(cuerpo)
    except ValueError as error:
        raise BancoNoDisponible("Fintoc respondió algo inesperado") from error
    if not isinstance(datos, dict):
        raise BancoNoDisponible("Fintoc respondió algo inesperado")
    return datos


def _a_cuenta(fila: dict) -> CuentaBancaria:
    numero = str(fila.get("number") or "")
    saldo = (fila.get("balance") or {}).get("available")
    return CuentaBancaria(
        id=str(fila.get("id", "")),
        nombre=str(fila.get("name") or fila.get("official_name") or "Cuenta"),
        numero_enmascarado=("····" + numero[-4:]) if numero else "",
        moneda=str(fila.get("currency") or "CLP"),
        saldo=saldo if isinstance(saldo, int) else None,
    )


def a_movimiento(fila: dict) -> MovimientoBancario:
    """Convierte un movimiento tal como lo entrega Fintoc. Se usa también en el webhook."""
    texto = str(fila.get("post_date") or fila.get("transaction_date") or "")
    instante = _instante(texto)
    return MovimientoBancario(
        id=str(fila.get("id", "")),
        fecha=instante.date(),
        monto=int(fila.get("amount", 0)),
        descripcion=str(fila.get("description") or fila.get("comment") or "Movimiento bancario"),
        moneda=str(fila.get("currency") or "CLP"),
        fecha_hora=instante,
    )


def _instante(texto: str) -> datetime:
    """'2026-11-16' o '2026-11-16T14:30:00.000Z' -> datetime en UTC. ValueError si no sirve."""
    if len(texto) <= 10:
        return datetime.combine(date.fromisoformat(texto), time.min, tzinfo=timezone.utc)
    momento = datetime.fromisoformat(texto.replace("Z", "+00:00"))
    if momento.tzinfo is None:
        return momento.replace(tzinfo=timezone.utc)
    return momento.astimezone(timezone.utc)

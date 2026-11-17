"""Webhooks de Fintoc: comprobar la firma y leer los movimientos que trae el evento.

Fintoc firma cada webhook con el secreto del endpoint (FINTOC_WEBHOOK_SECRET). La cabecera
`Fintoc-Signature` trae `t=<segundos unix>,v1=<firma>`, donde la firma es el HMAC-SHA256 en
hexadecimal de `"<t>.<cuerpo exacto recibido>"`. Sin una firma válida el evento se rechaza: sin
eso cualquiera podría inventar movimientos.
"""

import hashlib
import hmac
import time

from app.dominio.banco import MovimientoBancario
from app.infraestructura.proveedor_fintoc import a_movimiento

CABECERA_FIRMA = "Fintoc-Signature"
TOLERANCIA_SEGUNDOS = 300  # un evento más viejo que esto podría ser una repetición robada
EVENTOS_DE_MOVIMIENTOS = frozenset(
    {
        "account.movements.created",
        # Fintoc avisa así que una actualización de la cuenta terminó (puede traer novedades).
        "account.refresh_intent.succeeded",
    }
)


def firmar(secreto: str, cuerpo: bytes, momento: int) -> str:
    """Genera la cabecera de firma (la usan las pruebas; Fintoc hace lo mismo de su lado)."""
    firma = hmac.new(
        secreto.encode("utf-8"), f"{momento}.".encode() + cuerpo, hashlib.sha256
    ).hexdigest()
    return f"t={momento},v1={firma}"


def firma_valida(
    secreto: str,
    cuerpo: bytes,
    cabecera: str | None,
    ahora: float | None = None,
    tolerancia: int = TOLERANCIA_SEGUNDOS,
) -> bool:
    """True solo si la firma corresponde al cuerpo (formato `t=...,v1=...` o HMAC hex directo)."""
    if not secreto or not cabecera:
        return False
    limpia = cabecera.strip()
    if "t=" not in limpia:
        esperada_directa = hmac.new(
            secreto.encode("utf-8"), cuerpo, hashlib.sha256
        ).hexdigest()
        return hmac.compare_digest(esperada_directa, limpia)
    partes: dict[str, list[str]] = {}
    for trozo in limpia.split(","):
        clave, _, valor = trozo.strip().partition("=")
        partes.setdefault(clave, []).append(valor)
    try:
        momento = int(partes.get("t", [""])[0])
    except ValueError:
        return False
    if abs((ahora if ahora is not None else time.time()) - momento) > tolerancia:
        return False
    esperada = hmac.new(
        secreto.encode("utf-8"), f"{momento}.".encode() + cuerpo, hashlib.sha256
    ).hexdigest()
    # compare_digest: tarda lo mismo acierte o falle, para no filtrar la firma poco a poco.
    return any(hmac.compare_digest(esperada, f) for f in partes.get("v1", []))


def _texto(valor: object) -> str | None:
    return valor if isinstance(valor, str) and valor else None


def cuenta_del_evento(datos: dict) -> str | None:
    """El id de la cuenta de Fintoc a la que se refiere el evento, si lo trae."""
    for clave in ("account_id", "refreshed_object_id"):
        if (cuenta := _texto(datos.get(clave))) is not None:
            return cuenta
    cuenta_anidada = datos.get("account")
    if isinstance(cuenta_anidada, dict):
        return _texto(cuenta_anidada.get("id"))
    if datos.get("object") == "account" or "amount" not in datos:
        return _texto(datos.get("id"))
    return None


def movimientos_del_evento(datos: dict) -> list[MovimientoBancario]:
    """Los movimientos que el evento trae dentro (puede ser uno solo o una lista).

    Lo que no se entiende se descarta: si el evento solo avisa, se consultará a Fintoc.
    """
    candidatos: list[object] = []
    if isinstance(datos.get("movements"), list):
        candidatos.extend(datos["movements"])
    elif "amount" in datos and "id" in datos:
        candidatos.append(datos)
    elif isinstance(datos.get("movement"), dict):
        candidatos.append(datos["movement"])
    movimientos: list[MovimientoBancario] = []
    for fila in candidatos:
        if not isinstance(fila, dict):
            continue
        try:
            movimientos.append(a_movimiento(fila))
        except (ValueError, TypeError):
            continue
    return movimientos

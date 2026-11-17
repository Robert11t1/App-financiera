"""Configuración centralizada (variables de entorno y utilidades criptográficas Fernet).

Las llaves viven en `.env` y nunca en el código fuente.
"""

import os

from cryptography.fernet import Fernet

from app.configuracion import (
    clave_cifrado_link_token,
    fintoc_public_key,
    fintoc_secret_key,
    fintoc_webhook_secret,
    generar_clave_fernet,
    origenes_cors,
    url_base_de_datos,
)

FINTOC_SECRET_KEY: str | None = fintoc_secret_key()
FINTOC_PUBLIC_KEY: str | None = fintoc_public_key()
FINTOC_WEBHOOK_SECRET: str | None = fintoc_webhook_secret()
LINK_TOKEN: str | None = os.environ.get("LINK_TOKEN") or None
SECRET_KEY: str | None = os.environ.get("SECRET_KEY") or None


def obtener_fernet() -> Fernet:
    """Construye una instancia `Fernet` usando `LINK_TOKEN` (o `SECRET_KEY` como respaldo)."""
    clave = clave_cifrado_link_token()
    if not clave:
        raise RuntimeError(
            "Falta LINK_TOKEN o SECRET_KEY en el entorno para cifrar los link_token de Fintoc."
        )
    return Fernet(clave.encode("ascii"))


def cifrar_link_token(link_token: str) -> str:
    """Cifra el `link_token` de Fintoc antes de persistirlo en PostgreSQL."""
    return obtener_fernet().encrypt(link_token.encode("utf-8")).decode("ascii")


def descifrar_link_token(token_cifrado: str) -> str:
    """Descifra un `link_token` almacenado para consultar la API de Fintoc."""
    return obtener_fernet().decrypt(token_cifrado.encode("ascii")).decode("utf-8")


__all__ = [
    "FINTOC_PUBLIC_KEY",
    "FINTOC_SECRET_KEY",
    "FINTOC_WEBHOOK_SECRET",
    "LINK_TOKEN",
    "SECRET_KEY",
    "cifrar_link_token",
    "clave_cifrado_link_token",
    "descifrar_link_token",
    "fintoc_public_key",
    "fintoc_secret_key",
    "fintoc_webhook_secret",
    "generar_clave_fernet",
    "obtener_fernet",
    "origenes_cors",
    "url_base_de_datos",
]

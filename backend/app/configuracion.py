"""Lee la configuración desde el entorno (.env). Los secretos nunca viven en el código."""

import base64
import os

from cryptography.fernet import Fernet
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from dotenv import load_dotenv

load_dotenv()


def url_base_de_datos() -> str:
    url = os.environ.get("DATABASE_URL")
    if not url:
        raise RuntimeError(
            "Falta DATABASE_URL. Copia .env.example como .env y completa los valores."
        )
    return url


def origenes_cors() -> list[str]:
    """Direcciones web autorizadas a llamar a la API desde un navegador (CORS_ORIGINS).

    Van separadas por coma. Vacío = ninguna (lo más seguro; las apps móviles no lo necesitan).
    """
    return [o.strip() for o in os.environ.get("CORS_ORIGINS", "").split(",") if o.strip()]


# --- Open Banking (Fintoc) -------------------------------------------------------------


def fintoc_secret_key() -> str | None:
    """Llave secreta de la API de Fintoc (sk_...). Solo vive en el servidor."""
    valor = (os.environ.get("FINTOC_SECRET_KEY") or "").strip()
    return valor or None


def fintoc_public_key() -> str | None:
    """Llave pública (pk_...) que el widget del frontend necesita. No es secreta."""
    valor = (os.environ.get("FINTOC_PUBLIC_KEY") or "").strip()
    return valor or None


def fintoc_webhook_secret() -> str | None:
    """Secreto con el que Fintoc firma los webhooks (para validar que vienen de Fintoc)."""
    valor = (os.environ.get("FINTOC_WEBHOOK_SECRET") or "").strip()
    return valor or None


def _es_clave_fernet(texto: str) -> bool:
    try:
        return len(base64.urlsafe_b64decode(texto.encode("ascii"))) == 32
    except (ValueError, UnicodeEncodeError):
        return False


def clave_cifrado_link_token() -> str | None:
    """Clave Fernet con la que se cifra el link_token de Fintoc antes de guardarlo.

    Se toma de `LINK_TOKEN` o, si no existe, de `FINTOC_CLAVE_CIFRADO` (la clave del enlace
    bancario ya existente), `SECRET_KEY` o `FINTOC_SECRET_KEY`. Si el valor ya es una clave
    Fernet válida se usa tal cual (lo recomendado); si es un texto cualquiera se deriva una
    clave de 32 bytes con HKDF-SHA256, así cualquier secreto largo sirve. None si no hay ninguna.
    """
    for nombre in ("LINK_TOKEN", "FINTOC_CLAVE_CIFRADO", "SECRET_KEY", "FINTOC_SECRET_KEY"):
        valor = (os.environ.get(nombre) or "").strip()
        if not valor:
            continue
        if _es_clave_fernet(valor):
            return valor
        derivada = HKDF(
            algorithm=hashes.SHA256(),
            length=32,
            salt=None,
            info=b"helpfinance:fintoc:link_token",
        ).derive(valor.encode("utf-8"))
        return base64.urlsafe_b64encode(derivada).decode("ascii")
    return None


def generar_clave_fernet() -> str:
    """Una clave nueva para LINK_TOKEN (se genera una sola vez y se guarda en .env)."""
    return Fernet.generate_key().decode("ascii")

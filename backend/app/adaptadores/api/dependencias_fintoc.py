"""Piezas que las rutas de Open Banking piden: pendientes, cifrador y secreto del webhook."""

import os
from typing import Annotated

from fastapi import Depends, HTTPException
from sqlalchemy.orm import Session

from app.adaptadores.api.dependencias import obtener_sesion
from app.configuracion import clave_cifrado_link_token, fintoc_webhook_secret
from app.infraestructura.cifrador import CifradorFernet
from app.infraestructura.repositorio_pendientes_sql import RepositorioPendientesSQL


def obtener_repositorio_pendientes(
    sesion: Annotated[Session, Depends(obtener_sesion)],
) -> RepositorioPendientesSQL:
    return RepositorioPendientesSQL(sesion)


def obtener_cifrador_link_token() -> CifradorFernet:
    clave = clave_cifrado_link_token()
    if not clave:
        raise HTTPException(
            503, "La conexión bancaria no está configurada (falta LINK_TOKEN o SECRET_KEY)"
        )
    try:
        return CifradorFernet(clave)
    except ValueError as error:
        raise HTTPException(
            503, "La clave de cifrado de la conexión bancaria no es válida"
        ) from error


def obtener_secreto_webhook() -> str | None:
    secreto = fintoc_webhook_secret()
    if not secreto:
        if os.environ.get("ENTORNO", "").lower() == "produccion":
            # En producción sin secreto no se puede comprobar la firma: se rechaza todo.
            raise HTTPException(503, "Los webhooks de Fintoc no están configurados")
        return None
    return secreto

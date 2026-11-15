"""Pieza que las rutas del tarjetero piden: el repositorio de tarjetas."""

from typing import Annotated

from fastapi import Depends
from sqlalchemy.orm import Session

from app.adaptadores.api.dependencias import obtener_sesion
from app.infraestructura.repositorio_tarjetas_sql import RepositorioTarjetasSQL


def obtener_repositorio_tarjetas(
    sesion: Annotated[Session, Depends(obtener_sesion)],
) -> RepositorioTarjetasSQL:
    return RepositorioTarjetasSQL(sesion)

"""Servicio de integración con Fintoc (Open Banking).

Provee la interfaz esperada en `app.services.fintoc_service`, delegando la lógica de dominio
y casos de uso a `app.casos_de_uso.fintoc_service`.
"""

from uuid import UUID

from app.adaptadores.api.dependencias import _fabrica_de_sesiones
from app.casos_de_uso import fintoc_service as _casos_de_uso
from app.casos_de_uso.fintoc_service import (
    ResultadoSincronizacion,
    elegir_cuenta,
    recibir_evento_de_cuenta,
    registrar_movimientos_bancarios,
    sincronizar_tarjeta_de_usuario,
)
from app.casos_de_uso.puertos_bancos import Cifrador, ProveedorBancario
from app.casos_de_uso.puertos_pendientes import RepositorioPendientes
from app.casos_de_uso.puertos_tarjetas import RepositorioTarjetas
from app.configuracion import clave_cifrado_link_token, fintoc_secret_key
from app.dominio.banco import EnlaceFintoc
from app.dominio.tarjeta import Tarjeta
from app.infraestructura.cifrador import CifradorFernet
from app.infraestructura.proveedor_fintoc import ProveedorFintoc
from app.infraestructura.repositorio_pendientes_sql import RepositorioPendientesSQL
from app.infraestructura.repositorio_tarjetas_sql import RepositorioTarjetasSQL


def _obtener_proveedor_por_defecto() -> ProveedorFintoc:
    clave_fintoc = fintoc_secret_key()
    if not clave_fintoc:
        raise RuntimeError("Falta FINTOC_SECRET_KEY en el entorno.")
    return ProveedorFintoc(clave_fintoc)


def _obtener_cifrador_por_defecto() -> CifradorFernet:
    clave_cifrado = clave_cifrado_link_token()
    if not clave_cifrado:
        raise RuntimeError("Falta LINK_TOKEN o SECRET_KEY en el entorno.")
    return CifradorFernet(clave_cifrado)


def intercambiar_exchange_token(
    exchange_token: str,
    proveedor: ProveedorBancario | None = None,
) -> EnlaceFintoc:
    """Intercambia el `exchange_token` del widget contra `GET https://api.fintoc.com/v1/links/exchange`
    usando `FINTOC_SECRET_KEY` desde `.env` y devuelve el `link_token` junto con las cuentas."""
    prov = proveedor or _obtener_proveedor_por_defecto()
    return prov.intercambiar_con_cuentas(exchange_token.strip())


def vincular_tarjeta_fintoc(
    usuario_id: UUID,
    tarjeta_id: UUID,
    exchange_token: str,
    tarjetas: RepositorioTarjetas | None = None,
    proveedor: ProveedorBancario | None = None,
    cifrador: Cifrador | None = None,
) -> Tarjeta:
    """Vincula una tarjeta intercambiando el `exchange_token` en Fintoc y cifrando el `link_token`."""
    prov = proveedor or _obtener_proveedor_por_defecto()
    cif = cifrador or _obtener_cifrador_por_defecto()
    if tarjetas is not None:
        return _casos_de_uso.vincular_tarjeta_fintoc(
            usuario_id, tarjeta_id, exchange_token, tarjetas, prov, cif
        )
    with _fabrica_de_sesiones()() as sesion:
        repo_tarjetas = RepositorioTarjetasSQL(sesion)
        return _casos_de_uso.vincular_tarjeta_fintoc(
            usuario_id, tarjeta_id, exchange_token, repo_tarjetas, prov, cif
        )


def sincronizar_movimientos(
    tarjeta_id: UUID,
    tarjetas: RepositorioTarjetas | None = None,
    pendientes: RepositorioPendientes | None = None,
    proveedor: ProveedorBancario | None = None,
    cifrador: Cifrador | None = None,
) -> ResultadoSincronizacion:
    """Sincroniza los movimientos de una tarjeta vinculada contra la API de Fintoc.

    Puede llamarse directamente como `sincronizar_movimientos(tarjeta_id)` (creando sus
    dependencias por defecto desde la configuración y la sesión de base de datos) o con
    dependencias inyectadas.
    """
    prov = proveedor or _obtener_proveedor_por_defecto()
    cif = cifrador or _obtener_cifrador_por_defecto()

    if tarjetas is not None and pendientes is not None:
        return _casos_de_uso.sincronizar_movimientos(
            tarjeta_id, tarjetas, pendientes, prov, cif
        )

    with _fabrica_de_sesiones()() as sesion:
        repo_tarjetas = tarjetas or RepositorioTarjetasSQL(sesion)
        repo_pendientes = pendientes or RepositorioPendientesSQL(sesion)
        return _casos_de_uso.sincronizar_movimientos(
            tarjeta_id, repo_tarjetas, repo_pendientes, prov, cif
        )


__all__ = [
    "ResultadoSincronizacion",
    "elegir_cuenta",
    "intercambiar_exchange_token",
    "recibir_evento_de_cuenta",
    "registrar_movimientos_bancarios",
    "sincronizar_movimientos",
    "sincronizar_tarjeta_de_usuario",
    "vincular_tarjeta_fintoc",
]

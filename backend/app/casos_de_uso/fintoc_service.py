"""Open Banking con Fintoc: vincular una tarjeta y recibir sus movimientos nuevos.

Reglas de oro:
- El dinero nunca pasa por la app: solo se LEE lo que el banco informa.
- El link_token se guarda CIFRADO y nunca sale del servidor.
- Solo importan los movimientos ocurridos DESDE el momento de la vinculación.
- Del movimiento solo se guarda monto, tipo, fecha e id de Fintoc (nada de glosas ni RUT).
- Nada se registra como ingreso o gasto sin que la persona lo confirme (ver
  `movimientos_pendientes.py`).
"""

from dataclasses import dataclass
from datetime import datetime, timezone
from uuid import UUID, uuid4

from app.casos_de_uso.puertos_bancos import Cifrador, ProveedorBancario
from app.casos_de_uso.puertos_pendientes import RepositorioPendientes
from app.casos_de_uso.puertos_tarjetas import RepositorioTarjetas
from app.dominio.banco import CuentaBancaria, EnlaceBancarioInvalido, MovimientoBancario
from app.dominio.errores import TarjetaNoEncontrada, TarjetaNoVinculada, TarjetaYaVinculada
from app.dominio.movimiento_pendiente import (
    es_posterior_a_vinculacion,
    fecha_de_calendario,
    pendiente_desde_banco,
)
from app.dominio.tarjeta import Tarjeta

LARGO_MAXIMO_EXCHANGE_TOKEN = 200


@dataclass(frozen=True)
class ResultadoSincronizacion:
    nuevos: int  # movimientos que quedaron pendientes de clasificar
    anteriores_ignorados: int  # ocurridos antes de la vinculación: no se importan
    ya_registrados: int  # Fintoc los repitió y ya estaban


def _ultimos4_de(cuenta: CuentaBancaria) -> str:
    return cuenta.numero_enmascarado[-4:]


def elegir_cuenta(cuentas: list[CuentaBancaria], ultimos4: str) -> CuentaBancaria | None:
    """La cuenta que corresponde a la tarjeta: la de los mismos últimos 4 dígitos.

    Si ninguna coincide se usa la primera que informó el banco. None si no informó ninguna.
    """
    for cuenta in cuentas:
        if _ultimos4_de(cuenta) == ultimos4:
            return cuenta
    return cuentas[0] if cuentas else None


def vincular_tarjeta_fintoc(
    usuario_id: UUID,
    tarjeta_id: UUID,
    exchange_token: str,
    tarjetas: RepositorioTarjetas,
    proveedor: ProveedorBancario,
    cifrador: Cifrador,
    ahora: datetime | None = None,
) -> Tarjeta:
    """Cambia el exchange_token del widget por el link_token, lo guarda cifrado y fija
    `fecha_vinculacion` en este instante: de aquí en adelante se leen los movimientos."""
    codigo = exchange_token.strip()
    if not codigo or len(codigo) > LARGO_MAXIMO_EXCHANGE_TOKEN:
        raise EnlaceBancarioInvalido("El código del banco no es válido")
    tarjeta = tarjetas.buscar_tarjeta(usuario_id, tarjeta_id)
    if tarjeta is None:
        raise TarjetaNoEncontrada("No existe esa tarjeta")
    if tarjeta.esta_vinculada:
        # Se revisa ANTES de gastar el código: el exchange_token sirve una sola vez.
        raise TarjetaYaVinculada("Esta tarjeta ya está vinculada con tu banco")

    enlace = proveedor.intercambiar_con_cuentas(codigo)
    cuenta = elegir_cuenta(enlace.cuentas, tarjeta.ultimos4)
    if cuenta is None:
        raise EnlaceBancarioInvalido("El banco no informó ninguna cuenta para vincular")
    if tarjetas.buscar_tarjeta_por_cuenta_fintoc(cuenta.id) is not None:
        raise TarjetaYaVinculada("Esa cuenta del banco ya está vinculada a una tarjeta")

    momento = ahora or datetime.now(timezone.utc)
    vinculada = tarjetas.vincular_tarjeta(
        usuario_id, tarjeta_id, cifrador.cifrar(enlace.link_token), cuenta.id, momento
    )
    if not vinculada:
        raise TarjetaYaVinculada("Esta tarjeta ya está vinculada con tu banco")
    vinculada_ahora = tarjetas.buscar_tarjeta(usuario_id, tarjeta_id)
    assert vinculada_ahora is not None  # acabamos de actualizarla
    return vinculada_ahora


def registrar_movimientos_bancarios(
    tarjeta_id: UUID,
    fecha_vinculacion: datetime,
    movimientos: list[MovimientoBancario],
    pendientes: RepositorioPendientes,
) -> ResultadoSincronizacion:
    """Convierte los movimientos del banco en pendientes por clasificar.

    Filtro obligatorio: se ignora todo movimiento anterior a la vinculación. amount > 0 es
    INGRESO y amount < 0 es GASTO (en valor absoluto).
    """
    nuevos = anteriores = repetidos = 0
    for movimiento in movimientos:
        momento = movimiento.fecha_hora or datetime.combine(
            movimiento.fecha, datetime.min.time(), tzinfo=timezone.utc
        )
        if not es_posterior_a_vinculacion(momento, fecha_vinculacion):
            anteriores += 1
            continue
        pendiente = pendiente_desde_banco(movimiento, tarjeta_id, uuid4())
        if pendiente is None:
            continue
        if pendientes.agregar_si_no_existe(pendiente):
            nuevos += 1
        else:
            repetidos += 1
    return ResultadoSincronizacion(nuevos, anteriores, repetidos)


def sincronizar_movimientos(
    tarjeta_id: UUID,
    tarjetas: RepositorioTarjetas,
    pendientes: RepositorioPendientes,
    proveedor: ProveedorBancario,
    cifrador: Cifrador,
) -> ResultadoSincronizacion:
    """Consulta a Fintoc los movimientos de la cuenta vinculada desde `fecha_vinculacion`."""
    vinculo = tarjetas.obtener_vinculo(tarjeta_id)
    if vinculo is None:
        raise TarjetaNoVinculada("Primero vincula esta tarjeta con tu banco")
    try:
        link_token = cifrador.descifrar(vinculo.link_token_cifrado)
    except Exception as error:  # clave de cifrado cambiada o dato dañado
        raise EnlaceBancarioInvalido(
            "No se pudo leer el enlace guardado con el banco: vincula la tarjeta de nuevo"
        ) from error
    movimientos = proveedor.listar_movimientos(
        link_token,
        vinculo.fintoc_account_id,
        fecha_de_calendario(vinculo.fecha_vinculacion),
    )
    return registrar_movimientos_bancarios(
        tarjeta_id, vinculo.fecha_vinculacion, movimientos, pendientes
    )


def sincronizar_tarjeta_de_usuario(
    usuario_id: UUID,
    tarjeta_id: UUID,
    tarjetas: RepositorioTarjetas,
    pendientes: RepositorioPendientes,
    proveedor: ProveedorBancario,
    cifrador: Cifrador,
) -> ResultadoSincronizacion:
    """Lo mismo que `sincronizar_movimientos`, pero comprobando que la tarjeta es de esa persona."""
    if tarjetas.buscar_tarjeta(usuario_id, tarjeta_id) is None:
        raise TarjetaNoEncontrada("No existe esa tarjeta")
    return sincronizar_movimientos(tarjeta_id, tarjetas, pendientes, proveedor, cifrador)


def recibir_evento_de_cuenta(
    fintoc_account_id: str,
    movimientos: list[MovimientoBancario],
    tarjetas: RepositorioTarjetas,
    pendientes: RepositorioPendientes,
    proveedor: ProveedorBancario,
    cifrador: Cifrador,
) -> ResultadoSincronizacion | None:
    """Un webhook de Fintoc para una cuenta. None si esa cuenta no es de ninguna tarjeta.

    Si el evento trae los movimientos, se registran directamente (con el mismo filtro de fecha);
    si solo avisa que hay novedades, se consultan a Fintoc.
    """
    tarjeta = tarjetas.buscar_tarjeta_por_cuenta_fintoc(fintoc_account_id)
    if tarjeta is None:
        return None
    if not movimientos:
        return sincronizar_movimientos(tarjeta.id, tarjetas, pendientes, proveedor, cifrador)
    vinculo = tarjetas.obtener_vinculo(tarjeta.id)
    if vinculo is None:
        return None
    return registrar_movimientos_bancarios(
        tarjeta.id, vinculo.fecha_vinculacion, movimientos, pendientes
    )

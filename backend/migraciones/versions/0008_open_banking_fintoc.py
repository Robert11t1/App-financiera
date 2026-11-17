"""Open Banking (Fintoc): vinculación de tarjetas y movimientos pendientes de clasificar.

- `tarjetas`: esta_vinculada, fecha_vinculacion, link_token_cifrado, fintoc_account_id.
  Nunca se guarda un número de tarjeta, un RUT ni credenciales del banco: solo el link_token
  CIFRADO, el id de la cuenta en Fintoc y los últimos 4 dígitos que ya existían.
- `movimientos_pendientes`: lo que el banco informó y la persona aún debe clasificar.

Revision ID: 0008
Revises: 0007
Create Date: 2026-11-16
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0008"
down_revision: str | None = "0007"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "tarjetas",
        sa.Column("esta_vinculada", sa.Boolean(), nullable=False, server_default=sa.false()),
    )
    op.add_column(
        "tarjetas", sa.Column("fecha_vinculacion", sa.DateTime(timezone=True), nullable=True)
    )
    op.add_column("tarjetas", sa.Column("link_token_cifrado", sa.String(length=500), nullable=True))
    op.add_column("tarjetas", sa.Column("fintoc_account_id", sa.String(length=100), nullable=True))
    op.create_index(
        op.f("ix_tarjetas_fintoc_account_id"), "tarjetas", ["fintoc_account_id"], unique=True
    )

    op.create_table(
        "movimientos_pendientes",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("tarjeta_id", sa.Uuid(), nullable=False),
        sa.Column("fintoc_movement_id", sa.String(length=100), nullable=False),
        sa.Column("monto", sa.BigInteger(), nullable=False),
        sa.Column(
            "tipo",
            sa.Enum("INGRESO", "GASTO", name="tipopendiente", native_enum=False, length=10),
            nullable=False,
        ),
        sa.Column("fecha", sa.DateTime(timezone=True), nullable=False),
        sa.Column(
            "estado",
            sa.Enum(
                "PENDIENTE",
                "CONFIRMADO",
                "DESCARTADO",
                name="estadopendiente",
                native_enum=False,
                length=12,
            ),
            nullable=False,
        ),
        sa.CheckConstraint("monto > 0", name="movimientos_pendientes_monto_positivo"),
        sa.ForeignKeyConstraint(["tarjeta_id"], ["tarjetas.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("fintoc_movement_id"),
    )
    op.create_index(
        op.f("ix_movimientos_pendientes_tarjeta_id"), "movimientos_pendientes", ["tarjeta_id"]
    )
    op.create_index(op.f("ix_movimientos_pendientes_estado"), "movimientos_pendientes", ["estado"])


def downgrade() -> None:
    op.drop_index(op.f("ix_movimientos_pendientes_estado"), table_name="movimientos_pendientes")
    op.drop_index(
        op.f("ix_movimientos_pendientes_tarjeta_id"), table_name="movimientos_pendientes"
    )
    op.drop_table("movimientos_pendientes")
    with op.batch_alter_table("tarjetas") as lote:
        lote.drop_index(op.f("ix_tarjetas_fintoc_account_id"))
        lote.drop_column("fintoc_account_id")
        lote.drop_column("link_token_cifrado")
        lote.drop_column("fecha_vinculacion")
        lote.drop_column("esta_vinculada")

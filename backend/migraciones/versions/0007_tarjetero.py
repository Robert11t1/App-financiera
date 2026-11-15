"""Tarjetero: tarjetas de débito y crédito, y el vínculo de cada gasto con su tarjeta.

Revision ID: 0007
Revises: 0006
Create Date: 2026-11-14
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0007"
down_revision: str | None = "0006"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "tarjetas",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("usuario_id", sa.Uuid(), nullable=False),
        sa.Column("alias", sa.String(length=40), nullable=False),
        sa.Column("banco", sa.String(length=40), nullable=False),
        sa.Column("tipo", sa.String(length=10), nullable=False),
        sa.Column("ultimos4", sa.String(length=4), nullable=False),
        sa.Column("color", sa.String(length=12), nullable=False),
        sa.Column("cupo", sa.BigInteger(), nullable=True),
        sa.Column("dia_pago", sa.Integer(), nullable=True),
        sa.Column("creada_en", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["usuario_id"], ["usuarios.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(op.f("ix_tarjetas_usuario_id"), "tarjetas", ["usuario_id"])
    op.add_column("movimientos", sa.Column("tarjeta_id", sa.Uuid(), nullable=True))
    op.create_index(op.f("ix_movimientos_tarjeta_id"), "movimientos", ["tarjeta_id"])


def downgrade() -> None:
    with op.batch_alter_table("movimientos") as lote:
        lote.drop_index(op.f("ix_movimientos_tarjeta_id"))
        lote.drop_column("tarjeta_id")
    op.drop_index(op.f("ix_tarjetas_usuario_id"), table_name="tarjetas")
    op.drop_table("tarjetas")

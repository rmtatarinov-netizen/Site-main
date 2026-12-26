from datetime import datetime

from sqlalchemy import DateTime, Integer, String, func
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base


class Lead(Base):
    __tablename__ = "leads"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False
    )

    # Контактные данные и запрос клиента
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    contact: Mapped[str] = mapped_column(String(255), nullable=False)
    contact_method: Mapped[str] = mapped_column(String(50), nullable=False)
    business_info: Mapped[str] = mapped_column(String(2000), nullable=False, default="")
    budget: Mapped[str] = mapped_column(String(120), nullable=False, default="")
    comment: Mapped[str] = mapped_column(String(3000), nullable=False, default="")

    # Лид-метрики и техническая информация, собранная фронтендом
    utm_source: Mapped[str] = mapped_column(String(255), nullable=False, default="")
    utm_medium: Mapped[str] = mapped_column(String(255), nullable=False, default="")
    utm_campaign: Mapped[str] = mapped_column(String(255), nullable=False, default="")
    utm_term: Mapped[str] = mapped_column(String(255), nullable=False, default="")
    utm_content: Mapped[str] = mapped_column(String(255), nullable=False, default="")
    referrer: Mapped[str] = mapped_column(String(2048), nullable=False, default="")
    landing_url: Mapped[str] = mapped_column(String(2048), nullable=False, default="")
    language: Mapped[str] = mapped_column(String(64), nullable=False, default="")
    screen_resolution: Mapped[str] = mapped_column(String(64), nullable=False, default="")
    viewport_resolution: Mapped[str] = mapped_column(String(64), nullable=False, default="")
    user_agent: Mapped[str] = mapped_column(String(512), nullable=False, default="")
    form_fill_ms: Mapped[int | None] = mapped_column(Integer, nullable=True)

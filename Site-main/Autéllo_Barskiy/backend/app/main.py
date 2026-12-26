import json
import logging
import threading
import time
import urllib.request
from collections import deque
from contextlib import asynccontextmanager
from datetime import datetime, timezone

from fastapi import Depends, FastAPI, HTTPException, Request, status
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.config import settings
from app.database import Base, engine, get_db
from app.models import Lead
from app.schemas import LeadCreate


class RateLimiter:
    """Простой in-memory лимит запросов по IP клиента (за nginx)."""

    def __init__(self, max_requests: int, window_seconds: int = 60) -> None:
        self.max_requests = max_requests
        self.window_seconds = window_seconds
        self._hits: dict[str, deque[float]] = {}

    def allow(self, key: str) -> bool:
        now = time.monotonic()
        hits = self._hits.setdefault(key, deque())
        while hits and now - hits[0] >= self.window_seconds:
            hits.popleft()
        if len(hits) >= self.max_requests:
            self._cleanup(now)
            return False
        hits.append(now)
        self._cleanup(now)
        return True

    def _cleanup(self, now: float) -> None:
        if len(self._hits) > 10_000:
            stale = [
                key
                for key, hits in self._hits.items()
                if not hits or now - hits[-1] >= self.window_seconds
            ]
            for key in stale:
                del self._hits[key]


limiter = RateLimiter(max_requests=settings.rate_limit_per_minute)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    # PostgreSQL может подниматься параллельно с backend: ждём готовность БД.
    for attempt in range(30):
        try:
            Base.metadata.create_all(bind=engine)
            break
        except Exception:
            if attempt == 29:
                raise
            time.sleep(1)
    yield


app = FastAPI(title="Autéllo_Barskiy Lead API", lifespan=lifespan)


logger = logging.getLogger(__name__)


def client_ip(request: Request) -> str:
    # Nginx всегда перезаписывает X-Real-IP на $remote_addr.
    return request.headers.get("x-real-ip") or (request.client.host if request.client else "unknown")


def notify_new_lead(lead_id: int, utm_source: str) -> None:
    """Опциональное уведомление без персональных данных клиента.

    В ТЗ требуется, чтобы данные клиентов не покидали сервер, поэтому в Telegram
    уходит только номер заявки, время и источник (UTM), но не имя/контакт/комментарий.
    """
    token = settings.telegram_bot_token
    chat_id = settings.telegram_chat_id
    if not token or not chat_id:
        return

    text = f"Новая заявка №{lead_id} ({datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M UTC')})"
    if utm_source:
        text += f"\nИсточник: {utm_source[:100]}"
    body = json.dumps({"chat_id": chat_id, "text": text}).encode("utf-8")
    req = urllib.request.Request(
        f"https://api.telegram.org/bot{token}/sendMessage",
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=5):
            pass
    except Exception:
        # Не логируем текст ошибки: он может содержать токен бота.
        logger.warning("Не удалось отправить уведомление в Telegram")


@app.get("/api/health")
def health(db: Session = Depends(get_db)) -> dict[str, str]:
    try:
        db.execute(text("SELECT 1"))
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="База данных недоступна",
        ) from exc
    return {"status": "ok", "database": "ok"}


@app.post("/api/leads", status_code=status.HTTP_201_CREATED)
def create_lead(payload: LeadCreate, request: Request, db: Session = Depends(get_db)) -> dict:
    if not limiter.allow(client_ip(request)):
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Слишком много заявок. Попробуйте позже.",
        )

    # Honeypot: бот получает успешный ответ, но запись не создаётся.
    if payload.website:
        return {"ok": True}

    metrics = payload.metrics.model_dump()
    lead = Lead(
        name=payload.name,
        contact=payload.contact,
        contact_method=payload.contact_method,
        business_info=payload.business_info,
        budget=payload.budget,
        comment=payload.comment,
        **metrics,
    )
    db.add(lead)
    db.commit()
    db.refresh(lead)
    threading.Thread(
        target=notify_new_lead,
        args=(lead.id, lead.utm_source),
        daemon=True,
    ).start()
    return {"ok": True, "id": lead.id}

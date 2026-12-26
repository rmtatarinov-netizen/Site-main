import re
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
PHONE_RE = re.compile(r"^\+?[\d\s()\-]{6,30}$")


class StrictModel(BaseModel):
    model_config = ConfigDict(extra="forbid")


class LeadMetrics(StrictModel):
    utm_source: str = Field(default="", max_length=255)
    utm_medium: str = Field(default="", max_length=255)
    utm_campaign: str = Field(default="", max_length=255)
    utm_term: str = Field(default="", max_length=255)
    utm_content: str = Field(default="", max_length=255)
    referrer: str = Field(default="", max_length=2048)
    landing_url: str = Field(default="", max_length=2048)
    language: str = Field(default="", max_length=64)
    screen_resolution: str = Field(default="", max_length=64)
    viewport_resolution: str = Field(default="", max_length=64)
    user_agent: str = Field(default="", max_length=512)
    form_fill_ms: int | None = Field(default=None, ge=0, le=86_400_000)

    @field_validator("*", mode="before")
    @classmethod
    def normalize_text(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value


class LeadCreate(StrictModel):
    name: str = Field(min_length=2, max_length=120)
    contact: str = Field(min_length=5, max_length=255)
    contact_method: Literal["phone", "email", "telegram", "whatsapp"]
    business_info: str = Field(default="", max_length=2000)
    budget: str = Field(default="", max_length=120)
    comment: str = Field(default="", max_length=3000)
    website: str = Field(default="", max_length=100)
    metrics: LeadMetrics = Field(default_factory=LeadMetrics)

    @field_validator("name", "business_info", "budget", "comment", "website", mode="before")
    @classmethod
    def strip_text(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value

    @field_validator("contact", mode="before")
    @classmethod
    def strip_contact(cls, value: object) -> object:
        if isinstance(value, str):
            return value.strip()
        return value

    @field_validator("contact")
    @classmethod
    def validate_contact(cls, value: str) -> str:
        if EMAIL_RE.fullmatch(value) or (
            PHONE_RE.fullmatch(value) and sum(char.isdigit() for char in value) >= 6
        ):
            return value
        raise ValueError("Укажите корректный email или номер телефона")

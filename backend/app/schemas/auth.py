"""Pydantic schemas for user authentication, registration, and password recovery."""

from datetime import datetime
from typing import Any, Dict, List, Optional

from pydantic import BaseModel, Field, field_validator


class UserRegisterRequest(BaseModel):
    full_name: str = Field(..., min_length=2, max_length=128)
    email: str = Field(..., min_length=5, max_length=255)
    mobile: str = Field(..., min_length=8, max_length=20)
    password: str = Field(..., min_length=8, max_length=128)
    confirm_password: str = Field(..., min_length=8, max_length=128)
    accept_terms: bool = Field(...)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        cleaned = value.strip().lower()
        if "@" not in cleaned or "." not in cleaned.split("@")[-1]:
            raise ValueError("Invalid email address.")
        return cleaned

    @field_validator("mobile")
    @classmethod
    def normalize_mobile(cls, value: str) -> str:
        digits = "".join(ch for ch in value if ch.isdigit())
        if len(digits) < 10 or len(digits) > 15:
            raise ValueError("Invalid mobile number.")
        return digits


class UserLoginRequest(BaseModel):
    identifier: str = Field(..., min_length=3, max_length=255)
    password: str = Field(..., min_length=1, max_length=128)
    remember_me: bool = False


class ForgotPasswordRequest(BaseModel):
    identifier: str = Field(..., min_length=3, max_length=255)


class ResetPasswordRequest(BaseModel):
    identifier: str = Field(..., min_length=3, max_length=255)
    reset_token: str = Field(..., min_length=6, max_length=128)
    new_password: str = Field(..., min_length=8, max_length=128)
    confirm_password: str = Field(..., min_length=8, max_length=128)


class UserProfileResponse(BaseModel):
    user_id: str
    full_name: str
    email: str
    mobile: str
    role: str
    created_at: datetime


class AuthMeResponse(BaseModel):
    user: UserProfileResponse
    submitted_reports: List[Dict[str, Any]] = Field(default_factory=list)
    incident_dossiers: List[Dict[str, Any]] = Field(default_factory=list)

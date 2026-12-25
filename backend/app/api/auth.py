"""User authentication, registration, password recovery, and account endpoints."""

import hashlib
import hmac
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Response, status
from sqlalchemy import or_
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.security import (
    create_access_token,
    get_current_user_id,
    hash_password,
    sanitize_text,
    verify_password,
)
from app.database.connection import get_db
from app.database.models import (
    CybercrimeIncident,
    Report1930Dossier,
    ScamReport,
    UserAccount,
)
from app.schemas.auth import (
    AuthMeResponse,
    ForgotPasswordRequest,
    ResetPasswordRequest,
    UserLoginRequest,
    UserProfileResponse,
    UserRegisterRequest,
)

router = APIRouter(prefix="/auth", tags=["Authentication"])


def _set_session_cookie(response: Response, token: str, remember_me: bool) -> None:
    settings = get_settings()
    is_prod = settings.ENVIRONMENT.lower() == "production"
    max_age = 7 * 24 * 3600 if remember_me else 3600
    response.set_cookie(
        key="scamscanner_session",
        value=token,
        httponly=True,
        secure=is_prod,
        samesite="none" if is_prod else "lax",
        max_age=max_age,
        path="/",
    )


def _find_user_by_identifier(db: Session, identifier: str) -> Optional[UserAccount]:
    cleaned = identifier.strip().lower()
    digits = "".join(ch for ch in cleaned if ch.isdigit())
    if "@" in cleaned:
        return db.query(UserAccount).filter(UserAccount.email == cleaned).first()
    if digits:
        return db.query(UserAccount).filter(
            or_(UserAccount.mobile == digits, UserAccount.email == cleaned)
        ).first()
    return None


@router.post(
    "/register",
    response_model=UserProfileResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Register a new UPI Shield user account",
)
def register_user(
    payload: UserRegisterRequest,
    response: Response,
    db: Session = Depends(get_db),
) -> UserProfileResponse:
    if not payload.accept_terms:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="You must accept the Terms and Privacy Policy.",
        )
    if payload.password != payload.confirm_password:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Passwords do not match.",
        )

    existing = db.query(UserAccount).filter(
        or_(UserAccount.email == payload.email, UserAccount.mobile == payload.mobile)
    ).first()
    if existing is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email or mobile number already exists.",
        )

    user = UserAccount(
        user_id=f"USR_{uuid.uuid4().hex[:12].upper()}",
        full_name=sanitize_text(payload.full_name, 128),
        email=payload.email,
        mobile=payload.mobile,
        password_hash=hash_password(payload.password),
        role="USER",
    )
    db.add(user)
    db.commit()
    db.refresh(user)

    settings = get_settings()
    if settings.SECRET_KEY:
        token = create_access_token(user.user_id, expires_minutes=60)
        _set_session_cookie(response, token, remember_me=False)

    return UserProfileResponse(
        user_id=user.user_id,
        full_name=user.full_name,
        email=user.email,
        mobile=user.mobile,
        role=user.role,
        created_at=user.created_at,
    )


@router.post(
    "/login",
    response_model=UserProfileResponse,
    summary="Authenticate with email or mobile number and password",
)
def login_user(
    payload: UserLoginRequest,
    response: Response,
    db: Session = Depends(get_db),
) -> UserProfileResponse:
    user = _find_user_by_identifier(db, payload.identifier)
    if user is None or not user.is_active or not verify_password(payload.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email/mobile or password.",
        )

    settings = get_settings()
    if not settings.SECRET_KEY:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="JWT authentication is not configured on the server.",
        )

    exp_minutes = 7 * 24 * 60 if payload.remember_me else 60
    token = create_access_token(user.user_id, expires_minutes=exp_minutes)
    _set_session_cookie(response, token, remember_me=payload.remember_me)

    return UserProfileResponse(
        user_id=user.user_id,
        full_name=user.full_name,
        email=user.email,
        mobile=user.mobile,
        role=user.role,
        created_at=user.created_at,
    )


@router.post("/logout", summary="Clear HttpOnly authentication session cookie")
def logout_user(response: Response) -> dict:
    response.delete_cookie(key="scamscanner_session", path="/")
    return {"status": "logged_out"}


@router.post("/forgot-password", summary="Request a password reset token")
def forgot_password(
    payload: ForgotPasswordRequest,
    db: Session = Depends(get_db),
) -> dict:
    user = _find_user_by_identifier(db, payload.identifier)
    if user is not None:
        raw_token = secrets.token_urlsafe(12)
        user.reset_token_hash = hashlib.sha256(raw_token.encode("utf-8")).hexdigest()
        user.reset_token_expires_at = datetime.now(timezone.utc) + timedelta(minutes=15)
        db.commit()
    return {
        "status": "accepted",
        "message": "If a matching account exists, password reset instructions have been initiated.",
    }


@router.post("/reset-password", summary="Reset password using a valid reset token")
def reset_password(
    payload: ResetPasswordRequest,
    db: Session = Depends(get_db),
) -> dict:
    if payload.new_password != payload.confirm_password:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Passwords do not match.",
        )
    user = _find_user_by_identifier(db, payload.identifier)
    if (
        user is None
        or not user.reset_token_hash
        or not user.reset_token_expires_at
        or user.reset_token_expires_at.replace(tzinfo=timezone.utc) < datetime.now(timezone.utc)
    ):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired password reset request.",
        )
    incoming_hash = hashlib.sha256(payload.reset_token.strip().encode("utf-8")).hexdigest()
    if not hmac.compare_digest(incoming_hash, user.reset_token_hash):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid or expired password reset request.",
        )
    user.password_hash = hash_password(payload.new_password)
    user.reset_token_hash = None
    user.reset_token_expires_at = None
    db.commit()
    return {"status": "password_reset_complete"}


@router.get(
    "/me",
    response_model=AuthMeResponse,
    summary="Retrieve authenticated user profile, reports, and incident dossiers",
)
def get_authenticated_me(
    current_user_id: str = Depends(get_current_user_id),
    db: Session = Depends(get_db),
) -> AuthMeResponse:
    user = db.query(UserAccount).filter(UserAccount.user_id == current_user_id).first()
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Authenticated user account not found.",
        )

    reports = (
        db.query(ScamReport)
        .filter(ScamReport.reporter_handle.in_([user.user_id, user.email]))
        .order_by(ScamReport.created_at.desc())
        .limit(20)
        .all()
    )
    incidents = (
        db.query(CybercrimeIncident)
        .filter(CybercrimeIncident.reporter_id == user.user_id)
        .order_by(CybercrimeIncident.created_at.desc())
        .limit(20)
        .all()
    )
    dossiers = (
        db.query(Report1930Dossier)
        .filter(Report1930Dossier.victim_email == user.email)
        .order_by(Report1930Dossier.created_at.desc())
        .limit(20)
        .all()
    )

    return AuthMeResponse(
        user=UserProfileResponse(
            user_id=user.user_id,
            full_name=user.full_name,
            email=user.email,
            mobile=user.mobile,
            role=user.role,
            created_at=user.created_at,
        ),
        submitted_reports=[
            {
                "id": r.id,
                "vpa": r.vpa,
                "category": r.category,
                "status": r.status,
                "created_at": r.created_at.isoformat(),
            }
            for r in reports
        ],
        incident_dossiers=[
            *[
                {
                    "id": inc.incident_id,
                    "vpa": inc.receiver_vpa,
                    "amount": inc.amount,
                    "status": inc.status,
                    "created_at": inc.created_at.isoformat(),
                }
                for inc in incidents
            ],
            *[
                {
                    "id": dos.dossier_number,
                    "vpa": dos.receiver_vpa,
                    "amount": dos.amount,
                    "status": "DOSSIER_GENERATED",
                    "created_at": dos.created_at.isoformat(),
                }
                for dos in dossiers
            ],
        ],
    )

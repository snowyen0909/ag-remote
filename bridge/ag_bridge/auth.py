"""Google 登入驗證與 App 憑證。

流程：iPhone 用 Google 官方 SDK 登入，拿到 ID token 傳給橋接伺服器；
伺服器向 Google 驗證簽章、確認 aud 是你的 iOS 用戶端 ID、email 在白名單，
再簽發自己的憑證（JWT），之後 App 都用這個憑證連線。
"""

from __future__ import annotations

import asyncio
import time

import jwt
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token as google_id_token

from .config import Config

_ISSUERS = {"accounts.google.com", "https://accounts.google.com"}


class AuthError(Exception):
    pass


def _verify_google_sync(cfg: Config, token: str) -> dict:
    try:
        info = google_id_token.verify_oauth2_token(token, google_requests.Request())
    except ValueError as e:
        raise AuthError(f"Google 憑證無效：{e}") from e
    if info.get("iss") not in _ISSUERS:
        raise AuthError("憑證發行者不是 Google")
    if info.get("aud") not in cfg.google_client_ids:
        raise AuthError("憑證不是發給這個 App 的（aud 不符）")
    if not info.get("email_verified"):
        raise AuthError("Google 帳號 email 尚未驗證")
    email = str(info.get("email", "")).lower()
    if email not in cfg.allowed_emails:
        raise AuthError(f"{email} 不在允許名單中")
    return {"email": email, "name": info.get("name", ""), "picture": info.get("picture", "")}


async def verify_google_id_token(cfg: Config, token: str) -> dict:
    return await asyncio.get_running_loop().run_in_executor(None, _verify_google_sync, cfg, token)


def issue_app_token(cfg: Config, email: str) -> str:
    now = int(time.time())
    payload = {"sub": email, "iat": now, "exp": now + cfg.token_days * 86400, "aud": "ag-bridge"}
    return jwt.encode(payload, cfg.secret, algorithm="HS256")


def check_app_token(cfg: Config, token: str) -> str:
    try:
        payload = jwt.decode(token, cfg.secret, algorithms=["HS256"], audience="ag-bridge")
    except jwt.PyJWTError as e:
        raise AuthError("登入已失效，請重新登入") from e
    email = payload.get("sub", "")
    if email not in cfg.allowed_emails:
        raise AuthError("帳號已被移出允許名單")
    return email

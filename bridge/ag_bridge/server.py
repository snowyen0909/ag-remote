"""HTTP + WebSocket API。所有 /api/* 路徑（健康檢查與登入除外）都需要 App 憑證。"""

from __future__ import annotations

import asyncio
import hmac
import json
import logging

from aiohttp import WSMsgType, web

from . import __version__
from .approvals import Approval, ApprovalCenter
from .auth import AuthError, check_app_token, issue_app_token, verify_google_id_token
from .config import Config
from .push import Pusher
from .session import Session, SessionManager

log = logging.getLogger("ag_bridge")

CFG = web.AppKey("cfg", Config)
SESSIONS = web.AppKey("sessions", SessionManager)
APPROVALS = web.AppKey("approvals", ApprovalCenter)
PUSHER = web.AppKey("pusher", Pusher)
CLIENTS = web.AppKey("clients", set)

PUBLIC = {"/api/health", "/api/auth/google"}


def _err(status: int, msg: str) -> web.Response:
    return web.json_response({"error": msg}, status=status)


@web.middleware
async def auth_middleware(request: web.Request, handler):
    path = request.path
    if path.startswith("/internal/"):
        # 只接受本機、而且帶正確密鑰的 hook 呼叫
        if request.remote not in ("127.0.0.1", "::1"):
            return _err(403, "forbidden")
        if not hmac.compare_digest(request.headers.get("X-Hook-Secret", ""), request.app[CFG].hook_secret):
            return _err(403, "bad hook secret")
        return await handler(request)
    if path.startswith("/api/") and path not in PUBLIC:
        header = request.headers.get("Authorization", "")
        token = header[7:] if header.startswith("Bearer ") else request.query.get("token", "")
        try:
            request["email"] = check_app_token(request.app[CFG], token)
        except AuthError as e:
            return _err(401, str(e))
    return await handler(request)


async def _json(request: web.Request) -> dict:
    try:
        body = await request.json()
    except (json.JSONDecodeError, ValueError):
        raise web.HTTPBadRequest(text=json.dumps({"error": "需要 JSON 內容"}), content_type="application/json")
    if not isinstance(body, dict):
        raise web.HTTPBadRequest(text=json.dumps({"error": "需要 JSON 物件"}), content_type="application/json")
    return body


def _session(request: web.Request) -> Session:
    s = request.app[SESSIONS].get(request.match_info["sid"])
    if not s:
        raise web.HTTPNotFound(text=json.dumps({"error": "找不到工作階段"}), content_type="application/json")
    return s


# ---------- 路由 ----------
routes = web.RouteTableDef()


@routes.get("/api/health")
async def health(request: web.Request):
    return web.json_response({"ok": True, "version": __version__})


@routes.post("/api/auth/google")
async def auth_google(request: web.Request):
    body = await _json(request)
    cfg = request.app[CFG]
    try:
        user = await verify_google_id_token(cfg, str(body.get("idToken", "")))
    except AuthError as e:
        log.warning("登入失敗：%s", e)
        return _err(403, str(e))
    return web.json_response({"token": issue_app_token(cfg, user["email"]), "user": user})


@routes.get("/api/me")
async def me(request: web.Request):
    return web.json_response({"email": request["email"]})


@routes.get("/api/workspaces")
async def workspaces(request: web.Request):
    return web.json_response({"workspaces": [w.to_json() for w in request.app[CFG].workspaces]})


@routes.get("/api/sessions")
async def list_sessions(request: web.Request):
    return web.json_response({"sessions": request.app[SESSIONS].list()})


@routes.post("/api/sessions")
async def create_session(request: web.Request):
    body = await _json(request)
    cfg = request.app[CFG]
    ws = cfg.workspace(str(body.get("workspace", "")))
    if not ws:
        return _err(400, "工作區不在設定檔的清單中")
    s = await request.app[SESSIONS].create(ws, str(body.get("title", "")), str(body.get("model", "")))
    prompt = str(body.get("prompt", "")).strip()
    if prompt:
        try:
            await request.app[SESSIONS].send(s.id, prompt)
        except (OSError, FileNotFoundError) as e:
            return _err(500, f"無法啟動 agy：{e}")
    return web.json_response({"session": s.summary()}, status=201)


@routes.get("/api/sessions/{sid}")
async def get_session(request: web.Request):
    s = _session(request)
    after = int(request.query.get("after", "0") or 0)
    items = [i for i in s.items if i.get("seq", 0) > after]
    return web.json_response({"session": s.summary(), "items": items})


@routes.delete("/api/sessions/{sid}")
async def delete_session(request: web.Request):
    s = _session(request)
    await request.app[SESSIONS].delete(s.id)
    return web.json_response({"ok": True})


@routes.post("/api/sessions/{sid}/messages")
async def send_message(request: web.Request):
    s = _session(request)
    body = await _json(request)
    text = str(body.get("text", "")).strip()
    if not text:
        return _err(400, "訊息不能是空的")
    if s.status in ("running", "waiting_approval", "starting"):
        return _err(409, "agy 還在執行，請等它完成或先中斷")
    try:
        await request.app[SESSIONS].send(s.id, text)
    except (OSError, FileNotFoundError) as e:
        return _err(500, f"無法啟動 agy：{e}")
    return web.json_response({"ok": True})


@routes.post("/api/sessions/{sid}/interrupt")
async def interrupt(request: web.Request):
    s = _session(request)
    await request.app[SESSIONS].interrupt(s.id)
    return web.json_response({"ok": True})


@routes.post("/api/sessions/{sid}/stop")
async def stop(request: web.Request):
    s = _session(request)
    await request.app[SESSIONS].stop(s.id)
    return web.json_response({"ok": True})


@routes.get("/api/approvals")
async def list_approvals(request: web.Request):
    return web.json_response({"approvals": request.app[APPROVALS].list()})


@routes.post("/api/approvals/{aid}")
async def resolve_approval(request: web.Request):
    body = await _json(request)
    decision = body.get("decision")
    if decision not in ("allow", "deny"):
        return _err(400, "decision 只能是 allow 或 deny")
    if not request.app[APPROVALS].resolve(request.match_info["aid"], decision == "allow"):
        return _err(404, "這個核准請求已經處理過或已逾時")
    return web.json_response({"ok": True})


@routes.post("/api/devices")
async def register_device(request: web.Request):
    body = await _json(request)
    token = str(body.get("apnsToken", "")).strip()
    if not token or not all(c in "0123456789abcdefABCDEF" for c in token):
        return _err(400, "apnsToken 格式錯誤")
    request.app[PUSHER].register(token)
    return web.json_response({"ok": True, "pushEnabled": request.app[PUSHER].enabled})


@routes.delete("/api/devices/{token}")
async def unregister_device(request: web.Request):
    request.app[PUSHER].unregister(request.match_info["token"])
    return web.json_response({"ok": True})


@routes.get("/api/stream")
async def stream(request: web.Request):
    ws = web.WebSocketResponse(heartbeat=25)
    await ws.prepare(request)
    clients: set = request.app[CLIENTS]
    clients.add(ws)
    await ws.send_json({
        "type": "hello",
        "sessions": request.app[SESSIONS].list(),
        "approvals": request.app[APPROVALS].list(),
    })
    try:
        async for msg in ws:
            if msg.type == WSMsgType.TEXT and msg.data == "ping":
                await ws.send_str("pong")
            elif msg.type == WSMsgType.ERROR:
                break
    finally:
        clients.discard(ws)
    return ws


@routes.post("/internal/hook")
async def hook(request: web.Request):
    body = await _json(request)
    sid = str(body.get("session", ""))
    if not request.app[SESSIONS].get(sid):
        return web.json_response({"decision": "ask"})
    result = await request.app[APPROVALS].request(sid, body.get("payload") or {})
    return web.json_response(result)


# ---------- 組裝 ----------
def create_app(cfg: Config) -> web.Application:
    app = web.Application(middlewares=[auth_middleware], client_max_size=4 * 1024 * 1024)
    clients: set[web.WebSocketResponse] = set()
    app[CFG] = cfg
    app[CLIENTS] = clients
    pusher = Pusher(cfg)
    app[PUSHER] = pusher

    async def broadcast(msg: dict) -> None:
        data = json.dumps(msg, ensure_ascii=False)
        for ws in list(clients):
            try:
                await ws.send_str(data)
            except (ConnectionResetError, RuntimeError):
                clients.discard(ws)

    sessions = SessionManager(cfg, broadcast)
    sessions.load()
    app[SESSIONS] = sessions

    def has_listener() -> bool:
        return bool(clients) or (pusher.enabled and bool(pusher.devices))

    async def notify_approval(a: Approval) -> None:
        s = sessions.get(a.session_id)
        await pusher.send(f"需要核准｜{s.title if s else a.tool}", a.summary,
                          {"approvalId": a.id, "sessionId": a.session_id}, category="APPROVAL")

    async def on_turn_done(s: Session, ev: dict) -> None:
        if clients:  # 手機開著 App 就不用推播
            return
        ok = ev.get("status") in (None, "SUCCESS")
        body = (ev.get("response") or ev.get("error") or "").strip()[:180] or "agy 已完成這一輪"
        await pusher.send(("完成｜" if ok else "出錯｜") + s.title, body, {"sessionId": s.id})

    sessions.on_turn_done = on_turn_done
    app[APPROVALS] = ApprovalCenter(cfg, broadcast, has_listener, notify_approval, sessions.set_status)
    app.add_routes(routes)

    async def on_shutdown(_app):
        for ws in list(clients):
            await ws.close()
        await sessions.shutdown()

    app.on_shutdown.append(on_shutdown)
    return app


def run(cfg: Config) -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    log.info("AG 遙控 橋接伺服器 v%s 啟動於 http://%s:%s", __version__, cfg.host, cfg.port)
    if cfg.host not in ("127.0.0.1", "localhost", "::1"):
        log.warning("伺服器沒有只聽本機（host=%s），請確認前面有 HTTPS 與防火牆。", cfg.host)
    web.run_app(create_app(cfg), host=cfg.host, port=cfg.port, print=None)


__all__ = ["create_app", "run", "asyncio"]

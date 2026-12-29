"""Foreground presence leases. No user message content and no DB migration."""
from datetime import datetime, timezone
import threading
import time

TTL = 35
LEGACY_TTL = 14
_lock = threading.RLock()
_leases = {}
_last_seen = {}


def touch(uid, session, active, ttl=TTL):
    if not uid:
        return
    with _lock:
        t = time.monotonic()
        sessions = _leases.setdefault(uid, {})
        for sid, deadline in list(sessions.items()):
            if deadline <= t:
                sessions.pop(sid, None)
        if active:
            if len(sessions) >= 32 and session not in sessions:
                sessions.pop(min(sessions, key=sessions.get))
            sessions[session] = t + ttl
            _last_seen[uid] = datetime.now(timezone.utc)
        elif session in sessions:
            sessions.pop(session, None)
            _last_seen[uid] = datetime.now(timezone.utc)
        if not sessions:
            _leases.pop(uid, None)


def snapshot(uid):
    with _lock:
        online = any(deadline > time.monotonic() for deadline in _leases.get(uid, {}).values())
        seen = _last_seen.get(uid)
        return {"is_online":online,"last_seen_at":seen.isoformat() if seen else None}


def enrich(row):
    return {**row, **snapshot(row["id"])}


def legacy_touch(uid, headers):
    # v1.4.0 calls/incoming polls only while app is in foreground.
    # Modern clients provide a session header and explicitly manage their lease.
    if uid and not headers.get("X-Presence-Session"):
        touch(uid,"legacy",True,LEGACY_TTL)

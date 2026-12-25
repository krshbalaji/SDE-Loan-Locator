from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from typing import Any
from urllib import request as urlrequest

IST = timezone(timedelta(hours=5, minutes=30))
EXPECTED_MODE = "PYTHON_WEBHOOK"
SHARED_SECRET = os.getenv("CALL_WEBHOOK_SECRET", "change-me")
SHEETS_BRIDGE_URL = os.getenv("SHEETS_BRIDGE_URL", "")
DEFAULT_DLT_TEMPLATE_ID = os.getenv("DLT_TEMPLATE_ID", "")


def now_ist() -> datetime:
    return datetime.now(IST)


def in_calling_hours(dt: datetime, start_hm: str = "09:00", end_hm: str = "19:00") -> bool:
    sh, sm = (int(x) for x in start_hm.split(":"))
    eh, em = (int(x) for x in end_hm.split(":"))
    mins = dt.hour * 60 + dt.minute
    return (sh * 60 + sm) <= mins <= (eh * 60 + em)


def post_sheet_op(payload: dict[str, Any]) -> dict[str, Any]:
    if not SHEETS_BRIDGE_URL:
        return {"ok": True, "dry": True}
    body = {**payload, "secret": SHARED_SECRET}
    req = urlrequest.Request(
        SHEETS_BRIDGE_URL,
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json", "X-Shared-Secret": SHARED_SECRET},
        method="POST",
    )
    with urlrequest.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))


def compliance_block_reason(row: dict[str, Any], config: dict[str, Any]) -> str | None:
    if row.get("opt_out") is True or str(row.get("dnd_status", "")).upper() in {"BLOCKED", "OPT_OUT"}:
        return "SKIPPED_DND_OPT_OUT"
    if row.get("servicing_consent") is False:
        return "SKIPPED_NO_CONSENT"
    if row.get("paid_today") is True or str(row.get("status", "")).upper() == "PAID":
        return "SKIPPED_ALREADY_PAID"

    window = str(config.get("calling_hours_ist", "09:00-19:00"))
    start_hm, end_hm = (window.split("-", 1) + ["19:00"])[:2]
    if not in_calling_hours(now_ist(), start_hm.strip(), end_hm.strip()):
        return "OUTSIDE_CALLING_HOURS"

    attempts = int(row.get("attempt_count", 0))
    policy = row.get("call_policy", "CALL_AND_LEAVE")
    cap = (
        int(config.get("max_daily_calls_until_reply", 4))
        if policy == "CALL_UNTIL_REPLY"
        else int(config.get("max_daily_calls_default", 3))
    )
    if attempts >= cap:
        return "DAILY_CAP_REACHED"
    return None


def apply_call_outcome(row: dict[str, Any], outcome: str, dtmf: str = "") -> dict[str, Any]:
    policy = row.get("call_policy", "CALL_AND_LEAVE")
    attempts = int(row.get("attempt_count", 0)) + 1
    max_attempts = int(row.get("max_attempts", 3))
    delay_min = int(row.get("retry_delay_minutes", 30))
    fallback = row.get("fallback_action", "QUEUE_CALLBACK")
    ts = now_ist().isoformat()

    updates: dict[str, Any] = {
        "loan_id": row["loan_id"],
        "attempt_count": attempts,
        "last_call_at_ist": ts,
        "dlt_template_id": row.get("dlt_template_id") or DEFAULT_DLT_TEMPLATE_ID,
        "lock_owner": "",
        "lock_until_ist": "",
    }

    if dtmf == "9":  # Opt-out / stop automated calls
        updates["opt_out"] = True
        updates["status"] = "OPTED_OUT"
        updates["next_action"] = "STOP_AUTOMATION"
        return updates

    if dtmf:
        updates["dtmf_response"] = dtmf
        updates["reply_received"] = True
        updates["status"] = "COMPLETED_REPLIED"
        return updates

    if outcome == "ANSWERED" and policy != "CALL_UNTIL_REPLY":
        updates["status"] = "COMPLETED"
        return updates

    if outcome == "SKIPPED":
        updates["status"] = "SKIPPED"
        updates["next_action"] = fallback
        return updates

    if outcome == "PROVIDER_DOWN":
        updates["status"] = "PROVIDER_DOWN"
        updates["next_attempt_at_ist"] = (now_ist() + timedelta(minutes=30)).isoformat()
        if attempts >= max_attempts:
            updates["next_action"] = fallback
        return updates

    if policy == "CALL_AND_LEAVE":
        updates["status"] = "NO_ANSWER"
        updates["next_action"] = fallback
    elif policy == "RETRY_LATER":
        if attempts < max_attempts:
            updates["status"] = "RETRY_WAIT"
            updates["next_attempt_at_ist"] = (now_ist() + timedelta(minutes=delay_min)).isoformat()
        else:
            updates["status"] = "EXHAUSTED"
            updates["next_action"] = fallback
    elif policy == "CALL_UNTIL_REPLY":
        if attempts < max_attempts and in_calling_hours(now_ist()):
            updates["status"] = "RETRY_WAIT"
            updates["next_attempt_at_ist"] = (now_ist() + timedelta(minutes=min(delay_min, 30))).isoformat()
        else:
            updates["status"] = "NO_REPLY_ESCALATED"
            updates["next_action"] = "ESCALATE_BM"
    return updates


def run_due_batch(config: dict[str, Any], rows: list[dict[str, Any]]) -> dict[str, Any]:
    if config.get("runner_mode") != EXPECTED_MODE:
        return {"muted": True, "dispatched": [], "blocked": []}

    dispatched: list[dict[str, Any]] = []
    blocked: list[dict[str, Any]] = []

    for row in rows:
        reason = compliance_block_reason(row, config)
        if reason:
            blocked.append({"loan_id": row.get("loan_id"), "reason": reason})
            continue
        if row.get("status") not in ("PENDING", "RETRY_WAIT", "PROVIDER_DOWN"):
            continue
        if row.get("lock_owner"):
            continue
        next_at = row.get("next_attempt_at_ist")
        if next_at and datetime.fromisoformat(next_at) > now_ist():
            continue

        row["lock_owner"] = config.get("active_owner", "py-runner-1")
        row["status"] = "QUEUED"
        row["dlt_template_id"] = row.get("dlt_template_id") or DEFAULT_DLT_TEMPLATE_ID
        dispatched.append(row)

    return {"muted": False, "dispatched": dispatched, "blocked": blocked}


class WebhookHandler(BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        if self.headers.get("X-Shared-Secret") != SHARED_SECRET:
            self.send_response(401)
            self.end_headers()
            return

        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length).decode("utf-8") or "{}")

        if body.get("runner_mode", EXPECTED_MODE) != EXPECTED_MODE:
            self._json(200, {"muted": True, "reason": "runner_mode_not_python"})
            return

        if self.path == "/webhook/call-status":
            row = body.get("row", {})
            outcome = body.get("call_status", "NO_ANSWER")
            dtmf = str(body.get("dtmf", "")).strip()
            updates = apply_call_outcome(row, outcome, dtmf=dtmf)
            post_sheet_op({"op": "update_row", "updates": updates})
            self._json(200, {"ok": True, "updates": updates})
            return

        if self.path == "/run/tick":
            config = body.get("config", {"runner_mode": EXPECTED_MODE})
            rows = body.get("rows", [])
            result = run_due_batch(config, rows)
            self._json(200, {"ok": True, **result})
            return

        self.send_response(404)
        self.end_headers()

    def _json(self, code: int, payload: dict[str, Any]) -> None:
        raw = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self) -> None:
        if self.path in ("/", "/health"):
            self._json(200, {
                "ok": True,
                "service": "call_runner",
                "mode": EXPECTED_MODE,
                "bridge_configured": bool(SHEETS_BRIDGE_URL),
                "dlt_configured": bool(DEFAULT_DLT_TEMPLATE_ID),
            })
            return
        self.send_response(404)
        self.end_headers()

if __name__ == "__main__":
    server = ThreadingHTTPServer(("0.0.0.0", 8085), WebhookHandler)
    print("Compliant Python call webhook listening on :8085")
    server.serve_forever()

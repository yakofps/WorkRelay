#!/usr/bin/env python3
"""Local-only MCP bridge for WorkRelay. No HTTP server or arbitrary shell."""
import json, pathlib, re, subprocess, sys, uuid

HERE = pathlib.Path(__file__).resolve().parent
BIN = HERE.parent / "MacOS/WorkRelay"
VERSIONS = {"2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"}
LATEST = "2025-11-25"
BUNDLE_ID = re.compile(r"^[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)+$")
UUID = re.compile(r"^[0-9a-fA-F-]{36}$")
OWNED = set()
MANAGED = set()

def spec(name, description, properties, required, ro):
    return {"name": name, "description": description,
            "inputSchema": {"type":"object","properties":properties,"required":required,"additionalProperties":False},
            "annotations":{"readOnlyHint":ro,"destructiveHint":False,"openWorldHint":False}}
TOOLS = [
    spec("workrelay_status","Check whether the owner has started a local WorkRelay session. Does not start one.",{},[],True),
    spec("workrelay_list_apps","List bundle identifiers of local foreground apps that WorkRelay can pause or wake. No tab, window or file data.",{},[],True),
    spec("workrelay_wake_app","Temporarily resume an app needed for an authorized task. Use the exact identifier from workrelay_list_apps. Does not open apps or access their contents. Release the lease when done.",{"bundle_id":{"type":"string"},"seconds":{"type":"integer","minimum":1,"maximum":900,"default":120}},["bundle_id"],False),
    spec("workrelay_release","Release a wake lease issued by this connection. The app may pause again if no other lease remains.",{"lease_id":{"type":"string"}},["lease_id"],False),
    spec("workrelay_list_approved_apps","List app identifiers eligible for owner-enabled launch control. WorkRelay also verifies the signature before opening. No app data.",{},[],True),
    spec("workrelay_open_app","Open one eligible app during an owner-started session if allowed by the owner. Returns an app token only for a newly opened instance. Does not accept paths, commands, URLs, or arguments.",{"bundle_id":{"type":"string"}},["bundle_id"],False),
    spec("workrelay_close_app","Request ordinary Quit for an app opened by this connection in this session. Never force quits; an app may still need a save confirmation.",{"app_token":{"type":"string"}},["app_token"],False)
]
TOOLS[-2]["annotations"]["openWorldHint"] = True
TOOLS[-1]["annotations"]["destructiveHint"] = True
def execute(*args):
    return subprocess.run([str(BIN), *args], capture_output=True, text=True, timeout=22 if args and args[0].startswith("--app-control-") else 6, check=False)
def status():
    r = execute("--session-state")
    if r.returncode:
        raise ValueError("Local WorkRelay status unavailable.")
    state = json.loads(r.stdout)
    if not isinstance(state, dict) or type(state.get("active")) is not bool:
        raise ValueError("Invalid local WorkRelay status.")
    return state
def app_control(*args):
    result = execute(*args)
    if result.returncode:
        raise ValueError(result.stderr.strip()[:260] or "Local app control was refused.")
    value = json.loads(result.stdout)
    if type(value) is not dict:
        raise ValueError("App control returned an invalid result.")
    return value
def tool(name, args):
    if not isinstance(args,dict):
        raise ValueError("Arguments must be an object.")
    if name == "workrelay_list_approved_apps" and not args:
        value = app_control("--app-control-list")
        ids = value.get("bundle_ids")
        if not isinstance(ids, list):
            raise ValueError("Invalid app approval list.")
        return {"bundle_ids": [x for x in ids if isinstance(x, str) and len(x) <= 180 and BUNDLE_ID.fullmatch(x)]}
    if name == "workrelay_open_app" and set(args) == {"bundle_id"}:
        identifier = args["bundle_id"]
        if not isinstance(identifier, str) or len(identifier) > 180 or not BUNDLE_ID.fullmatch(identifier):
            raise ValueError("Supply an exact bundle identifier, not a path or command.")
        if not status()["active"]:
            raise ValueError("Start a local WorkRelay session first.")
        value = app_control("--app-control-open", identifier)
        token = value.get("app_token")
        if value.get("opened") is True and isinstance(token, str) and UUID.fullmatch(token):
            token = str(uuid.UUID(token)).upper()
            MANAGED.add(token)
            return {"opened": True, "bundle_id": identifier, "app_token": token, "awake_seconds": 120}
        if value.get("already_running") is True:
            return {"opened": False, "already_running": True, "bundle_id": identifier}
        raise ValueError("Launch ownership could not be verified; no quit permission was issued.")
    if name == "workrelay_close_app" and set(args) == {"app_token"}:
        token = args["app_token"]
        if not isinstance(token, str) or not UUID.fullmatch(token):
            raise ValueError("Supply an exact app token.")
        token = str(uuid.UUID(token)).upper()
        if token not in MANAGED:
            raise ValueError("This connection did not open that app.")
        value = app_control("--app-control-close", token)
        if value.get("closed") is True:
            MANAGED.discard(token)
        return value
    if name == "workrelay_status" and not args:
        return status()
    if name == "workrelay_list_apps" and not args:
        r = execute("--apps")
        if r.returncode: raise ValueError("Cannot enumerate eligible apps.")
        return {"bundle_ids":[x for x in r.stdout.splitlines() if len(x) <= 180 and BUNDLE_ID.fullmatch(x)]}
    if name == "workrelay_wake_app":
        if set(args)-{"bundle_id","seconds"}: raise ValueError("Unexpected argument.")
        app, seconds = args.get("bundle_id"), args.get("seconds",120)
        if not isinstance(app,str) or len(app)>180 or not BUNDLE_ID.fullmatch(app) or type(seconds) is not int or not 1<=seconds<=900:
            raise ValueError("Supply a valid bundle identifier and 1–900 seconds.")
        listed = tool("workrelay_list_apps",{})["bundle_ids"]
        if app not in listed: raise ValueError("App is not running or is not eligible; nothing changed.")
        if not status()["active"]: raise ValueError("WorkRelay has no owner-started session; nothing changed.")
        r = execute("--wake", app, str(seconds))
        match = re.search(r"(?:lease=|asleep\): )([0-9a-fA-F-]{36})\s*$", r.stdout)
        if not r.returncode and match and r.stdout.startswith("Çalışmasına izin verildi:"):
            lease = str(uuid.UUID(match[1])).upper()
            OWNED.add(lease)
            return {"awake":True,"bundle_id":app,"lease_id":lease,"requested_seconds":seconds}
        if match:
            execute("--done", str(uuid.UUID(match[1])).upper())
        raise ValueError("Wake was not verified; do not assume the application is ready.")
    if name == "workrelay_release" and set(args)=={"lease_id"}:
        token = args["lease_id"]
        if not isinstance(token,str) or not UUID.fullmatch(token): raise ValueError("Invalid lease ID.")
        token = str(uuid.UUID(token)).upper()
        if token not in OWNED: raise ValueError("This connection does not own that lease.")
        r = execute("--done", token)
        if r.returncode: raise ValueError("Session ended or the lease could not be released.")
        OWNED.discard(token)
        return {"released":True}
    raise ValueError("Unknown tool or invalid arguments.")
def protocol_error(code, message, request_id=None):
    return {"jsonrpc": "2.0", "id": request_id,
            "error": {"code": code, "message": message}}


def call_tool(params):
    try:
        result = tool(params.get("name"), params.get("arguments", {}))
        return {"content": [{"type": "text", "text": json.dumps(result, ensure_ascii=False)}]}
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        detail = str(exc) if isinstance(exc, ValueError) else "Local WorkRelay did not respond."
        return {"isError": True, "content": [{"type": "text", "text": detail}]}


def dispatch(msg):
    if not isinstance(msg, dict) or msg.get("jsonrpc") != "2.0" or "method" not in msg:
        return protocol_error(-32600, "Invalid request")
    if "id" not in msg:
        return None

    request_id, method = msg["id"], msg["method"]
    params = msg.get("params") or {}
    if not isinstance(params, dict):
        return protocol_error(-32602, "Invalid parameters", request_id)

    if method == "initialize":
        version = params.get("protocolVersion")
        result = {
            "protocolVersion": version if isinstance(version, str) and version in VERSIONS else LATEST,
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": "workrelay", "version": "0.9.1"},
            "instructions": (
                "Local Mac only. Never assume a sleeping Mac can wake via these tools. "
                "Use only for the GUI application needed by an authorized task, and release the lease afterward."
            ),
        }
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        result = call_tool(params)
    else:
        return protocol_error(-32601, "Method not found", request_id)
    return {"jsonrpc": "2.0", "id": request_id, "result": result}


def main():
    while True:
        raw=sys.stdin.buffer.readline(262145)
        if not raw: break
        if len(raw)>262144: return
        try: answer=dispatch(json.loads(raw))
        except ValueError: answer=protocol_error(-32700, "Parse error")
        if answer is not None: print(json.dumps(answer,ensure_ascii=False),flush=True)
if __name__=="__main__": main()

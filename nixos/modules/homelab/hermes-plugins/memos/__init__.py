"""Memos — mirror agent turns and memory writes into a usememos instance.

Config (config.yaml)::

    memory:
      provider: memos
      memos:
        base_url: https://memos.example.com
        token_env: MEMOS_TOKEN
        visibility: PRIVATE
        min_chars: 120
        store_turns: true
        mirror_memory: true
        tag: hermes

Storage only: ``prefetch`` returns nothing, recall happens through the
``memo_search`` tool. Writes happen on a daemon thread so a slow or dead
instance never stalls a turn.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import re
import threading
import time
import urllib.parse
import urllib.request
from typing import Any, Optional

from agent.memory_provider import MemoryProvider

logger = logging.getLogger(__name__)

_TIMEOUT = 8.0
_MAX_ANSWER = 4000
_MAX_QUESTION = 600
_MAX_MEMORY = 2000
_DEDUPE = 20

_SLUG_RE = re.compile(r"[^a-z0-9_-]+")


def _settings() -> dict[str, Any]:
    try:
        from hermes_cli.config import load_config
        cfg = ((load_config() or {}).get("memory") or {}).get("memos") or {}
    except Exception:
        cfg = {}
    if not isinstance(cfg, dict):
        cfg = {}
    if os.environ.get("MEMOS_URL"):
        cfg = {**cfg, "base_url": os.environ["MEMOS_URL"]}
    return cfg


def _token(cfg: dict[str, Any]) -> str:
    name = str(cfg.get("token_env") or "MEMOS_TOKEN")
    try:
        from agent.secret_scope import get_secret_str
        value = get_secret_str(name, "")
    except Exception:
        value = os.environ.get(name, "")
    return (value or "").strip()


def _clip(text: str, limit: int) -> str:
    text = (text or "").strip()
    return text if len(text) <= limit else text[: limit - 1].rstrip() + "…"


def _slug(value: str) -> str:
    return _SLUG_RE.sub("-", (value or "").strip().lower()).strip("-")


def _cel_quote(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


class MemosProvider(MemoryProvider):
    @property
    def name(self) -> str:
        return "memos"

    def is_available(self) -> bool:
        cfg = _settings()
        return bool(cfg.get("base_url")) and bool(_token(cfg))

    def unavailable_reason(self) -> str:
        cfg = _settings()
        if not cfg.get("base_url"):
            return "memory.memos.base_url (or MEMOS_URL) is not set"
        if not _token(cfg):
            return "MEMOS_TOKEN is not set"
        return ""

    def initialize(self, session_id: str, **kwargs) -> None:
        cfg = _settings()
        self._cfg = cfg
        self._base = str(cfg.get("base_url") or "").rstrip("/")
        self._token = _token(cfg)
        self._session_id = session_id or ""
        self._platform = _slug(str(kwargs.get("platform") or ""))
        self._threads: list[threading.Thread] = []
        self._seen: list[str] = []
        self._lock = threading.Lock()
        self._stored = 0
        self._failed = 0

    # -- HTTP ---------------------------------------------------------------

    def _request(self, method: str, path: str, body: Optional[dict] = None,
                 params: Optional[dict] = None) -> dict:
        url = f"{self._base}{path}"
        if params:
            url += "?" + urllib.parse.urlencode(params)
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", f"Bearer {self._token}")
        req.add_header("Accept", "application/json")
        if data is not None:
            req.add_header("Content-Type", "application/json")
        with urllib.request.urlopen(req, timeout=_TIMEOUT) as resp:
            raw = resp.read().decode()
        return json.loads(raw) if raw else {}

    def _create(self, content: str) -> dict:
        return self._request("POST", "/api/memos", {
            "content": content,
            "visibility": str(self._cfg.get("visibility") or "PRIVATE"),
        })

    def _spawn(self, fn, *args) -> None:
        def run() -> None:
            try:
                fn(*args)
                with self._lock:
                    self._stored += 1
            except Exception as exc:
                with self._lock:
                    self._failed += 1
                logger.debug("memos write failed: %s", exc)

        thread = threading.Thread(target=run, daemon=True)
        with self._lock:
            self._threads = [t for t in self._threads if t.is_alive()][-4:] + [thread]
        thread.start()

    def _first_time(self, content: str) -> bool:
        digest = hashlib.sha256(content.encode()).hexdigest()
        with self._lock:
            if digest in self._seen:
                return False
            self._seen = (self._seen + [digest])[-_DEDUPE:]
        return True

    # -- composition --------------------------------------------------------

    def _tags(self, *extra: str) -> str:
        base = _slug(str(self._cfg.get("tag") or "hermes")) or "hermes"
        tags = ["#" + base]
        session = _slug(self._session_id)
        session = session[5:] if session.startswith("sess-") else session
        session = session[:8]
        if session:
            tags.append("#sess-" + session)
        if self._platform:
            tags.append("#" + self._platform)
        tags.extend("#" + _slug(t) for t in extra if t)
        return " ".join(tags)

    # -- provider hooks -----------------------------------------------------

    def system_prompt_block(self) -> str:
        return (
            "# Memos archive\n"
            f"Turns are archived to {getattr(self, '_base', '') or 'Memos'}. "
            "Use memo_search to recall past conversation, memo_store to file a note "
            "deliberately."
        )

    def sync_turn(self, user_content: str, assistant_content: str, *,
                  session_id: str = "", messages: Optional[list[dict[str, Any]]] = None,
                  turn_author: Optional[dict[str, Any]] = None) -> None:
        cfg = getattr(self, "_cfg", None)
        if not cfg or not cfg.get("store_turns", True):
            return
        answer = (assistant_content or "").strip()
        if len(answer) < int(cfg.get("min_chars", 120)):
            return
        question = _clip(user_content or "", _MAX_QUESTION)
        parts = [_clip(answer, _MAX_ANSWER)]
        if question:
            parts.append("> " + question.replace("\n", "\n> "))
        parts.append(time.strftime("%Y-%m-%d %H:%M") + " · " + self._tags())
        memo = "\n\n".join(parts)
        if self._first_time(memo):
            self._spawn(self._create, memo)

    def on_memory_write(self, action: str, target: str, content: str,
                        metadata: Optional[dict[str, Any]] = None) -> None:
        cfg = getattr(self, "_cfg", None)
        if not cfg or not cfg.get("mirror_memory", True):
            return
        if action not in ("add", "replace"):
            return
        text = _clip(content or "", _MAX_MEMORY)
        if not text:
            return
        label = "user profile" if target == "user" else "agent memory"
        memo = f"**{label}**\n\n{text}\n\n" + time.strftime("%Y-%m-%d %H:%M") + " · " + self._tags("memory")
        if self._first_time(memo):
            self._spawn(self._create, memo)

    # -- tools --------------------------------------------------------------

    def get_tool_schemas(self) -> list[dict[str, Any]]:
        return [
            {
                "name": "memo_search",
                "description": "Search the Memos archive of past conversations and notes.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "query": {"type": "string", "description": "Substring to match in memo content."},
                        "limit": {"type": "integer", "minimum": 1, "maximum": 50, "default": 10},
                    },
                    "required": ["query"],
                },
            },
            {
                "name": "memo_store",
                "description": "File a note in the Memos archive.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "content": {"type": "string", "description": "Memo body; #hashtags become Memos tags."},
                    },
                    "required": ["content"],
                },
            },
        ]

    def handle_tool_call(self, tool_name: str, args: dict[str, Any], **kwargs) -> str:
        if tool_name == "memo_search":
            return self._tool_search(args)
        if tool_name == "memo_store":
            return self._tool_store(args)
        raise NotImplementedError(f"Provider {self.name} does not handle tool {tool_name}")

    def _tool_search(self, args: dict[str, Any]) -> str:
        query = str(args.get("query") or "").strip()
        if not query:
            return json.dumps({"error": "query is required"})
        limit = max(1, min(int(args.get("limit") or 10), 50))
        result = self._request("GET", "/api/memos", params={
            "pageSize": limit,
            "filter": f'content.contains("{_cel_quote(query)}")',
        })
        memos = result.get("memos") or []
        return json.dumps({
            "count": len(memos),
            "memos": [
                {
                    "name": m.get("name"),
                    "createTime": m.get("createTime"),
                    "content": _clip(m.get("content") or "", 1200),
                }
                for m in memos
            ],
        }, ensure_ascii=False)

    def _tool_store(self, args: dict[str, Any]) -> str:
        content = _clip(args.get("content") or "", _MAX_ANSWER)
        if not content:
            return json.dumps({"error": "content is required"})
        memo = self._create(content + "\n\n" + self._tags())
        return json.dumps({"ok": True, "name": memo.get("name"), "createTime": memo.get("createTime")})

    # -- setup --------------------------------------------------------------

    def get_config_schema(self) -> list[dict[str, Any]]:
        return [
            {"key": "base_url", "description": "Memos base URL", "required": True},
            {"key": "token_env", "description": "Env var holding a Memos access token",
             "default": "MEMOS_TOKEN"},
            {"key": "visibility", "description": "Visibility for new memos",
             "default": "PRIVATE", "choices": ["PRIVATE", "PROTECTED", "PUBLIC"]},
            {"key": "min_chars", "description": "Skip turns whose answer is shorter than this",
             "type": "integer", "default": 120, "minimum": 0},
            {"key": "store_turns", "description": "Archive each completed turn",
             "type": "boolean", "default": True},
            {"key": "mirror_memory", "description": "Mirror memory-tool writes",
             "type": "boolean", "default": True},
            {"key": "tag", "description": "Base hashtag for archived memos", "default": "hermes"},
        ]

    def save_config(self, values: dict[str, Any], hermes_home: str) -> None:
        try:
            from hermes_cli.config import load_config, save_config
            cfg = load_config() or {}
            memory = cfg.setdefault("memory", {})
            memory.setdefault("memos", {}).update(values)
            save_config(cfg, merge_existing=True)
        except Exception as exc:
            logger.debug("memos save_config skipped: %s", exc)

    def shutdown(self) -> None:
        with self._lock:
            threads = list(self._threads)
        for thread in threads:
            thread.join(timeout=3.0)

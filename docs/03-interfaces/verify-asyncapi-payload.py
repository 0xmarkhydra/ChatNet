# /// script
# requires-python = ">=3.10"
# dependencies = ["jsonschema==4.26.0"]
# ///
"""Fixtures for the SSE payload contract, based on the production Go writers.

Version 1.0.0 (2026-12-15). Baseline: 16071abb866ca2483818fd154038063e6f3d56fd.
Sources: backend/cmd/chat/main.go, backend/cmd/chat/presence.go,
backend/cmd/call/main.go and backend/cmd/feed/mentions.go.
"""

import json
from pathlib import Path
import sys

from jsonschema import Draft7Validator


def main() -> int:
    spec = Path(sys.argv[1]) if len(sys.argv) == 2 else Path(__file__).with_name("realtime.asyncapi.json")
    messages = json.loads(spec.read_text(encoding="utf-8"))["components"]["messages"]
    update = messages["ChatUpdate"]
    cases = [
        ("type-only presence", "ChatUpdate", {"type": "presence.changed"}, True),
        ("presence must not expose conversation ID", "ChatUpdate", {"type": "presence.changed", "conversationId": 7}, False),
        ("presence must not expose arbitrary fields", "ChatUpdate", {"type": "presence.changed", "unexpected": True}, False),
        ("future type does not require conversation ID", "ChatUpdate", {"type": "future.account-event"}, True),
        ("future type can carry additional data", "ChatUpdate", {"type": "future.account-event", "detail": {"count": 1}}, True),
        ("unknown type with a normal conversation ID", "ChatUpdate", {"type": "future.conversation-event", "conversationId": 7}, True),
        ("invalid type", "ChatUpdate", {"type": 3}, False),
        ("missing type", "ChatUpdate", {}, False),
        ("zero conversation ID for Feed signal", "ChatUpdate", {"type": "feed.notification.updated", "conversationId": 0}, True),
        ("Call update", "ChatUpdate", {"type": "call.created", "conversationId": 7, "callId": "c7"}, True),
        ("empty revoke frame", "SessionRevoked", {}, True),
        ("nonempty revoke frame", "SessionRevoked", {"unexpected": True}, False),
    ]
    for kind in update["x-observed-types"]:
        if kind != "presence.changed":
            cases.extend([
                (f"{kind} accepts an integer conversation ID", "ChatUpdate", {"type": kind, "conversationId": 7}, True),
                (f"{kind} requires a conversation ID", "ChatUpdate", {"type": kind}, False),
            ])

    validators = {}
    for name, item in messages.items():
        schema = item["payload"]
        Draft7Validator.check_schema(schema)
        validators[name] = Draft7Validator(schema)

    failed = []
    for label, message, payload, expected in cases:
        if validators[message].is_valid(payload) != expected:
            failed.append(label)
    for label in failed:
        print(f"FAIL: {label}", file=sys.stderr)
    summary = f"{len(cases) - len(failed)}/{len(cases)} AsyncAPI SSE payload fixtures passed"
    print(summary)
    return int(bool(failed))


if __name__ == "__main__":
    raise SystemExit(main())

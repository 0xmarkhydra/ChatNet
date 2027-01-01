# /// script
# requires-python = ">=3.10"
# dependencies = ["jsonschema==4.26.0"]
# ///
"""Fixtures for the SSE payload contract, based on the production Go writers.

Version 1.1.0 (2026-12-30). Baseline: a868c2c7182a1fbb1321e57047820b256cd67005.
Sources: chat/realtime.go, auth/security_history.go, feed/travel_realtime.go.
"""

import json
from pathlib import Path
import sys

from jsonschema import Draft7Validator


def shared_wire_cases() -> list[tuple]:
    """Read complete frames from the existing client fixture subset.

    This is not a general SSE parser. Incomplete tails, comments and the one
    deliberately malformed JSON frame remain transport-level test cases.
    """
    fixture = Path(__file__).resolve().parents[2] / "testdata/sse/phase1.json"
    cases = []
    malformed = 0
    message_names = {
        "update": "ChatUpdate",
        "resync": "Resync",
        "session-revoked": "SessionRevoked",
    }
    for case in json.loads(fixture.read_text(encoding="utf-8"))["cases"]:
        for index, frame in enumerate(case["wire"].split("\n\n")[:-1]):
            lines = frame.splitlines()
            data = [line[6:] for line in lines if line.startswith("data: ")]
            if not data:
                continue
            events = [line[7:] for line in lines if line.startswith("event: ")]
            if len(data) != 1 or len(events) != 1 or events[0] not in message_names:
                raise ValueError(f"Unhandled shared SSE fixture frame: {case['id']}")
            try:
                payload = json.loads(data[0])
            except json.JSONDecodeError:
                if case["id"] != "malformed":
                    raise
                malformed += 1
                continue
            cases.append(
                (f"shared wire {case['id']} frame {index}", message_names[events[0]], payload, True)
            )
    if malformed != 1 or not cases:
        raise ValueError("Unexpected shared wire fixture coverage")
    return cases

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
        ("null type", "ChatUpdate", {"type": None}, False),
        ("invalid conversation ID", "ChatUpdate", {"type": "message", "conversationId": "7"}, False),
        ("zero conversation ID for Feed signal", "ChatUpdate", {"type": "feed.notification.updated", "conversationId": 0}, True),
        ("Call update", "ChatUpdate", {"type": "call.created", "conversationId": 7, "callId": "c7"}, True),
        ("empty revoke frame", "SessionRevoked", {}, True),
        ("nonempty revoke frame", "SessionRevoked", {"unexpected": True}, False),
        ("full resync", "Resync", {"scope": "all"}, True),
        ("invalid resync scope", "Resync", {"scope": "unknown"}, False),
        ("missing resync scope", "Resync", {}, False),
        ("extra resync field", "Resync", {"scope": "all", "unexpected": True}, False),
    ]
    for kind in update["x-observed-types"]:
        if kind == "security.login":
            cases.extend([
                ("login signal", "ChatUpdate", {"type": kind, "newDevice": True}, True),
                ("missing newDevice", "ChatUpdate", {"type": kind}, False),
                ("false newDevice", "ChatUpdate", {"type": kind, "newDevice": False}, False),
            ])
        elif kind == "contacts.changed":
            envelope = {"schema": "chatnet.entities.v1", "has": {"friendConnections:friends": []}}
            cases.extend([
                ("Contacts change with revision and envelope", "ChatUpdate", {"type": kind, "revision": 7, "entities": envelope}, True),
                ("Contacts change missing revision", "ChatUpdate", {"type": kind, "entities": envelope}, False),
                ("Contacts change missing envelope", "ChatUpdate", {"type": kind, "revision": 7}, False),
                ("Contacts change non-object envelope", "ChatUpdate", {"type": kind, "revision": 7, "entities": []}, False),
                ("Contacts change negative revision", "ChatUpdate", {"type": kind, "revision": -1, "entities": envelope}, False),
                ("Contacts change fractional revision", "ChatUpdate", {"type": kind, "revision": 1.5, "entities": envelope}, False),
                ("Contacts change null envelope", "ChatUpdate", {"type": kind, "revision": 7, "entities": None}, False),
            ])
        elif kind == "contacts.resync":
            cases.extend([
                ("Contacts resync with revision", "ChatUpdate", {"type": kind, "revision": 7}, True),
                ("Contacts resync from zero", "ChatUpdate", {"type": kind, "revision": 0}, True),
                ("Contacts resync missing revision", "ChatUpdate", {"type": kind}, False),
                ("Contacts resync negative revision", "ChatUpdate", {"type": kind, "revision": -1}, False),
                ("Contacts resync non-integer revision", "ChatUpdate", {"type": kind, "revision": "7"}, False),
                ("Contacts resync fractional revision", "ChatUpdate", {"type": kind, "revision": 1.5}, False),
            ])
        elif kind != "presence.changed":
            cases.extend([
                (f"{kind} accepts an integer conversation ID", "ChatUpdate", {"type": kind, "conversationId": 7}, True),
                (f"{kind} requires a conversation ID", "ChatUpdate", {"type": kind}, False),
            ])

    cases.extend(shared_wire_cases())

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

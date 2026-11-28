"""Checklist ticks are written back into stored assistant messages (both storage formats)."""
import json

from fastapi.testclient import TestClient

from app.main import app
from app.services.widget_state import apply_checklist_state


def _checklist(widget_id: str, *checked: bool) -> str:
    items = [{"id": f"i{n}", "text": f"item {n}", "checked": c} for n, c in enumerate(checked, 1)]
    return "```widget:checklist\n" + json.dumps({"id": widget_id, "title": "T", "items": items}) + "\n```"


def _items(content: str) -> list[dict]:
    body = content.split("```widget:checklist\n", 1)[1].split("\n```", 1)[0]
    return json.loads(body)["items"]


def test_updates_only_the_targeted_checklist():
    content = f"Intro\n\n{_checklist('a', False, False)}\n\nMore\n\n{_checklist('b', False)}"
    out = apply_checklist_state(content, "a", ["i2"])
    assert out is not None
    first, second = out.split("More")
    assert [i["checked"] for i in _items(first)] == [False, True]
    assert [i["checked"] for i in _items(second)] == [False]  # other widget untouched
    assert out.startswith("Intro")


def test_unchecking_clears_ticks():
    out = apply_checklist_state(_checklist("a", True, True), "a", [])
    assert [i["checked"] for i in _items(out)] == [False, False]


def test_missing_widget_returns_none():
    assert apply_checklist_state(_checklist("a", False), "zzz", ["i1"]) is None
    assert apply_checklist_state("plain text", "a", []) is None


def test_malformed_block_left_untouched():
    content = "```widget:checklist\n{not json\n```"
    assert apply_checklist_state(content, "a", ["x"]) is None


def test_json_lines_presentation_messages():
    node = {"id": "p1", "type": "Paragraph", "text": "Plan:\n\n" + _checklist("a", False, False)}
    other = {"id": "h1", "type": "Heading", "text": "Title", "level": 1}
    content = json.dumps(other) + "\n" + json.dumps(node)
    out = apply_checklist_state(content, "a", ["i1"])
    assert out is not None
    lines = out.split("\n")
    assert json.loads(lines[0]) == other
    assert [i["checked"] for i in _items(json.loads(lines[1])["text"])] == [True, False]


def test_route_requires_auth():
    res = TestClient(app).patch("/conversations/1/messages/0/widgets/a", json={"checked": []})
    assert res.status_code == 401

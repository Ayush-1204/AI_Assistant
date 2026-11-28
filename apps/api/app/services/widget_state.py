"""Rewrite interactive-widget state inside stored assistant messages.

Assistant messages can contain ```widget:<type> fenced JSON blocks (rendered as interactive
widgets by the client). When the user ticks a checklist item, the tick is written back into
the stored message so it survives reloads and the model sees it on later turns.

Messages come in two storage formats:
- plain markdown (normal chat path), and
- JSON lines of presentation nodes (tool path), where a fence sits inside a node's "text".
"""
import json
import re

_CHECKLIST_FENCE = re.compile(r"(```widget:checklist[ \t]*\n)(.*?)(\n```)", re.DOTALL)


def _rewrite_markdown(text: str, widget_id: str, checked: set[str]) -> tuple[str, bool]:
    found = False

    def repl(m: re.Match) -> str:
        nonlocal found
        try:
            data = json.loads(m.group(2))
        except ValueError:
            return m.group(0)  # malformed block: leave untouched
        if not isinstance(data, dict) or str(data.get("id")) != widget_id:
            return m.group(0)
        items = data.get("items")
        if not isinstance(items, list):
            return m.group(0)
        for i, item in enumerate(items):
            if isinstance(item, dict):
                item_id = str(item.get("id") or f"item-{i + 1}")
                item["id"] = item_id
                item["checked"] = item_id in checked
        found = True
        return f"{m.group(1)}{json.dumps(data, ensure_ascii=False)}{m.group(3)}"

    return _CHECKLIST_FENCE.sub(repl, text), found


def apply_checklist_state(content: str, widget_id: str, checked: list[str]) -> str | None:
    """Return the content with the checklist's ticks updated, or None if no such checklist exists."""
    checked_set = {str(c) for c in checked}

    new_content, found = _rewrite_markdown(content, widget_id, checked_set)
    if found:
        return new_content

    # Tool-path messages: JSON lines of nodes whose "text" may hold the fence
    lines = content.split("\n")
    changed = False
    for i, line in enumerate(lines):
        stripped = line.strip()
        if not stripped.startswith("{"):
            continue
        try:
            node = json.loads(stripped)
        except ValueError:
            continue
        if not isinstance(node, dict) or not isinstance(node.get("text"), str):
            continue
        new_text, hit = _rewrite_markdown(node["text"], widget_id, checked_set)
        if hit:
            node["text"] = new_text
            lines[i] = json.dumps(node, ensure_ascii=False)
            changed = True
    return "\n".join(lines) if changed else None

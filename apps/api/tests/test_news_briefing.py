"""General news requests become a location-aware, multi-topic briefing (news_briefing.py)."""
import pytest

from app.services.ai.news_briefing import build_briefing, is_general_news_request
from app.services.geo import Place


@pytest.mark.parametrize("prompt", [
    "tell me latest news today",
    "what's the news?",
    "news",
    "Headlines please",
    "give me today's news",
    "what is happening today",
    "latest news for me",
    "hey, top stories this morning",
])
def test_general_news_requests(prompt):
    assert is_general_news_request(prompt)


@pytest.mark.parametrize("prompt", [
    "latest AI news",
    "cricket news today",
    "news about the Brazil election",
    "what's new in Flutter 4",
    "summarise this news article for me: https://example.com/a",
    "",
    None,
])
def test_topic_or_other_requests_are_left_to_the_planner(prompt):
    assert not is_general_news_request(prompt)


def test_briefing_covers_local_national_topics_and_world():
    plan, instruction = build_briefing(Place(city="Faridabad", state="Haryana", country="India"))
    queries = [t["tool_arguments"]["query"] for t in plan["tasks"]]

    assert "Faridabad news today" in queries
    assert "Haryana news today" in queries
    for topic in ("politics", "economy", "technology", "sports", "science"):
        assert any(q.startswith("India") and topic in q for q in queries), topic
    assert any(q.startswith("world") for q in queries)

    assert all(t["capability"] == "News Search" and not t["dependencies"] for t in plan["tasks"])  # all parallel
    assert plan["output_structure"] == "news_briefing" and plan["tools_needed"]
    assert plan["skip_validation"]  # trusted, date-filtered sources: no per-result LLM check
    # Sections are requested in order: local, national, world.
    assert instruction.index("Faridabad & Haryana") < instruction.index("'India'") < instruction.index("World")
    assert "No major updates today" in instruction
    assert "Do NOT add widget blocks" in instruction  # no invented market numbers in a briefing


def test_briefing_without_location_still_covers_the_world():
    plan, instruction = build_briefing(None)
    queries = [t["tool_arguments"]["query"] for t in plan["tasks"]]
    assert queries and all("world" in q or "global" in q for q in queries)
    assert "Local" not in instruction


def test_place_display_skips_repeated_names():
    assert Place(city="Delhi", state="Delhi", country="India").display == "Delhi, India"

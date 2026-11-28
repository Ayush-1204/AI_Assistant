"""General "what's the news?" requests → a location-aware, multi-topic briefing.

Instead of letting the planner run one broad search (which returned whatever was globally loud,
e.g. a Brazilian election for a user in India), a general news request gets a fixed set of
parallel searches: local (city, state), national by topic (politics, economy, tech, sports, …)
and international, and the answer is laid out in those sections.
"""
import re

from app.services.geo import Place

# The whole message is a general news request ("tell me latest news today", "what's the news?",
# "headlines", "news briefing for me"). Topic-specific requests ("AI news", "cricket news") don't match.
_GENERAL_NEWS = re.compile(
    r"^\s*(?:(?:hey|hi|hello|ok|okay|so)[,!]?\s+)?(?:(?:can|could|would) you\s+)?(?:please\s+)?"
    r"(?:(?:tell|give|show|get|bring|read)\s+me\s+|what(?:'s| is| are)\s+(?:in\s+)?)?"
    r"(?:the\s+|some\s+|my\s+)?(?:latest|today'?s|top|breaking|current|recent|morning|evening|daily|important)?\s*"
    r"(?:news|headlines|top stories|news briefing|briefing|news update|news updates|current events)"
    r"(?:\s+(?:today|for today|now|right now|of the day|this morning|this evening|please|for me|around me|near me))*"
    r"\s*[?.!]*\s*$"
    r"|^\s*what(?:'s| is)\s+happening(?:\s+(?:today|now|right now|in the world|around me|near me))*\s*[?.!]*\s*$",
    re.IGNORECASE,
)

# National topics covered in every briefing.
_NATIONAL_TOPICS = [
    ("Politics", "politics news today"),
    ("Economy & Business", "economy business markets news today"),
    ("Technology", "technology startups news today"),
    ("Sports", "sports news today"),
    ("Science & Health", "science health news today"),
]


def is_general_news_request(prompt: str | None) -> bool:
    return bool(prompt and len(prompt) < 120 and _GENERAL_NEWS.search(prompt))


def _task(task_id: str, name: str, query: str, n: int) -> dict:
    return {
        "id": task_id,
        "name": name,
        "capability": "News Search",
        "tool_arguments": {"query": query, "max_results": n, "days": 1},
        "dependencies": [],
        "expectedOutput": f"Today's articles: {name}",
    }


def build_briefing(place: Place | None) -> tuple[dict, str]:
    """Returns (upfront plan with parallel news searches, layout instruction for the answer)."""
    tasks: list[dict] = []
    sections: list[str] = []

    city = place.city if place else None
    state = place.state if place and place.state != city else None
    country = place.country if place else None

    if city or state:
        local_name = " & ".join(p for p in (city, state) if p)
        if city:
            tasks.append(_task("local_city", f"Local: {city}", f"{city} news today", 3))
        if state:
            tasks.append(_task("local_state", f"Local: {state}", f"{state} news today", 3))
        sections.append(f"'📍 Local — {local_name}'")

    if country:
        for i, (label, q) in enumerate(_NATIONAL_TOPICS):
            tasks.append(_task(f"national_{i}", f"{country}: {label}", f"{country} {q}", 2))
        sections.append(f"'{country}' with sub-headings " + ", ".join(label for label, _ in _NATIONAL_TOPICS))

    tasks.append(_task("world", "World", "world international news today", 3))
    tasks.append(_task("world_tech", "World: Technology", "global technology AI news today", 2))
    tasks.append(_task("world_business", "World: Business", "global markets business news today", 2))
    sections.append("'🌍 World' (international politics, business, technology)")

    plan = {
        "tools_needed": True,
        "output_structure": "news_briefing",
        "is_parallelizable": True,
        "tasks": tasks,
        # news_search already keeps only trusted publishers from the last 24 h.
        "skip_validation": True,
        "reasoning": "General news request: location-aware multi-topic briefing.",
    }
    where = f" for a reader in {place.display}" if place and place.display else ""
    instruction = (
        f"\n\n(Format this as a NEWS BRIEFING{where}. Sections in this order: {'; '.join(sections)}. "
        "Under each heading give the 2–3 most important stories as NewsCards with the correct category, "
        "using ONLY the retrieved articles, newest first, no duplicates across sections. "
        "If a section has no recent articles, say 'No major updates today' instead of inventing anything. "
        "Do NOT add widget blocks, charts, stats or market numbers to a briefing: only facts from the articles.)"
    )
    return plan, instruction

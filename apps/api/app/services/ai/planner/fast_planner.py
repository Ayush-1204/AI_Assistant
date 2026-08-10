"""
FastPlanner - Zero-LLM, zero-latency task graph builder.

For well-classified intents (SEARCH, UTILITY, TASK, CALENDAR), the task
graph is completely deterministic.  This module constructs it in microseconds
using regex + substring matching, bypassing the UpfrontPlanner (which costs
one full LLM round-trip, typically 3-5s).

Returns a dict matching the exact schema UpfrontPlanner produces:
    {
        "tools_needed": True,
        "output_structure": "<type>",
        "is_parallelizable": True/False,
        "tasks": [{ "id", "name", "capability", "tool_arguments", "dependencies", "expectedOutput" }],
        "reasoning": "<short string>"
    }
"""

import re
import logging
from typing import Any

logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _make_task(task_id, name, capability, tool_arguments, expected_output, dependencies=None):
    return {
        "id": task_id,
        "name": name,
        "capability": capability,
        "tool_arguments": tool_arguments,
        "dependencies": dependencies or [],
        "expectedOutput": expected_output,
    }


def _plan(tasks, output_structure, reasoning, parallelizable=True):
    return {
        "tools_needed": True,
        "output_structure": output_structure,
        "is_parallelizable": parallelizable,
        "tasks": tasks,
        "reasoning": f"[FastPlanner] {reasoning}",
    }


_LOC_RE = re.compile(
    r"\b(?:in|at|for|of|near|around)\s+([A-Za-z][\w\s,]{1,40}?)(?:\s+today|\s+now|\s+right now|\s+tomorrow|\?|$)",
    re.IGNORECASE,
)
_TOPIC_RE = re.compile(
    r"\b(?:about|on|regarding|related to|for)\s+(.{3,50}?)(?:\s+today|\s+now|\?|$)",
    re.IGNORECASE,
)


def _extract_location(query):
    m = _LOC_RE.search(query)
    return m.group(1).strip() if m else ""


def _extract_topic(query):
    m = _TOPIC_RE.search(query)
    return m.group(1).strip() if m else ""


def _clean_query(query):
    filler = re.compile(
        r"^(?:tell me|show me|give me|get me|find me|i want to know|"
        r"can you tell me|please tell me|let me know|"
        r"i would like to know|could you|please|hey|ok|okay)\s+",
        re.IGNORECASE,
    )
    q = filler.sub("", query.strip())
    return re.sub(r"\s+", " ", q).strip()


# ---------------------------------------------------------------------------
# Sub-classifiers
# ---------------------------------------------------------------------------

def _try_weather(lower, query):
    weather_kws = [
        "weather", "temperature", "temp ", "forecast", "humidity",
        "raining", "snowing", "wind speed", "sunny", "cloudy", "feels like",
    ]
    if not any(kw in lower for kw in weather_kws):
        return None
    location = _extract_location(query)
    args = {"location": location} if location else {}
    return _plan(
        [_make_task("t1", "Get Weather", "get_weather", args, "Current weather and forecast")],
        "direct_answer", f"Weather query, location='{location or 'auto'}'",
    )


def _try_news(lower, query):
    news_kws = [
        " news", "news ", "headlines", "breaking", "current events",
        "what happened today", "today's top", "latest update",
    ]
    if not any(kw in lower for kw in news_kws):
        return None
    topic = _extract_topic(query) or _extract_location(query) or _clean_query(query)
    return _plan(
        [_make_task("t1", "News Search", "news_search",
                    {"query": topic, "max_results": 8},
                    "News articles with titles, summaries and URLs")],
        "news_briefing", f"News query, search='{topic}'",
    )


def _try_stock(lower, query):
    stock_kws = ["stock price", "share price", "market cap", " stock ", "sensex", "nifty", "crypto", "bitcoin", "ethereum", "coin price"]
    if not any(kw in lower for kw in stock_kws):
        return None
    clean = _clean_query(query)
    return _plan(
        [_make_task("t1", "Finance Search", "web_search",
                    {"query": clean}, "Current price and market data")],
        "direct_answer", f"Finance/stock query '{clean}'",
    )


def _try_calculator(lower, query):
    math_ops = re.search(r"[\d.]+\s*[+\-*/^%]\s*[\d.]+", query)
    is_math = bool(math_ops) or any(kw in lower for kw in ["calculate", "compute", "evaluate", "square root", "factorial"])
    if not is_math:
        return None
    expr = math_ops.group(0) if math_ops else _clean_query(query)
    return _plan(
        [_make_task("t1", "Calculate", "calculator", {"expression": expr}, "Numeric result")],
        "direct_answer", f"Math expression '{expr}'",
    )


def _try_unit_convert(lower, query):
    convert_kws = [
        "convert ", "how many ", "how much is ", "exchange rate",
        " to km", " to miles", " to kg", " to lbs", " to celsius",
        " to fahrenheit", " to usd", " to eur", " to inr",
    ]
    if not any(kw in lower for kw in convert_kws):
        return None
    clean = _clean_query(query)
    return _plan(
        [_make_task("t1", "Unit Conversion", "unit_convert", {"query": clean}, "Converted value")],
        "direct_answer", f"Conversion: '{clean}'",
    )


def _try_timezone(lower, query):
    tz_kws = ["what time is it in", "time in ", "timezone for", "timezone of", "current time in", "local time in"]
    if not any(kw in lower for kw in tz_kws):
        return None
    location = _extract_location(query) or _clean_query(query)
    return _plan(
        [_make_task("t1", "Timezone", "timezone_tool", {"location": location}, "Current time in timezone")],
        "direct_answer", f"Timezone for '{location}'",
    )


def _try_random(lower, query):
    rand_kws = ["flip a coin", "flip coin", "roll a dice", "roll dice", "roll a die", "random number", "pick a random", "random choice", "pick one"]
    if not any(kw in lower for kw in rand_kws):
        return None
    mode = "coin" if "coin" in lower else ("dice" if any(x in lower for x in ["dice", "die"]) else "number")
    return _plan(
        [_make_task("t1", "Random", "random_choice", {"mode": mode, "query": query}, "Random result")],
        "direct_answer", f"Random mode={mode}",
    )


def _try_datetime(lower, query):
    dt_kws = ["what time is it", "what is the time", "what's the time", "today's date", "what day is it", "current date", "what is today"]
    if not any(kw in lower for kw in dt_kws):
        return None
    return _plan(
        [_make_task("t1", "Date/Time", "datetime_tool", {}, "Current date and time")],
        "direct_answer", "Local datetime",
    )


def _try_academic(lower, query):
    acad_kws = ["research paper", "arxiv", "academic paper", "scientific paper", "journal article", "latest research on", "recent study"]
    if not any(kw in lower for kw in acad_kws):
        return None
    clean = _clean_query(query)
    return _plan(
        [_make_task("t1", "Academic Search", "arxiv", {"query": clean, "max_results": 5}, "Paper list")],
        "report", f"Academic search '{clean}'",
    )


def _try_image_search(lower, query):
    img_kws = ["show me pictures", "show me images", "find pictures", "find images", "get pictures", "images of", "pictures of", "photo of"]
    if not any(kw in lower for kw in img_kws):
        return None
    clean = _clean_query(query)
    return _plan(
        [_make_task("t1", "Image Search", "image_search", {"query": clean, "num_results": 6}, "Image URLs")],
        "direct_answer", f"Image search '{clean}'",
    )


def _try_reminder(lower, query):
    remind_kws = ["remind me", "set a reminder", "set reminder", "add reminder", "create reminder", "reminder for"]
    if not any(kw in lower for kw in remind_kws):
        return None
    return _plan(
        [_make_task("t1", "Create Reminder", "reminders_tool", {"query": query}, "Confirmation")],
        "direct_answer", "Reminder creation", parallelizable=False,
    )


def _try_task_todo(lower, query):
    task_kws = ["add to my todo", "add to todo", "todo list", "to-do", "set an alarm", "alarm for", "note that", "note this", "add to list", "make a note", "create a task"]
    if not any(kw in lower for kw in task_kws):
        return None
    cap = "notes_tool" if any(kw in lower for kw in ["note that", "note this", "make a note"]) else "tasks_tool"
    return _plan(
        [_make_task("t1", "Create Task", cap, {"query": query}, "Confirmation")],
        "direct_answer", f"Task via '{cap}'", parallelizable=False,
    )


def _try_calendar(lower, query):
    cal_kws = ["schedule a meeting", "schedule meeting", "add to calendar", "add event", "book a meeting",
               "set appointment", "create event", "calendar event", "what's on my calendar", "my next event",
               "next meeting", "upcoming meeting", "show my calendar", "list events", "my schedule"]
    if not any(kw in lower for kw in cal_kws):
        return None
    is_read = any(kw in lower for kw in ["what's on", "my next", "upcoming", "show my", "list events", "my schedule"])
    return _plan(
        [_make_task("t1", "Calendar", "google_calendar",
                    {"query": query, "action": "read" if is_read else "create"},
                    "Calendar data or confirmation")],
        "direct_answer", f"Calendar {'read' if is_read else 'write'}", parallelizable=False,
    )


def _try_generic_search(lower, query):
    search_kws = [
        "who is", "who was", "what is", "what was", "where is", "when is", "when was",
        "how did", "why did", "tell me about", "explain ", "definition of",
        "meaning of", "history of", "facts about", "biography", "who invented",
    ]
    if not any(kw in lower for kw in search_kws):
        return None
    clean = _clean_query(query)
    is_factual = any(kw in lower for kw in ["who is", "who was", "what is", "definition", "history", "biography"])
    if is_factual:
        return _plan(
            [
                _make_task("t1", "Wikipedia Search", "wikipedia", {"query": clean, "sentences": 5}, "Summary"),
                _make_task("t2", "Web Search", "web_search", {"query": clean}, "Web results"),
            ],
            "direct_answer", f"Parallel Wikipedia + Web for '{clean}'", parallelizable=True,
        )
    return _plan(
        [_make_task("t1", "Web Search", "web_search", {"query": clean}, "Search results")],
        "direct_answer", f"Web search '{clean}'",
    )


# Ordered chain — more specific before more general
_CHAIN = [
    _try_weather,
    _try_news,
    _try_stock,
    _try_calculator,
    _try_unit_convert,
    _try_timezone,
    _try_datetime,
    _try_random,
    _try_academic,
    _try_image_search,
    _try_reminder,
    _try_task_todo,
    _try_calendar,
    _try_generic_search,
]


class FastPlanner:
    """
    Zero-LLM task graph builder.
    Call try_plan() before UpfrontPlanner.generate_plan().
    """

    @staticmethod
    def try_plan(query: str, intent: str) -> dict | None:
        """
        Attempts to build a full task graph without any LLM call.
        Returns a plan dict on success, or None to fall back to UpfrontPlanner.
        """
        if intent.upper() not in {"SEARCH", "UTILITY", "TASK", "CALENDAR"}:
            return None

        lower = query.lower()
        for fn in _CHAIN:
            result = fn(lower, query)
            if result is not None:
                logger.info(f"[FastPlanner] Built via {fn.__name__}: {len(result['tasks'])} task(s)")
                return result

        logger.debug(f"[FastPlanner] No rule matched for intent={intent}, query='{query[:60]}'")
        return None

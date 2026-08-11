"""
Intent Classifier - Phase 40 Regex-First, LLM-Fallback.

CRITICAL ORDERING RULE:
  SEARCH must be evaluated BEFORE UTILITY in _INTENT_PATTERNS.
  Without this, "what is the weather" matches UTILITY's "what is " pattern
  before reaching SEARCH's "weather" patterns - wrong routing.

Tier 1 (zero-latency regex):  handles ~90% of queries, no API call.
Tier 2 (LLM fallback):        fires only for genuinely ambiguous inputs > 20 chars.
"""

import json
import logging

logger = logging.getLogger(__name__)


# Tier 0: Exact-match GENERAL (highest priority, microseconds)
_SOCIAL_EXACT = frozenset([
    "ok", "okay", "alright", "sure", "yep", "yeah", "nope", "nah",
    "yes", "no", "maybe", "perhaps",
    "thanks", "thank you", "ty", "thx", "cheers", "thank u", "thanks a lot",
    "much appreciated", "appreciate it",
    "hi", "hello", "hey", "howdy", "yo", "sup", "what's up", "whats up",
    "hiya", "greetings", "good morning", "good afternoon", "good evening",
    "good night", "gm", "gn",
    "great", "nice", "cool", "good", "perfect", "awesome", "amazing",
    "wonderful", "fantastic", "brilliant", "excellent", "superb",
    "sounds good", "looks good", "got it", "understood", "noted",
    "i see", "makes sense", "right", "correct", "exactly",
    "that's right", "fair enough",
    "bye", "goodbye", "see you", "later", "cya", "take care", "farewell",
    "see ya", "ttyl",
    "continue", "go ahead", "proceed", "next", "more", "tell me more",
    "interesting", "really", "wow", "lol", "haha", "lmao",
    "how are you", "how are you doing", "what's new",
    "what are you", "who are you", "what can you do",
])

# Phrases that are ALWAYS GENERAL - skip the entire pattern scan
_ALWAYS_GENERAL_PREFIXES = (
    "what is the meaning",
    "what is the purpose",
    "explain quantum",
    "explain the concept",
    "how does ai work",
    "what do you think",
    "can you help me",
    "i need help with",
    "write me a",
    "write a poem",
    "write an essay",
    "tell me a joke",
    "give me a fun fact",
)

# SEARCH MUST COME BEFORE UTILITY
_INTENT_PATTERNS: list[tuple[str, list[str]]] = [

    ("SWARM", [
        "spawn multi-agent", "multi-agent loop", "agents debug", "swarm agents",
        "let agents", "code and review", "multi agent", "agent swarm",
        "spawn agents", "coordinate agents",
    ]),

    ("ANTIGRAVITY", [
        "sandbox", "clone repo", "execute python", "linux command",
        "run python", "run script", "bash script", "terminal command",
        "shell command", "scrape website", "read hacker", "agentic task",
        "run code", "execute script", "run a script", "run this code",
        "open terminal", "command line",
    ]),

    ("CALENDAR", [
        "schedule a meeting", "schedule meeting", "add to calendar", "add event",
        "book a meeting", "book meeting", "set appointment", "create event",
        "calendar event", "what's on my calendar", "my next event", "next meeting",
        "upcoming meeting", "when is my meeting", "show my calendar",
        "list my events", "my schedule today", "meetings today",
        "do i have a meeting", "check my calendar",
    ]),

    ("TASK", [
        "remind me", "set a reminder", "set reminder", "add reminder",
        "add to my todo", "add to todo", "todo list", "to-do list",
        "set an alarm", "set alarm", "alarm for", "note that", "note this",
        "add to list", "make a note", "create a task", "create task",
        "add a task", "track my habit", "log expense", "add expense",
        "habit tracker", "create a note", "take a note",
    ]),

    # MEMORY - placed before SEARCH so "who is my" catches before "who is"
    ("MEMORY", [
        "what is my ", "what's my ", "who is my ", "who's my ",
        "do i like", "do i have", "what do i ", "what are my ",
        "remember my", "remember that i", "you know my",
        "my wife", "my husband", "my partner", "my brother", "my sister",
        "my mom", "my dad", "my friend",
        "my name", "my age", "my birthday", "my address", "my phone",
        "my email", "my job", "my company", "my city", "my country",
        "my favorite", "my preference", "i told you", "i said i",
    ]),

    # SEARCH before UTILITY - critical ordering fix
    ("SEARCH", [
        # Weather
        "weather", "temperature", "forecast", "humidity",
        "is it raining", "will it rain", "will it snow", "feels like outside",
        # News
        " news", "news ", "headlines", "breaking",
        "latest news", "today's news", "news about", "recent news",
        "news in ", "news on ", "news from", "news today",
        "current events", "what happened today", "top stories",
        # Finance / stocks
        "stock price", "share price", "market cap", "sensex", "nifty",
        "crypto price", "bitcoin price", "ethereum price",
        "price of ",
        # Sports
        "live score", "current score", "who won", "match result",
        "ipl score", "cricket score", "football score",
        # Media / app control
        "play ", "open ", "launch ", "stream ", "watch ", "listen to ",
        "find me ", "show me ",
        # Explicit search
        "search for", "look up", "find out", "google ", "bing ",
        "search the web", "browse for",
        # Live lookups
        "latest in ", "what's happening", "who is leading", "who won the",
        "who is ", "where is ",
    ]),

    # UTILITY after SEARCH - "what is" removed (too broad)
    ("UTILITY", [
        "convert ", "how many ",
        "what is the exchange", "exchange rate",
        "flip a coin", "roll a dice", "roll dice", "random number",
        "pick a random", "choose randomly", "random between",
        "what time is it in", "time in ", "timezone for", "timezone of",
        "what's the time in", "current time in", "local time in",
        "clipboard", "copy to clipboard",
        "diff ", "difference between ", "file size", "word count",
        "count words", "character count",
        "translate ", "calculate ", "compute ",
        "how do i convert", "% of ", "percent of ",
        "square root", "factorial",
        "binary to", "hex to", "decimal to",
    ]),
]


def _regex_classify(prompt: str) -> str | None:
    stripped = prompt.strip()
    lower = stripped.lower()

    if lower in _SOCIAL_EXACT:
        return "GENERAL"

    if any(lower.startswith(p) for p in _ALWAYS_GENERAL_PREFIXES):
        return "GENERAL"

    for intent, keywords in _INTENT_PATTERNS:
        if any(kw in lower for kw in keywords):
            return intent

    if len(stripped) <= 25:
        return "GENERAL"

    return None


class IntentClassifier:
    """
    Phase 40 Fast Brain - Regex-First, LLM-Fallback.
    Tier 1 handles ~90% of queries with zero network calls.
    """

    def __init__(self):
        # Lazy import to avoid circular dependency with app.dependencies
        pass

    async def classify(self, prompt: str, images: list[str] | None = None) -> str:
        if images and len(images) > 0:
            return "VISION"

        result = _regex_classify(prompt)
        if result is not None:
            logger.debug(f"[IntentClassifier] Regex -> {result} for '{prompt[:50]}'")
            return result

        if len(prompt.strip()) <= 20:
            return "GENERAL"

        return await self._llm_classify(prompt)

    async def _llm_classify(self, prompt: str) -> str:
        system_prompt = (
            "You are a sub-100ms intent classifier. "
            "Categorize the user input into EXACTLY ONE of:\n"
            "TASK, MEMORY, CALENDAR, UTILITY, SEARCH, GENERAL, ANTIGRAVITY, SWARM\n\n"
            "- TASK: reminders, todo, alarms, notes, habits, expenses\n"
            "- MEMORY: what is my wife's name, do I like bread\n"
            "- CALENDAR: schedule a meeting, what is my next event\n"
            "- UTILITY: convert miles to km, timezone Tokyo, flip a coin, calculate\n"
            "- SEARCH: weather, news, stock prices, who won, play a song, open an app\n"
            "- GENERAL: explain quantum physics, write a poem, meaning of life\n"
            "- ANTIGRAVITY: clone repo, run python script, terminal command\n"
            "- SWARM: spawn agents, multi-agent loop\n\n"
            "Return ONLY valid JSON: {\"intent\": \"SEARCH\"}"
        )
        messages = [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": prompt},
        ]
        try:
            import typing
            from app.services.ai.providers.router import ProviderRouter
            from app.dependencies import _router_instance
            router_inst = typing.cast(ProviderRouter, _router_instance)
            result = await router_inst.chat(messages, intent="general")
            start = result.find("{")
            end = result.rfind("}") + 1
            if start != -1 and end > start:
                parsed = json.loads(result[start:end])
                intent = str(parsed.get("intent", "GENERAL")).strip().upper()
                valid = {"TASK", "MEMORY", "CALENDAR", "SEARCH", "GENERAL", "ANTIGRAVITY", "SWARM", "UTILITY"}
                if intent in valid:
                    logger.info(f"[IntentClassifier] LLM -> {intent}")
                    return intent
        except Exception:
            pass
        return "GENERAL"

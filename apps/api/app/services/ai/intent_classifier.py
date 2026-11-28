import json
import re

# Intents that AIService executes with a dedicated pipeline instead of the planner/executor.
SPECIAL_INTENTS = {"vision", "image_generation", "swarm", "antigravity", "deep_research"}

_CLASSIFIER_LABELS = {"task", "memory", "calendar", "search", "general", "antigravity", "swarm", "image_generation"}

_FALLBACK_RULES: list[tuple[str, re.Pattern]] = [
    ("image_generation", re.compile(r"\b(generate an image|create a picture|draw( me)?|picture of|edit (the attached|this) image)\b")),
    ("swarm", re.compile(r"\b(swarm|multi-agent|agents debug)\b")),
    ("antigravity", re.compile(r"\b(sandbox|clone (the |this )?repo|execute python|hacker news|linux command)\b")),
    ("task", re.compile(r"\b(remind|reminder|todo|to-do|alarm|add to (my )?list)\b")),
    ("calendar", re.compile(r"\b(schedule|meeting|event|calendar)\b")),
    ("search", re.compile(r"\b(search|google|weather|news|who won)\b")),
    ("memory", re.compile(r"\b(my|remember)\b")),
]


# Intents with side effects or a very different pipeline must be backed by an explicit cue in
# the user's own words; otherwise the classifier's guess is downgraded to "general".
_OPT_IN_INTENTS: dict[str, re.Pattern] = {
    **{name: pattern for name, pattern in _FALLBACK_RULES if name in ("swarm", "antigravity")},
    "image_generation": re.compile(
        r"\b(image|images|picture|photo|illustration|drawing|draw|paint|painting|sketch|logo|wallpaper|poster|render|artwork)\b"
    ),
}


def normalize_intent(intent: str | None) -> str:
    """Canonical lowercase intent name ("SWARM" -> "swarm", "Deep Research" -> "deep_research")."""
    return (intent or "general").strip().lower().replace(" ", "_").replace("-", "_") or "general"


class IntentClassifier:
    """
    Acts as the Fast Brain. Resolves user intents immediately before the slow context-assembly pipeline.
    Bypassing Vector DBs and extensive prompt generation for simple atomic tasks saves tokens, compute, and latency.
    Always returns a normalized lowercase intent.
    """

    async def classify(self, prompt: str, images: list[str] | None = None) -> str:
        if images:
            return "vision"

        system_prompt = """You are a sub-100ms intent classifier.
Categorize the user's input into EXACTLY ONE of the following tags:
- [TASK] (e.g. reminders, todo list, setting alarm)
- [MEMORY] (e.g. what is my wife's name, do I like bread, who is my brother)
- [CALENDAR] (e.g. schedule a meeting, what is my next event)
- [SEARCH] (e.g. who won the game, what is the weather, recent news)
- [GENERAL] (e.g. what is the meaning of life, hello)
- [IMAGE_GENERATION] (e.g. generate a picture of a cat, draw a landscape, edit the attached image). NOT for charts, graphs or plots.
- [ANTIGRAVITY] ONLY when the user explicitly asks to run code in a sandbox, clone a repo or execute a Linux command
- [SWARM] ONLY when the user explicitly asks for a multi-agent swarm
Charts, plots, visualisations, quizzes, checklists and explanations are [GENERAL].

Return ONLY a valid JSON object in this format, and absolutely nothing else:
{"intent": "TASK"}
"""
        messages = [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": prompt}
        ]

        # We explicitly route this to the cheapest, fastest model possible
        try:
            # Resolved lazily: importing the module-level instance would capture None
            # if this module were imported before the router is first built.
            from app.dependencies import get_provider_router

            result = await get_provider_router().chat(messages, intent="fast")
            start = result.find("{")
            end = result.rfind("}") + 1
            if start != -1 and end > start:
                parsed = json.loads(result[start:end])
                intent = normalize_intent(parsed.get("intent", "GENERAL"))
                if intent in _OPT_IN_INTENTS and not _OPT_IN_INTENTS[intent].search(prompt.lower()):
                    # Heavy agents (sandbox / multi-agent swarm) only when the user explicitly asks;
                    # the classifier liked to send e.g. "plot sine waves" to the sandbox agent.
                    return "general"
                if intent in _CLASSIFIER_LABELS:
                    return intent
        except Exception:
            pass

        # Fallback to keyword rules if the LLM route fails/rejects
        prompt_lower = prompt.lower()
        for intent, pattern in _FALLBACK_RULES:
            if pattern.search(prompt_lower):
                return intent

        return "general"

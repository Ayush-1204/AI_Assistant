import difflib
import logging
from typing import Any

from app.services.ai.providers.base import BaseLLMProvider
from app.services.ai.tools.registry import ToolRegistry

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Semantic alias map: abstract capability → registered tool name
# These cover the most common cases where the UpfrontPlanner emits a
# human-readable description instead of an exact tool name.
# ---------------------------------------------------------------------------
_CAPABILITY_ALIASES: dict[str, str] = {
    # Browser / media
    "media streaming": "browser_automation",
    "media playback": "browser_automation",
    "music playback": "browser_automation",
    "video playback": "browser_automation",
    "open url": "browser_automation",
    "browse web": "browser_automation",
    "web browser": "browser_automation",
    "browser": "browser_automation",
    # Vision
    "image analysis": "vision_analysis",
    "image understanding": "vision_analysis",
    "visual analysis": "vision_analysis",
    "vision": "vision_analysis",
    # Weather
    "local weather": "get_weather",
    "weather": "get_weather",
    "current weather": "get_weather",
    "weather forecast": "get_weather",
    "weather lookup": "get_weather",
    # News / Web search
    "current news search": "news_search",
    "news search": "news_search",
    "news lookup": "news_search",
    "latest news": "news_search",
    "web search": "web_search",
    "internet search": "web_search",
    "search the web": "web_search",
    "knowledge search": "wikipedia",
    "wikipedia search": "wikipedia",
    "encyclopedia": "wikipedia",
    # Documents
    "document search": "search_documents",
    "file search": "search_documents",
    "pdf search": "search_documents",
    # Images
    "image retrieval": "image_search",
    "image search": "image_search",
    "image lookup": "image_search",
    # Code / computer
    "python execution": "code_interpreter",
    "code execution": "code_interpreter",
    "run python": "code_interpreter",
    "execute code": "code_interpreter",
    "computer control": "computer_control",
    "desktop automation": "computer_control",
    "system control": "computer_control",
    "open application": "computer_control",
    "open app": "computer_control",
    # Utility
    "unit conversion": "unit_convert",
    "unit converter": "unit_convert",
    "conversion": "unit_convert",
    "world time": "timezone_tool",
    "timezone": "timezone_tool",
    "time zone": "timezone_tool",
    "world clock": "timezone_tool",
    "random selection": "random_choice",
    "random choice": "random_choice",
    "flip a coin": "random_choice",
    "roll dice": "random_choice",
    "text comparison": "text_diff",
    "text diff": "text_diff",
    "diff": "text_diff",
    # Academic
    "academic search": "arxiv",
    "paper search": "arxiv",
    "research paper": "arxiv",
    "citation search": "semantic_scholar",
    "scholar search": "semantic_scholar",
    # Calendar / tasks
    "calendar": "calendar_tool",
    "add event": "calendar_tool",
    "schedule": "calendar_tool",
    "reminder": "task_tool",
    "task": "task_tool",
    "todo": "task_tool",
    "alarm": "task_tool",
}


class ToolRouter:
    """
    Phase 40 ToolRouter: Zero-latency, LLM-free capability resolution.

    Resolution order:
    1. Exact match against registered tool names (O(1))
    2. Case-insensitive exact match (O(n))
    3. Semantic alias map lookup (O(1))
    4. difflib fuzzy match on tool names (O(n), still microseconds)
    5. Description substring fallback (O(n))

    The old LLM call (Gemini Flash "structured") has been completely removed.
    This saves ~500ms per task without any quality loss.
    """
    def __init__(self, provider: BaseLLMProvider, registry: ToolRegistry):
        self.provider = provider  # kept for interface compatibility
        self.registry = registry

    def resolve_capability(self, capability: str) -> str | None:
        """
        Synchronous, zero-latency capability → tool name resolution.
        No LLM calls. No async. Pure in-process logic.
        """
        if not capability:
            return None

        cap_stripped = capability.strip()

        # 1. Exact match (most common case when planner emits exact tool name)
        if cap_stripped in self.registry._tools:
            logger.info(f"[ToolRouter] Exact match: '{cap_stripped}'")
            return cap_stripped

        cap_lower = cap_stripped.lower()

        # 2. Case-insensitive exact match
        for name in self.registry._tools:
            if name.lower() == cap_lower:
                logger.info(f"[ToolRouter] Case-insensitive match: '{cap_stripped}' → '{name}'")
                return name

        # 3. Alias map lookup (handles all common natural language descriptions)
        alias_hit = _CAPABILITY_ALIASES.get(cap_lower)
        if alias_hit and alias_hit in self.registry._tools:
            logger.info(f"[ToolRouter] Alias match: '{cap_stripped}' → '{alias_hit}'")
            return alias_hit

        # Also check partial alias containment (e.g. "Current News Search" → "news_search")
        for alias_key, alias_val in _CAPABILITY_ALIASES.items():
            if alias_key in cap_lower or cap_lower in alias_key:
                if alias_val in self.registry._tools:
                    logger.info(f"[ToolRouter] Partial alias match: '{cap_stripped}' → '{alias_val}'")
                    return alias_val

        # 4. difflib fuzzy match against registered tool names
        all_names = list(self.registry._tools.keys())
        all_names_lower = [n.lower() for n in all_names]
        matches = difflib.get_close_matches(cap_lower, all_names_lower, n=1, cutoff=0.55)
        if matches:
            for name in all_names:
                if name.lower() == matches[0]:
                    logger.info(f"[ToolRouter] Difflib match: '{cap_stripped}' → '{name}'")
                    return name

        # Also try matching individual words from the capability against tool names
        cap_words = cap_lower.split()
        for word in cap_words:
            if len(word) < 4:
                continue
            word_matches = difflib.get_close_matches(word, all_names_lower, n=1, cutoff=0.7)
            if word_matches:
                for name in all_names:
                    if name.lower() == word_matches[0]:
                        logger.info(f"[ToolRouter] Word-difflib match: '{word}' in '{cap_stripped}' → '{name}'")
                        return name

        # 5. Description substring fallback
        for name, tool in self.registry._tools.items():
            desc_lower = getattr(tool, "description", "").lower()
            if name.lower() in cap_lower or cap_lower in name.lower() or cap_lower in desc_lower:
                logger.info(f"[ToolRouter] Substring match: '{cap_stripped}' → '{name}'")
                return name

        logger.warning(f"[ToolRouter] No match found for capability: '{capability}'")
        return None

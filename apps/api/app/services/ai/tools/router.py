import json
import logging
import re

from app.services.ai.providers.base import BaseLLMProvider
from app.services.ai.tools.registry import ToolRegistry

logger = logging.getLogger(__name__)

# Capability phrases the UpfrontPlanner uses, mapped to concrete tools without an LLM call.
# Checked in order; the first entry whose keywords all prefix-match a word of the capability
# wins, provided the tool is registered for this request. Anything ambiguous goes to the LLM.
_CAPABILITY_ALIASES: list[tuple[tuple[str, ...], str]] = [
    (("image", "analysis"), "vision_analysis"),
    (("news",), "news_search"),
    (("weather",), "get_weather"),
    (("forecast",), "get_weather"),
    (("image",), "image_search"),
    (("picture",), "image_search"),
    (("photo",), "image_search"),
    (("knowledge",), "wikipedia"),
    (("wikipedia",), "wikipedia"),
    (("encyclopedia",), "wikipedia"),
    (("scrape",), "browser"),
    (("scraping",), "browser"),
    (("browser",), "browser"),
    (("web",), "web_search"),
    (("internet",), "web_search"),
    (("calendar",), "google_calendar"),
    (("event",), "google_calendar"),
    (("email",), "google_gmail"),
    (("gmail",), "google_gmail"),
    (("drive",), "google_drive"),
    (("reminder",), "reminders"),
    (("note",), "notes"),
    (("task",), "tasks"),
    (("todo",), "tasks"),
    (("current", "time"), "get_current_time"),
    (("clock",), "get_current_time"),
    (("battery",), "system_control"),
    (("calculator",), "calculator"),
    (("calculation",), "calculator"),
    (("math",), "calculator"),
    (("arxiv",), "arxiv_search"),
    (("paper",), "semantic_scholar"),
    (("academic",), "semantic_scholar"),
    (("memory",), "search_memory"),
    (("document",), "search_documents"),
    (("code", "execution"), "execute_python_code"),
    (("python",), "execute_python_code"),
    (("launch",), "app_launcher"),
    (("open", "app"), "app_launcher"),
    (("desktop", "app"), "app_launcher"),
    (("application",), "app_launcher"),
    (("volume",), "system_control"),
    (("brightness",), "system_control"),
    (("music",), "browser_automation"),
    (("youtube",), "browser_automation"),
    (("search",), "web_search"),
]

# Results of LLM routing, reused across requests (the registry is rebuilt per request).
_ROUTE_CACHE: dict[str, str] = {}


def _match_alias(capability: str, available: set[str]) -> str | None:
    cap = capability.strip().lower()
    normalized = re.sub(r"[\s\-]+", "_", cap)
    if normalized in available:
        return normalized
    words = re.findall(r"[a-z0-9]+", cap)
    for keywords, tool_name in _CAPABILITY_ALIASES:
        if tool_name in available and all(any(w.startswith(k) for w in words) for k in keywords):
            return tool_name
    return None


class ToolRouter:
    """
    Dynamically routes an abstract capability to a concrete Tool in the Registry.
    Deterministic alias matching first; the LLM is only asked for capabilities it can't place.
    """
    def __init__(self, provider: BaseLLMProvider, registry: ToolRegistry):
        self.provider = provider
        self.registry = registry

    async def resolve_capability(self, capability: str) -> str | None:
        """
        Returns the name of the best matching tool for the given capability.
        """
        available = set(self.registry._tools)

        alias = _match_alias(capability, available)
        if alias:
            logger.info(f"[ToolRouter] Routed capability '{capability}' to '{alias}' (alias)")
            return alias

        cache_key = capability.strip().lower()
        cached = _ROUTE_CACHE.get(cache_key)
        if cached in available:
            return cached

        available_tools = []
        for name, tool in self.registry._tools.items():
            meta = {
                "name": name,
                "description": getattr(tool, "description", ""),
                "reliability": getattr(tool, "estimated_reliability", 1.0)
            }
            available_tools.append(meta)

        prompt = f"""You are a Tool Router. Match the requested Capability to the best available Tool.

Requested Capability: {capability}

Available Tools:
{json.dumps(available_tools, indent=2)}

Return ONLY a JSON object:
{{
  "selected_tool": "tool_name",
  "reason": "Why this tool is best"
}}
"""
        messages = [
            {"role": "system", "content": "You are a fast router. Output ONLY valid JSON."},
            {"role": "user", "content": prompt}
        ]

        try:
            result = await self.provider.chat(messages, intent="structured")
            start = result.find("{")
            end = result.rfind("}") + 1
            if start != -1 and end > start:
                route_json = json.loads(result[start:end])
                selected = route_json.get("selected_tool")
                if selected in available:
                    logger.info(f"[ToolRouter] Routed capability '{capability}' to '{selected}' (LLM)")
                    _ROUTE_CACHE[cache_key] = str(selected)
                    return str(selected)
        except Exception as e:
            logger.warning(f"[ToolRouter] Failed to route capability: {str(e)}")

        # Fallback heuristic: just return the first tool that kinda matches
        cap_lower = capability.lower()
        for name, tool in self.registry._tools.items():
            if name.lower() in cap_lower or cap_lower in name.lower() or cap_lower in tool.description.lower():
                return str(name)

        return None

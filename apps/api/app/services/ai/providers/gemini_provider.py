import json
from collections.abc import AsyncGenerator
from typing import Any

import base64
import logging
import re

import google.genai.types as gt
from google import genai
from google.genai import errors as genai_errors

from app.config import get_settings
from app.services.ai.prompts import PromptBuilder
from app.services.ai.providers.base import BaseLLMProvider
from app.services.ai.providers.exceptions import (
    ProviderAuthenticationError,
    ProviderError,
    ProviderRateLimitError,
    ProviderTransientError,
)
from app.services.ai.providers.metadata import ProviderMetadata

settings = get_settings()
logger = logging.getLogger(__name__)

_RETRY_DELAY_RE = re.compile(r"retryDelay['\"]?\s*:\s*['\"](\d+(?:\.\d+)?)s")
_DATA_URL_RE = re.compile(r"^data:(image/[\w.+-]+);base64,", re.IGNORECASE)


def _classify_error(e: Exception, what: str) -> ProviderError:
    """Only rate limits, timeouts and server errors are worth retrying; 4xx (bad request,
    unknown model, auth) fail over to the next provider immediately."""
    code = e.code if isinstance(e, genai_errors.APIError) else None
    if code == 429:
        # Quota / rate limit: use Google's own retryDelay hint for the cooldown
        delay = _RETRY_DELAY_RE.search(str(e))
        return ProviderRateLimitError(f"{what}: rate limited", retry_after=float(delay.group(1)) if delay else 60.0)
    if code is None or code == 408 or code >= 500:
        return ProviderTransientError(f"{what}: {e}")
    if code in (401, 403):
        return ProviderAuthenticationError(f"{what}: {e}")
    return ProviderError(f"{what}: {e}")


class GeminiProvider(BaseLLMProvider):
    def __init__(self, model_name: str | None = None, provider_name: str = "gemini"):
        self.client = genai.Client(
            api_key=settings.GEMINI_API_KEY,
        )

        self.model = model_name or settings.GEMINI_MODEL
        self.provider_name = provider_name

    @property
    def name(self) -> str:
        return self.provider_name

    async def get_metadata(self) -> ProviderMetadata:
        return ProviderMetadata(
            name=self.name,
            supported_models=[self.model],
            context_window=1000000,
            supports_streaming=True,
            supports_vision=True,
            supports_native_tools=True,
            supports_parallel_tools=True,
            supports_tool_streaming=False,
            estimated_cost_tier=3,
            is_local=False,
        )

    async def check_health(self) -> bool:
        # Health is tracked passively by ProviderRouter from real request failures. The old
        # implementation made a *synchronous*, billable "ping" call that blocked the event loop.
        return True

    def _build_contents(self, messages: list[dict]) -> tuple[list[Any], str | None]:
        """Convert chat messages to Gemini contents. System messages are returned separately so
        they can be sent as a real system_instruction instead of a fake user turn."""
        system_parts: list[str] = []
        raw_contents = []
        for msg in messages:
            if msg.get("role") == "system":
                if msg.get("content"):
                    system_parts.append(str(msg["content"]))
                continue
            role = "model" if msg.get("role") == "assistant" else "user"
            parts = []

            # 1. Text Content
            if msg.get("content"):
                # Tool responses have role="tool". In Gemini, they are part of the user's turn
                if msg.get("role") == "tool":
                    name = msg.get("tool_call_id", "unknown_tool")
                    content_str = msg.get("content", "{}")
                    try:
                        resp_dict = json.loads(content_str)
                    except Exception:
                        resp_dict = {"result": content_str}
                    parts.append(gt.Part.from_function_response(name=name, response=resp_dict))
                else:
                    parts.append(gt.Part.from_text(text=msg["content"]))

            # 2. Image Content
            if msg.get("images"):
                for b64 in msg["images"]:
                    try:
                        mime_match = _DATA_URL_RE.match(b64)
                        mime_type = mime_match.group(1).lower() if mime_match else "image/jpeg"
                        clean_b64 = b64.split(",", 1)[1] if "," in b64 else b64
                        parts.append(gt.Part.from_bytes(data=base64.b64decode(clean_b64), mime_type=mime_type))
                    except Exception as e:
                        logger.error(f"Failed to decode image bytes: {e}")
            # 3. Tool Calls (Assistant requesting a tool)
            if msg.get("tool_calls"):
                for tc in msg["tool_calls"]:
                    func = tc.get("function", {})
                    name = func.get("name")
                    args_str = func.get("arguments", "{}")
                    try:
                        args = json.loads(args_str)
                    except Exception:
                        args = {}
                    if name:
                        parts.append(gt.Part.from_function_call(name=name, args=args))

            if parts:
                raw_contents.append(gt.Content(role=role, parts=parts))

        # Group consecutive same-role messages
        contents: list[gt.Content] = []
        for c in raw_contents:
            if contents and contents[-1].role == c.role:
                if contents[-1].parts is None:
                    contents[-1].parts = []
                if c.parts:
                    contents[-1].parts.extend(c.parts)
            else:
                contents.append(c)

        return contents, ("\n\n".join(system_parts) or None)

    def _convert_tools(self, tools: list[dict] | None) -> list[Any] | None:
        if not tools:
            return None

        func_decls = []
        for t in tools:
            if t.get("type") == "function" and "function" in t:
                func = t["function"]
                name = func.get("name")
                desc = func.get("description", "")
                params = func.get("parameters", {"type": "OBJECT", "properties": {}})
                if name:
                    func_decls.append(gt.FunctionDeclaration(
                        name=name,
                        description=desc,
                        parameters=params
                    ))

        gemini_tools = []
        if func_decls:
            gemini_tools.append(gt.Tool(function_declarations=func_decls))

        return gemini_tools if gemini_tools else None

    def _build_config(self, tools: list[dict] | None, system_instruction: str | None) -> gt.GenerateContentConfig | None:
        gemini_tools = self._convert_tools(tools) or []
        if "lite" not in self.model.lower():
            # Native search grounding (not available on lite models)
            gemini_tools.append(gt.Tool(google_search=gt.GoogleSearch()))
        if not gemini_tools and not system_instruction:
            return None
        return gt.GenerateContentConfig(
            tools=gemini_tools or None,
            system_instruction=system_instruction,
        )

    async def chat(
        self,
        messages: list[dict],
        tools: list[dict] | None = None,
        intent: str = "general",
    ):

        contents, system_instruction = self._build_contents(messages)
        config = self._build_config(tools, system_instruction)

        try:
            response = await self.client.aio.models.generate_content(
                model=self.model,
                contents=contents,
                config=config,
            )
            # Return the raw object if it contains function calls, otherwise return text
            if response.function_calls:
                return response
            return response.text or ""
        except Exception as e:
            raise _classify_error(e, f"Gemini API failure ({self.model})")

    async def generate_title(
        self,
        ai_response: str,
    ) -> str:

        prompt = PromptBuilder.title(
            ai_response,
        )

        response = await self.client.aio.models.generate_content(
            model=self.model,
            contents=prompt,
        )

        return (response.text or "").strip()

    async def stream_chat(
        self,
        messages: list[dict],
        tools: list[dict] | None = None,
        intent: str = "general",
    ) -> AsyncGenerator[Any, None]:
        contents, system_instruction = self._build_contents(messages)
        config = self._build_config(tools, system_instruction)

        # Utilize Google SDK's native async client
        try:
            response = await self.client.aio.models.generate_content_stream(
                model=self.model,
                contents=contents,
                config=config,
            )

            async for chunk in response:
                if chunk.function_calls:
                    yield chunk
                elif chunk.text:
                    yield chunk.text
        except Exception as e:
            raise _classify_error(e, f"Gemini stream failure ({self.model})")

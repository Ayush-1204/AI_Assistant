"""Regression tests for the AI pipeline fixes (intents, stream retries, tool routing, context building)."""
import asyncio
from types import SimpleNamespace

import pytest

from app.services.ai.intent_classifier import IntentClassifier, normalize_intent
from app.services.ai.providers.base import BaseLLMProvider
from app.services.ai.providers.exceptions import ProviderTransientError
from app.services.ai.providers.metadata import ProviderMetadata
from app.services.ai.providers.router import ProviderRouter
from app.services.ai.tools.router import _match_alias


# ----------------------------------------------------------------- intents

def test_normalize_intent():
    assert normalize_intent("SWARM") == "swarm"
    assert normalize_intent("Deep Research") == "deep_research"
    assert normalize_intent("IMAGE_GENERATION") == "image_generation"
    assert normalize_intent(None) == "general"


def test_classifier_keyword_fallback(monkeypatch):
    def broken_router():
        raise RuntimeError("router unavailable")

    monkeypatch.setattr("app.dependencies.get_provider_router", broken_router)
    classify = IntentClassifier().classify

    assert asyncio.run(classify("draw me a cat")) == "image_generation"
    assert asyncio.run(classify("remind me to call mom")) == "task"
    # Substring matches used to misfire on these ("draw" in withdraw, "my" in army)
    assert asyncio.run(classify("how do I withdraw cash")) == "general"
    assert asyncio.run(classify("history of the roman army")) == "general"
    assert asyncio.run(classify("what is this", images=["data:image/png;base64,AAAA"])) == "vision"


@pytest.mark.parametrize("llm_label,prompt,expected", [
    ("IMAGE_GENERATION", "Plot two interfering sine waves with sliders", "general"),
    ("IMAGE_GENERATION", "draw me a cat in a spacesuit", "image_generation"),
    ("ANTIGRAVITY", "plot a sine wave", "general"),
    ("ANTIGRAVITY", "clone this repo and run the tests in a sandbox", "antigravity"),
    ("SWARM", "review my code", "general"),
    ("SEARCH", "who won the match", "search"),
])
def test_heavy_intents_need_an_explicit_cue(monkeypatch, llm_label, prompt, expected):
    class _Router:
        async def chat(self, messages, intent="general"):
            return '{"intent": "%s"}' % llm_label

    monkeypatch.setattr("app.dependencies.get_provider_router", lambda: _Router())
    assert asyncio.run(IntentClassifier().classify(prompt)) == expected


# ------------------------------------------------------- provider routing

class _FakeProvider(BaseLLMProvider):
    def __init__(self, name: str, chunks: list[str], fail_after: int | None = None):
        self._name = name
        self.chunks = chunks
        self.fail_after = fail_after
        self.calls = 0

    @property
    def name(self) -> str:
        return self._name

    async def get_metadata(self) -> ProviderMetadata:
        return ProviderMetadata(
            name=self._name, supported_models=[], context_window=1000, supports_streaming=True,
            supports_vision=False, supports_native_tools=True, supports_parallel_tools=False,
            supports_tool_streaming=False, estimated_cost_tier=0, is_local=False,
        )

    async def check_health(self) -> bool:
        return True

    async def chat(self, messages, tools=None, intent="general"):
        return "".join(self.chunks)

    async def generate_title(self, ai_response: str) -> str:
        return "title"

    async def stream_chat(self, messages, tools=None, intent="general"):
        self.calls += 1
        for i, chunk in enumerate(self.chunks):
            if self.fail_after is not None and i == self.fail_after:
                raise ProviderTransientError("connection reset")
            yield chunk


def _router_with(*providers: _FakeProvider) -> ProviderRouter:
    router = ProviderRouter()
    router.intent_strategy.fallback_chains = {"general": [p.name for p in providers]}
    for p in providers:
        router.register_provider(p)
    return router


async def _collect(router: ProviderRouter) -> list:
    out = []
    async for chunk in router.stream_chat([{"role": "user", "content": "hi"}]):
        out.append(chunk)
    return out


def test_stream_does_not_repeat_text_after_mid_stream_failure(monkeypatch):
    flaky = _FakeProvider("flaky", ["Hello ", "wor", "ld"], fail_after=2)
    backup = _FakeProvider("backup", ["SHOULD NOT APPEAR"])
    router = _router_with(flaky, backup)
    monkeypatch.setattr(router.settings, "retry_backoff", 0)

    received: list = []

    async def run():
        async for chunk in router.stream_chat([{"role": "user", "content": "hi"}]):
            received.append(chunk)

    with pytest.raises(ProviderTransientError):
        asyncio.run(run())
    assert received == ["Hello ", "wor"]
    assert flaky.calls == 1 and backup.calls == 0


def test_stream_falls_over_before_first_chunk(monkeypatch):
    dead = _FakeProvider("dead", ["x"], fail_after=0)
    backup = _FakeProvider("backup", ["ok"])
    router = _router_with(dead, backup)
    monkeypatch.setattr(router.settings, "retry_backoff", 0)

    assert asyncio.run(_collect(router)) == ["ok"]


def test_rate_limited_provider_is_skipped_without_retry_sleeps(monkeypatch):
    from app.services.ai.providers.exceptions import ProviderRateLimitError

    class _QuotaProvider(_FakeProvider):
        async def stream_chat(self, messages, tools=None, intent="general"):
            self.calls += 1
            raise ProviderRateLimitError("429 quota", retry_after=600)
            yield  # pragma: no cover

    limited = _QuotaProvider("limited", [])
    backup = _FakeProvider("backup", ["ok"])
    router = _router_with(limited, backup)

    sleeps = []

    async def fake_sleep(delay, *a, **k):
        sleeps.append(delay)

    monkeypatch.setattr("app.services.ai.providers.router.asyncio.sleep", fake_sleep)

    assert asyncio.run(_collect(router)) == ["ok"]
    assert limited.calls == 1 and sleeps == []  # no retries/backoff on a 429
    # benched for its retry_after window, not just the default health interval
    assert router._health_cache["limited"]["retry_at"] - router._health_cache["limited"]["last_checked"] == pytest.approx(600)


def test_failed_provider_recovers_after_cooldown(monkeypatch):
    router = _router_with(_FakeProvider("p", ["x"]))
    router._mark_unhealthy("p")
    assert asyncio.run(router._is_provider_healthy("p")) is False

    router._health_cache["p"]["retry_at"] -= router.settings.health_check_interval + 1
    assert asyncio.run(router._is_provider_healthy("p")) is True


# ------------------------------------------------------------ tool router

@pytest.mark.parametrize("capability,expected", [
    ("Current News Search", "news_search"),
    ("Local Weather", "get_weather"),
    ("Image Retrieval", "image_search"),
    ("Knowledge Search", "wikipedia"),
    ("Web Search", "web_search"),
    ("Real-time stock price search", "web_search"),
    ("Image Analysis", "vision_analysis"),
    ("Web Scraping", "browser"),
    ("get_weather", "get_weather"),
    ("Sports scores lookup", None),
])
def test_capability_aliases(capability, expected):
    available = {"news_search", "get_weather", "image_search", "wikipedia", "web_search", "vision_analysis", "browser"}
    assert _match_alias(capability, available) == expected


def test_alias_skips_unregistered_tools():
    # Google tools are only registered when OAuth is configured
    assert _match_alias("Send email", {"web_search"}) is None


# ---------------------------------------------------------- context builder

def _msg(id_: int, role: str, content: str, images=None):
    return SimpleNamespace(id=id_, role=role, content=content, images=images)


class _FakeMessages:
    def __init__(self, messages):
        self.messages = messages

    async def list_after(self, conversation_id, after_id=None):
        return [m for m in self.messages if after_id is None or m.id > after_id]


class _FakeMemories:
    async def retrieve_memories(self, user_id):
        return []


def _builder(messages):
    from app.services.ai.context.context_builder import ContextBuilder

    return ContextBuilder(message_service=_FakeMessages(messages), memory_service=_FakeMemories(), retrieval_service=None)


def test_context_only_sends_images_for_current_turn():
    history = [
        _msg(1, "user", "what is in this photo", images=["data:image/png;base64,OLD"]),
        _msg(2, "assistant", "a cat"),
        _msg(3, "user", "and this one?", images=["data:image/png;base64,NEW"]),
    ]
    messages, _ = asyncio.run(_builder(history).build(user_id=1, conversation_id=101, query="and this one?"))

    assert messages[-1]["images"] == ["data:image/png;base64,NEW"]
    assert all("images" not in m for m in messages[1:-1])


def test_context_keeps_newest_tool_results(monkeypatch):
    from app.config import settings

    monkeypatch.setattr(settings, "max_tool_results", 2)
    history = [
        _msg(i, "user", f"Tool execution result for:\n<tool_response>result-{i}</tool_response>\nq{i}")
        for i in range(1, 6)
    ]
    messages, _ = asyncio.run(_builder(history).build(user_id=1, conversation_id=102, query="q5"))
    system = messages[0]["content"]

    assert "result-5" in system and "result-4" in system
    assert "result-1" not in system


def test_summary_runs_in_batches_not_every_turn(monkeypatch):
    from app.config import settings
    from app.services.ai.context import context_builder as cb

    calls = []

    class _Router:
        async def chat(self, messages, intent="general"):
            calls.append(messages)
            return f"summary #{len(calls)}"

    monkeypatch.setattr("app.dependencies.get_provider_router", lambda: _Router())
    monkeypatch.setattr(settings, "max_history_messages", 4)
    cb._SUMMARY_CACHE.pop(103, None)

    history = [_msg(i, "user" if i % 2 else "assistant", f"turn {i}") for i in range(1, 8)]
    builder = _builder(history)

    asyncio.run(builder.build(user_id=1, conversation_id=103, query="q"))
    assert len(calls) == 1  # 7 messages > window of 4: first summary
    assert cb._SUMMARY_CACHE[103] == (3, "summary #1")

    # A few more turns stay below window + batch, so no new summarization call
    for i in range(8, 12):
        history.append(_msg(i, "user", f"turn {i}"))
        messages, _ = asyncio.run(builder.build(user_id=1, conversation_id=103, query="q"))
    assert len(calls) == 1
    assert "summary #1" in messages[0]["content"]

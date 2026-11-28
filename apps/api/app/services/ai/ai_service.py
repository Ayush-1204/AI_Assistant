import asyncio
import json
import logging
import re
import time
import typing

from app.core.background import spawn
from app.db.session import AsyncSessionLocal
from app.schemas.chat import Citation
from app.schemas.message import MessageCreate, MessageRole
from app.services.ai.context.context_builder import ContextBuilder
from app.services.ai.intent_classifier import SPECIAL_INTENTS, IntentClassifier, normalize_intent
from app.services.ai.memory.memory_service import MemoryService
from app.services.ai.planner.agents.deep_research import DeepResearchAgent
from app.services.ai.planner.executor import AgentExecutor
from app.services.ai.planner.planner import Planner
from app.services.ai.providers.base import BaseLLMProvider
from app.services.ai.providers.router import ProviderRouter
from app.services.ai.tools.orchestrator import ToolOrchestrator
from app.services.ai.news_briefing import build_briefing, is_general_news_request
from app.services.ai.widget_intent import WidgetHint, detect_widget
from app.services.geo import reverse_geocode
from app.services.conversation_service import ConversationService
from app.services.message_service import MessageService

logger = logging.getLogger(__name__)

_INLINE_IMAGE_RE = re.compile(r"!\[attachment\]\(data:image\/[^;]+;base64,[^\)]+\)")
_IMAGE_PROMPT_PREFIXES = ["generate an image of", "create a picture of", "draw me a", "picture of", "draw", "edit the attached image", "edit this image"]


def _resolve_widget_hint(prompt: str, intent: str, images: list[str] | None) -> tuple[str, WidgetHint | None]:
    """Decides whether this turn is answered with an interactive widget (see widget_intent.py).

    "draw a sine wave" / "plot this data" / "how to draw a cat" is a widget, not an image or a
    sandbox run, so those two intents give way to a chart/plot/network/steps hint. Other special pipelines (vision, research, swarm) keep
    the turn and get no hint."""
    if images:
        return intent, None
    hint = detect_widget(prompt)
    if hint is None:
        return intent, None
    if intent in ("image_generation", "antigravity") and hint.type in ("chart", "function_plot", "network", "steps"):
        # "how to draw a cat" is a guide; "draw me a cat" (no hint) still generates an image.
        return "general", hint
    if intent in SPECIAL_INTENTS:
        return intent, None
    # Widget answers are content generation: use the general model chain even if the classifier
    # filed the turn under task/calendar/memory/search (it called "how to make a pizza" a task).
    return "general", hint


async def _news_briefing(
    prompt: str, intent: str, widget_hint: WidgetHint | None, context: dict, lat: float | None, lon: float | None
) -> tuple[dict | None, str]:
    """For a general "what's the news" turn: a fixed, location-aware multi-topic search plan and the
    prompt with the briefing layout instruction. Otherwise (None, prompt). Also puts the user's place
    into the tool context so news_search picks regional publishers."""
    place = await reverse_geocode(lat, lon)
    if place and place.display:
        context["location"] = place.display
    if widget_hint or intent in SPECIAL_INTENTS or not is_general_news_request(prompt):
        return None, prompt
    plan, instruction = build_briefing(place)
    logger.info(f"[News] Briefing for '{place.display if place else 'unknown location'}' with {len(plan['tasks'])} searches")
    return plan, prompt + instruction


def _skip_tools(hint: WidgetHint | None) -> bool:
    """A widget built from the model's own knowledge needs no upfront plan or web search."""
    return bool(hint and not hint.needs_live_data)


def _append_turn_instruction(messages: list[dict], instruction: str) -> None:
    """Adds a one-turn formatting instruction to the current user message (not stored in history)."""
    if messages and messages[-1].get("role") == "user":
        messages[-1] = {**messages[-1], "content": f"{messages[-1].get('content', '')}{instruction}"}
    elif messages and messages[0].get("role") == "system":
        messages[0]["content"] += instruction


def _image_generation_prompt(prompt: str) -> str:
    """Strip the "draw me a ..." style command words so only the subject is sent to the image model."""
    clean_prompt = prompt.lower()
    for prefix in _IMAGE_PROMPT_PREFIXES:
        if prefix in clean_prompt:
            clean_prompt = clean_prompt.split(prefix, 1)[-1].strip()
            break
    if clean_prompt.startswith("a "):
        clean_prompt = clean_prompt[2:]
    return clean_prompt or prompt


async def _extract_memories_in_background(user_id: int, message: str) -> None:
    """Memory extraction makes an LLM call; run it off the request path with its own DB session."""
    from app.dependencies import get_provider_router
    from app.repositories.memory_repository import MemoryRepository
    from app.services.ai.memory.memory_extractor import MemoryExtractor

    async with AsyncSessionLocal() as db:
        service = MemoryService(MemoryRepository(db), MemoryExtractor(get_provider_router()))
        await service.process_message(user_id=user_id, message=message)


class AIService:

    def __init__(
        self,
        provider: BaseLLMProvider,
        message_service: MessageService,
        conversation_service: ConversationService,
        context_builder: ContextBuilder,
        memory_service: MemoryService,
        tool_orchestrator: ToolOrchestrator,
    ):
        self.provider = provider
        self.message_service = message_service
        self.conversation_service = conversation_service
        self.context_builder = context_builder
        self.memory_service = memory_service
        self.tool_orchestrator = tool_orchestrator

    @property
    def _router(self) -> ProviderRouter:
        return typing.cast(ProviderRouter, self.provider)

    async def _get_strategy(self):
        metadata = await self.provider.get_metadata()
        if metadata.supports_native_tools:
            from app.services.ai.tools.strategies import NativeFunctionStrategy
            return NativeFunctionStrategy(self.tool_orchestrator.registry)
        else:
            from app.services.ai.tools.strategies import XmlFunctionStrategy
            return XmlFunctionStrategy(self.tool_orchestrator.registry)

    async def _prepare_turn(
        self,
        *,
        user_id: int,
        conversation_id: int,
        prompt: str,
        stored_prompt: str,
        images: list[str] | None,
        intent: str,
        is_regenerate: bool,
        location_lat: float | None,
        location_lon: float | None,
        user_name: str | None,
    ):
        """Shared setup for chat() and stream_chat(): persist the user turn, then build context and
        classify intent concurrently (the classifier does not touch the DB session)."""
        await self.conversation_service.get_by_id(conversation_id, user_id)
        if is_regenerate:
            await self.message_service.delete_last_n_messages(conversation_id, count=2)

        await self.message_service.create(conversation_id, MessageCreate(role=MessageRole.USER, content=stored_prompt, images=images))
        spawn(_extract_memories_in_background(user_id, stored_prompt), name="memory-extraction")

        intent = normalize_intent(intent)
        build_context = self.context_builder.build(
            user_id=user_id, conversation_id=conversation_id, query=prompt,
            location_lat=location_lat, location_lon=location_lon, user_name=user_name,
        )
        if intent == "general":
            (messages, citations), intent = await asyncio.gather(
                build_context, IntentClassifier().classify(prompt, images=images)
            )
            logger.info(f"[AIService] Analyzed intent: '{intent}'")
        else:
            messages, citations = await build_context

        intent, widget_hint = _resolve_widget_hint(prompt, intent, images)
        if widget_hint:
            _append_turn_instruction(messages, widget_hint.instruction)
        logger.info(
            f"[Widgets] hint={widget_hint.type if widget_hint else None} "
            f"skip_tools={_skip_tools(widget_hint)} intent={intent}"
        )

        strategy = await self._get_strategy()
        tool_extension = strategy.get_system_prompt_extension()
        if tool_extension and messages and messages[0].get("role") == "system":
            messages[0]["content"] += tool_extension

        return messages, citations, strategy, strategy.get_tools_for_provider(), intent, widget_hint

    def _metadata(self, intent: str, citations: list[Citation], start_time: float) -> dict:
        return {
            "model_used": f"Provider Router ({intent.upper()})",
            "retrieval_chunks": len(citations),
            "latency_ms": round((time.perf_counter() - start_time) * 1000.0, 2),
            "memories": getattr(self.context_builder, "last_metadata", {}).get("memories_list", []),
        }

    async def chat(
        self,
        user_id: int,
        conversation_id: int,
        prompt: str,
        location_lat: float | None = None,
        location_lon: float | None = None,
        is_regenerate: bool = False,
        images: list[str] | None = None,
        intent: str = "general",
        user_name: str | None = None,
    ) -> tuple[str, list[Citation], dict]:

        start_time = time.perf_counter()
        logger.info(f"[AIService] Non-streaming chat query received: '{prompt[:200]}'")

        messages, citations, strategy, tools_payload, intent, widget_hint = await self._prepare_turn(
            user_id=user_id, conversation_id=conversation_id, prompt=prompt,
            stored_prompt=_INLINE_IMAGE_RE.sub("[Attached Image]", prompt), images=images,
            intent=intent, is_regenerate=is_regenerate,
            location_lat=location_lat, location_lon=location_lon, user_name=user_name,
        )
        context = {"user_id": user_id, "conversation_id": conversation_id, "images": images, "lat": location_lat, "lon": location_lon}

        logger.info(f"[AIService] Dispatching execution loop with intent: '{intent}'")
        if intent == "vision" and images:
            # Inject live image data specifically for the vision path
            if messages and messages[-1].get("role") == "user":
                messages[-1]["images"] = images
            final_response = await self._router.chat(messages, intent="vision")
        elif intent == "deep_research":
            final_response = await DeepResearchAgent(self._router).run(prompt, context_messages=messages)
        elif intent == "swarm":
            from app.services.ai.planner.agents.swarm.agents import router_agent
            from app.services.ai.planner.agents.swarm.swarm import SwarmOrchestrator
            final_response = await SwarmOrchestrator(self._router).run(router_agent, messages)
        elif intent == "antigravity":
            from app.services.ai.planner.agents.antigravity import AntigravityAgent
            final_response = await AntigravityAgent().run(prompt, images=images, context_messages=messages)
        elif intent == "image_generation":
            from app.services.ai.tools.image_generation import handle_image_generation
            from app.services.storage_service import StorageService
            result = await handle_image_generation(_image_generation_prompt(prompt), user_id, StorageService())
            final_response = json.dumps([result], indent=2)
        else:
            planner = Planner(self.provider, strategy, intent=intent)
            executor = AgentExecutor(planner, self.tool_orchestrator, strategy, intent=intent)
            news_plan, query = await _news_briefing(prompt, intent, widget_hint, context, location_lat, location_lon)
            final_response = await executor.run(
                query, context, messages, tools_payload,
                skip_tools=_skip_tools(widget_hint), plan_override=news_plan,
            )

        await self.message_service.create(conversation_id, MessageCreate(role=MessageRole.ASSISTANT, content=final_response))
        return final_response, citations, self._metadata(intent, citations, start_time)


    async def stream_chat(
        self,
        user_id: int,
        conversation_id: int,
        prompt: str,
        location_lat: float | None = None,
        location_lon: float | None = None,
        is_regenerate: bool = False,
        images: list[str] | None = None,
        intent: str = "general",
        user_name: str | None = None,
        fastapi_request: typing.Any | None = None,
    ) -> typing.AsyncGenerator[str, None]:

        start_time = time.perf_counter()
        logger.info(f"[AIService] Streaming chat query received: '{prompt[:200]}'")

        # The raw prompt (with inline base64 images) is stored on purpose: the client renders
        # attached images on reload from the message content, not from the images column.
        messages, citations, strategy, tools_payload, intent, widget_hint = await self._prepare_turn(
            user_id=user_id, conversation_id=conversation_id, prompt=prompt,
            stored_prompt=prompt, images=images,
            intent=intent, is_regenerate=is_regenerate,
            location_lat=location_lat, location_lon=location_lon, user_name=user_name,
        )

        yield f"data: {json.dumps({'type': 'citations', 'citations': [c.model_dump() for c in citations]})}\n\n"

        context = {"user_id": user_id, "conversation_id": conversation_id, "lat": location_lat, "lon": location_lon}

        logger.info(f"[AIService] Dispatching streaming execution loop with intent: '{intent}'")
        final_response = ""

        try:
            if intent == "vision" and images:
                # Inject live image data specifically for the vision path
                if messages and messages[-1].get("role") == "user":
                    messages[-1]["images"] = images

                yield f"data: {json.dumps({'type': 'tool', 'name': 'Analyzing Image...'})}\n\n"
                async for chunk in self._router.stream_chat(messages, intent="vision"):
                    if isinstance(chunk, str):
                        yield f"data: {json.dumps({'type': 'content', 'delta': chunk})}\n\n"
                        final_response += chunk
                yield f"data: {json.dumps({'type': 'tool', 'name': 'Image Analysis completed.'})}\n\n"
            elif intent == "deep_research":
                yield f"data: {json.dumps({'type': 'tool', 'name': 'Initiating Multi-Hop Tavily Research...'})}\n\n"
                final_response = await DeepResearchAgent(self._router).run(prompt, context_messages=messages)
                yield f"data: {json.dumps({'type': 'content', 'delta': final_response})}\n\n"
                yield f"data: {json.dumps({'type': 'tool', 'name': 'Research completed.'})}\n\n"
            elif intent == "swarm":
                from app.services.ai.planner.agents.swarm.agents import router_agent
                from app.services.ai.planner.agents.swarm.swarm import SwarmOrchestrator

                yield f"data: {json.dumps({'type': 'tool', 'name': 'Spinning up Multi-Agent Swarm (Router, Coder, Reviewer)'})}\n\n"
                final_response = await SwarmOrchestrator(self._router).run(router_agent, messages)
                yield f"data: {json.dumps({'type': 'content', 'delta': final_response})}\n\n"
                yield f"data: {json.dumps({'type': 'tool', 'name': 'Swarm execution converged successfully.'})}\n\n"
            elif intent == "antigravity":
                from app.services.ai.planner.agents.antigravity import AntigravityAgent
                async for chunk in AntigravityAgent().stream_run(prompt, images=images, context_messages=messages):
                    if chunk.startswith("data: ") and '"delta"' in chunk:
                        try:
                            final_response += json.loads(chunk[6:])['delta']
                        except (ValueError, KeyError):
                            pass
                    yield chunk
            elif intent == "image_generation":
                from app.services.ai.tools.image_generation import handle_image_generation
                from app.services.storage_service import StorageService

                yield f"data: {json.dumps({'type': 'tool', 'name': 'Generating image with Pollinations.ai...'})}\n\n"
                result = await handle_image_generation(_image_generation_prompt(prompt), user_id, StorageService())
                final_response = json.dumps(result)
                yield f"data: {json.dumps({'type': 'presentation_node', 'node': result})}\n\n"
                yield f"data: {json.dumps({'type': 'tool', 'name': 'Image generated successfully.'})}\n\n"
            else:
                planner = Planner(self.provider, strategy, intent=intent)
                executor = AgentExecutor(planner, self.tool_orchestrator, strategy, intent=intent)
                news_plan, query = await _news_briefing(prompt, intent, widget_hint, context, location_lat, location_lon)
                if news_plan:
                    yield f"data: {json.dumps({'type': 'tool', 'name': 'Gathering local, national & world headlines...'})}\n\n"

                async for chunk in executor.stream_run(
                    query, context, messages, tools_payload,
                    fastapi_request=fastapi_request, skip_tools=_skip_tools(widget_hint),
                    plan_override=news_plan,
                ):
                    if fastapi_request and await fastapi_request.is_disconnected():
                        raise asyncio.CancelledError("Client disconnected")

                    if chunk.startswith("data: "):
                        try:
                            data_payload = json.loads(chunk[6:])
                            if data_payload.get("type") == "content":
                                final_response += data_payload.get("delta", "")
                            elif data_payload.get("type") == "presentation_node":
                                # Accumulate JSON lines as the final text
                                final_response += json.dumps(data_payload["node"]) + "\n"
                        except ValueError:
                            pass
                    yield chunk

        except asyncio.CancelledError:
            logger.warning("[AIService] Client aborted stream manually. Synchronizing partial response to memory.")

        except Exception as e:
            # Any pipeline failure used to drop the connection mid-stream (no message, no [DONE]).
            # Tell the user what happened instead; the finally block still persists and closes.
            logger.exception(f"[AIService] Streaming pipeline failed for intent '{intent}'")
            notice = (
                "\n\nSorry, something went wrong while answering this. "
                f"({type(e).__name__}: {str(e)[:160]}) Please try again."
            )
            final_response += notice
            yield f"data: {json.dumps({'type': 'content', 'delta': notice})}\n\n"

        finally:
            if final_response:
                try:
                    async with AsyncSessionLocal() as fresh_db:
                        from app.repositories import ConversationRepository, MessageRepository
                        fresh_msg_svc = MessageService(
                            message_repository=MessageRepository(fresh_db),
                            conversation_repository=ConversationRepository(fresh_db)
                        )
                        await fresh_msg_svc.create(conversation_id, MessageCreate(role=MessageRole.ASSISTANT, content=final_response))
                except Exception as e:
                    logger.error(f"[AIService] Failed to save assistant message during teardown: {e}")

            metadata_dump = {"type": "metadata", **self._metadata(intent, citations, start_time)}
            try:
                yield f"data: {json.dumps(metadata_dump)}\n\n"
                yield "data: [DONE]\n\n"
            except asyncio.CancelledError:
                pass

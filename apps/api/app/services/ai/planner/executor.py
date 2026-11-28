import asyncio
import json
import logging
import uuid
import typing
from collections.abc import AsyncGenerator
from datetime import datetime

from app.config import settings
from app.schemas.ai_pipeline import CuratedContext, ExecutionTrace, NormalizedToolResult, ValidationReport
from app.schemas.tool import ToolRequest, ToolResponse
from app.services.ai.planner.editor import EditorStage
from app.services.ai.planner.evaluator import EvaluatorStage
from app.services.ai.planner.planner import Planner
from app.services.ai.planner.presentation_planner import PresentationPlanner
from app.services.ai.planner.upfront_planner import UpfrontPlanner
from app.services.ai.planner.validator import ValidatorStage
from app.services.ai.tools.orchestrator import ToolOrchestrator
from app.services.ai.tools.router import ToolRouter
from app.services.ai.tools.strategies import ToolInvocationStrategy

logger = logging.getLogger(__name__)

# Used instead of an LLM-generated plan when the turn is known to need no tools (widget turns).
_NO_TOOLS_PLAN: dict[str, typing.Any] = {"tools_needed": False, "output_structure": "direct_answer", "tasks": []}

class AgentExecutor:
    """
    Phase 3 Adaptive Graph Executor:
    Replaces the static DAG with an adaptive pipeline supporting:
    - Capability-Based Routing
    - Partial Replanning
    - Execution Tracing
    - Final Quality Evaluation
    """
    def __init__(
        self,
        planner: Planner,
        orchestrator: ToolOrchestrator,
        strategy: ToolInvocationStrategy,
        intent: str = "general",
    ):
        self.planner = planner
        self.orchestrator = orchestrator
        self.strategy = strategy
        self.intent = intent
        self.upfront = UpfrontPlanner(self.planner.provider)
        self.validator = ValidatorStage(self.planner.provider)
        self.editor = EditorStage(self.planner.provider)
        self.evaluator = EvaluatorStage(self.planner.provider)
        self.tool_router = ToolRouter(self.planner.provider, self.orchestrator.registry)
        self.presentation_planner = PresentationPlanner(self.planner.provider)

    async def execute_task_graph(self, tasks: list[dict], context: dict, trace: ExecutionTrace, progress_callback=None) -> list[NormalizedToolResult]:
        """
        Executes a list of DAG tasks using capability routing.
        """
        results = []

        async def run_task(task_def: dict) -> NormalizedToolResult:
            trace.tasks_executed += 1
            capability = str(task_def.get("capability") or "")

            # Step 1: Capability Routing
            tool_name = await self.tool_router.resolve_capability(capability) if capability else None
            if not tool_name:
                trace.tasks_failed += 1
                return NormalizedToolResult(
                    tool_name=capability or "Unknown",
                    source="Router",
                    confidence=0.0,
                    rawData=f"Failed to find tool for capability: {capability}"
                )

            req = ToolRequest(
                id=task_def.get("id"),
                name=tool_name,
                arguments=task_def.get("tool_arguments", {})
            )

            if progress_callback:
                await progress_callback(f"Executing {tool_name}...")

            # Step 2: Execution
            resp = await self.orchestrator.execute_tool(req, context)
            if resp.normalized_result:
                return resp.normalized_result
            else:
                trace.tasks_failed += 1
                return NormalizedToolResult(
                    tool_name=req.name,
                    source=req.name,
                    confidence=0.0,
                    rawData="Failed to normalize result."
                )

        tasks_to_run = [t for t in tasks if not t.get("dependencies")]
        if tasks_to_run:
            coroutines = [run_task(t) for t in tasks_to_run]
            batch_results = await asyncio.gather(*coroutines, return_exceptions=True)
            for res in batch_results:
                if isinstance(res, NormalizedToolResult):
                    results.append(res)
                elif isinstance(res, Exception):
                    trace.tasks_failed += 1
                    logger.error(f"Task failed with exception: {res}")
                    results.append(NormalizedToolResult(
                        tool_name="Unknown",
                        source="Executor",
                        confidence=0.0,
                        rawData=f"Fatal exception during task execution: {str(res)}"
                    ))

        return results

    async def _validate_and_replan(self, query: str, plan: dict, raw_results: list[NormalizedToolResult], context: dict, trace: ExecutionTrace, progress_callback=None) -> list[NormalizedToolResult]:
        """Validate every tool result concurrently, then replan the rejected branches concurrently."""
        plan_tasks = plan.get("tasks", [])
        reports = await asyncio.gather(*(self.validator.validate(query, r) for r in raw_results))

        valid_results = [r for r, report in zip(raw_results, reports) if report.is_trustworthy]
        rejected = [(i, r, report) for i, (r, report) in enumerate(zip(raw_results, reports)) if not report.is_trustworthy]
        if not rejected:
            return valid_results

        async def _recover(i: int, r: NormalizedToolResult, report: ValidationReport) -> list[NormalizedToolResult]:
            logger.warning(f"Task result rejected by validator: {r.tool_name}. Reason: {report.reason}")
            trace.tasks_failed += 1
            if progress_callback:
                await progress_callback(f"Replanning {r.tool_name}...")
            original_task = plan_tasks[i] if i < len(plan_tasks) else {}
            replan_task = await self.upfront.replan_branch(query, original_task, report.reason)
            if not replan_task:
                return []
            trace.replans_triggered += 1
            logger.info(f"Executing replanned task: {replan_task.get('name')}")
            replan_results = await self.execute_task_graph([replan_task], context, trace, progress_callback)
            replan_reports = await asyncio.gather(*(self.validator.validate(query, rr) for rr in replan_results))
            return [rr for rr, rep in zip(replan_results, replan_reports) if rep.is_trustworthy]

        for recovered in await asyncio.gather(*(_recover(i, r, rep) for i, r, rep in rejected)):
            valid_results.extend(recovered)
        return valid_results

    async def run(self, query: str, context: dict, messages: list[dict], tools_payload: list[dict], skip_tools: bool = False, plan_override: dict | None = None) -> str:
        trace = ExecutionTrace(id=str(uuid.uuid4()))

        # Step 1: Upfront Planning (skipped for widget turns that need no external data, and
        # replaced by a fixed plan for deterministic pipelines such as the news briefing)
        plan = plan_override or (_NO_TOOLS_PLAN if skip_tools else await self.upfront.generate_plan(query, context_messages=messages))
        if not plan or not plan.get("tools_needed", False):
            res, _, _, text = await self.planner.plan_step(messages, tools_payload)
            empty_context = CuratedContext(summary=text, missing_information=[])
            layout = await self.presentation_planner.plan_layout(query, empty_context, context_messages=messages)
            nodes = await self.presentation_planner.generate_content(query, layout, empty_context, context_messages=messages)
            final_presentation_json = json.dumps(nodes, indent=2)

            trace.end_time = datetime.now()
            logger.info(f"[Trace] {trace.model_dump_json()}")
            return final_presentation_json

        # Step 2: Parallel Tool Execution (DAG)
        raw_results = await self.execute_task_graph(plan.get("tasks", []), context, trace)

        # Step 3: Validation & Adaptive Replanning
        valid_results = await self._validate_and_replan(query, plan, raw_results, context, trace)

        # Step 4: Editor Layer
        curated_context = await self.editor.curate(query, valid_results)

        structure = plan.get("output_structure") if plan else None

        # Step 5: Presentation Planning (Decide UI First)
        layout = await self.presentation_planner.plan_layout(query, curated_context, context_messages=messages, structure=structure)

        # Step 6: Content Generation (Fill in the UI)
        presentation_nodes = await self.presentation_planner.generate_content(query, layout, curated_context, context_messages=messages)
        final_presentation_json = json.dumps(presentation_nodes, indent=2)

        # Step 7: Final Quality Evaluation
        passed = True
        if settings.ENABLE_FINAL_EVALUATOR:
            passed = await self.evaluator.evaluate(final_presentation_json, curated_context)
        trace.final_quality_score = 1.0 if passed else 0.0

        if not passed:
            logger.warning("[Executor] Final response failed quality check. Triggering rewrite.")
            # Simple rewrite logic: Re-generate content using the same layout
            presentation_nodes = await self.presentation_planner.generate_content(
                query + " (Ensure you STRICTLY follow the Curated Context)",
                layout,
                curated_context,
                context_messages=messages
            )
            final_presentation_json = json.dumps(presentation_nodes, indent=2)

        trace.end_time = datetime.now()
        logger.info(f"[Trace] {trace.model_dump_json()}")
        return final_presentation_json

    async def stream_run(self, query: str, context: dict, messages: list[dict], tools_payload: list[dict], fastapi_request: typing.Any | None = None, skip_tools: bool = False, plan_override: dict | None = None) -> AsyncGenerator[str, None]:
        trace = ExecutionTrace(id=str(uuid.uuid4()))
        if skip_tools:
            logger.info("[Executor] Widget turn without external data: skipping the upfront planner.")
        if plan_override:
            logger.info(f"[Executor] Using a fixed plan with {len(plan_override.get('tasks', []))} tasks.")
        plan = plan_override or (_NO_TOOLS_PLAN if skip_tools else await self.upfront.generate_plan(query, context_messages=messages))
        if not plan or not plan.get("tools_needed", False):
            # No tools needed, stream raw conversational text directly using the fast model
            import typing
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.planner.provider)

            modified_messages = list(messages)
            structure = plan.get("output_structure") if plan else None
            if structure == "comparison" and modified_messages and modified_messages[-1]["role"] == "user":
                modified_messages[-1] = modified_messages[-1].copy()
                modified_messages[-1]["content"] = str(modified_messages[-1].get("content", "")) + "\n\n(Please format your comparison using a detailed Markdown Table.)"
            elif structure == "step_by_step_guide" and modified_messages and modified_messages[-1]["role"] == "user":
                modified_messages[-1] = modified_messages[-1].copy()
                modified_messages[-1]["content"] = str(modified_messages[-1].get("content", "")) + "\n\n(Please format your response as a clear, numbered step-by-step guide.)"

            async for chunk in router_inst.stream_chat(modified_messages, tools=None, intent=self.intent):
                if fastapi_request and await fastapi_request.is_disconnected():
                    raise asyncio.CancelledError("Client disconnected")
                if isinstance(chunk, str):
                    payload = json.dumps({"type": "content", "delta": chunk})
                    yield f"data: {payload}\n\n"

            trace.end_time = datetime.now()
            logger.info(f"[Trace] Raw text stream completed. {trace.model_dump_json()}")
            return

        import typing
        queue: asyncio.Queue[typing.Any] = asyncio.Queue()
        async def put_progress(msg: str):
            await queue.put({"type": "tool", "name": msg})

        async def _run_dag_and_curate():
            try:
                raw_results = await self.execute_task_graph(plan.get("tasks", []), context, trace, put_progress)

                if plan.get("skip_validation"):
                    # Fixed plans over pre-filtered sources (the news briefing: trusted publishers,
                    # last 24 h) skip one LLM relevance check per result.
                    valid_results = [r for r in raw_results if r.confidence >= 0.5]
                else:
                    valid_results = await self._validate_and_replan(query, plan, raw_results, context, trace, put_progress)

                await put_progress("Curating results...")
                cc = await self.editor.curate(query, valid_results)
                await queue.put({"type": "done", "curated_context": cc})
            except asyncio.CancelledError:
                pass
            except Exception as e:
                logger.error(f"[Executor] DAG task failed: {str(e)}")
                await queue.put({"type": "error", "error": str(e)})

        dag_task = asyncio.create_task(_run_dag_and_curate())

        curated_context = typing.cast(CuratedContext, None)
        while True:
            if fastapi_request and await fastapi_request.is_disconnected():
                dag_task.cancel()
                raise asyncio.CancelledError("Client disconnected")

            try:
                msg = typing.cast(dict, await asyncio.wait_for(queue.get(), timeout=1.0))
                if msg.get("type") == "done":
                    curated_context = msg.get("curated_context")
                    break
                elif msg.get("type") == "error":
                    dag_task.cancel()
                    raise Exception(msg.get("error"))
                else:
                    yield f"data: {json.dumps(msg)}\n\n"
            except asyncio.TimeoutError:
                yield f"data: {json.dumps({'type': 'ping'})}\n\n"
            except asyncio.CancelledError:
                dag_task.cancel()
                raise

        assert curated_context is not None
        structure = plan.get("output_structure") if plan else None

        # Stream Mode: Decide UI, then Generate Content progressively
        layout = await self.presentation_planner.plan_layout(query, curated_context, context_messages=messages, structure=structure)

        # Stream out the Presentation Nodes as they are completed
        seen_stories: set[str] = set()
        async for event in self.presentation_planner.generate_content_stream(query, layout, curated_context, context_messages=messages):
            if fastapi_request and await fastapi_request.is_disconnected():
                raise asyncio.CancelledError("Client disconnected")

            if "event_type" in event:
                event["type"] = event.pop("event_type")

            # The same article can come back from two searches (e.g. "India sports" and "World");
            # show each story once.
            node = event.get("node") if event.get("type") == "presentation_node" else None
            if isinstance(node, dict) and node.get("type") == "NewsCard":
                key = str(node.get("url") or node.get("title") or "").strip().lower()
                if key and key in seen_stories:
                    continue
                seen_stories.add(key)

            payload = json.dumps(event)
            yield f"data: {payload}\n\n"

        # No final evaluator here: the content has already been streamed to the user, so a grade
        # could not change anything and only delayed the end of the stream.
        trace.end_time = datetime.now()
        logger.info(f"[Trace] Streaming completed. {trace.model_dump_json()}")

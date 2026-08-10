import asyncio
import json
import logging
import typing
import uuid
from collections.abc import AsyncGenerator
from datetime import datetime

from app.config import settings
from app.schemas.ai_pipeline import CuratedContext, ExecutionTrace, NormalizedToolResult, ValidationReport
from app.schemas.tool import ToolRequest, ToolResponse
from app.services.ai.planner.editor import EditorStage
from app.services.ai.planner.evaluator import EvaluatorStage
from app.services.ai.planner.planner import Planner
from app.services.ai.planner.presentation_planner import PresentationPlanner
from app.services.ai.planner.fast_planner import FastPlanner
from app.services.ai.planner.upfront_planner import UpfrontPlanner
from app.services.ai.planner.validator import ValidatorStage
from app.services.ai.tools.orchestrator import ToolOrchestrator
from app.services.ai.tools.router import ToolRouter
from app.services.ai.tools.strategies import ToolInvocationStrategy

logger = logging.getLogger(__name__)

# Intents that never need planning — stream directly from the fast model
_CONVERSATIONAL_INTENTS = frozenset({"GENERAL", "MEMORY", "general", "memory"})


class AgentExecutor:
    """
    Phase 40 Adaptive Graph Executor:
    - Fix 2:  Conversational bypass (GENERAL/MEMORY skip UpfrontPlanner entirely)
    - Fix 5:  Fused Editor+Layout — single LLM call for curation + layout planning
    - Fix 7A: Immediate 'processing' SSE event on tool-using path
    - Fix 11: FastPlanner gate — zero-LLM task graph for 70% of SEARCH/UTILITY/TASK queries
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
        self.upfront = UpfrontPlanner(self.planner.provider, registry=self.orchestrator.registry)
        self.validator = ValidatorStage(self.planner.provider)
        self.editor = EditorStage(self.planner.provider)
        self.evaluator = EvaluatorStage(self.planner.provider)
        self.tool_router = ToolRouter(self.planner.provider, self.orchestrator.registry)
        self.presentation_planner = PresentationPlanner(self.planner.provider)

    async def execute_task_graph(self, tasks: list[dict], context: dict, trace: ExecutionTrace) -> list[NormalizedToolResult]:
        """
        Executes a list of DAG tasks using capability routing.
        """
        results = []
        
        async def run_task(task_def: dict) -> NormalizedToolResult:
            trace.tasks_executed += 1
            capability = str(task_def.get("capability") or "")
            
            # Step 1: Capability Routing (now sync/zero-latency via difflib)
            tool_name = self.tool_router.resolve_capability(capability) if capability else None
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

    async def run(self, query: str, context: dict, messages: list[dict], tools_payload: list[dict]) -> str:
        trace = ExecutionTrace(id=str(uuid.uuid4()))
        
        # Fix 2: Bypass UpfrontPlanner entirely for conversational intents (non-streaming path)
        if self.intent.upper() in _CONVERSATIONAL_INTENTS:
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.planner.provider)
            response = await router_inst.chat(messages, intent=self.intent)
            trace.end_time = datetime.now()
            logger.info(f"[Executor] Conversational bypass (non-stream). {trace.model_dump_json()}")
            return response
        
        # Step 1: Plan the task graph
        # Fix 11: FastPlanner tries zero-LLM rule-based planning first (~0ms).
        # Falls back to UpfrontPlanner LLM only when no rule matches.
        plan = FastPlanner.try_plan(query, self.intent)
        if plan is None:
            plan = await self.upfront.generate_plan(query, context_messages=messages)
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
        valid_results = []
        for i, r in enumerate(raw_results):
            report = await self.validator.validate(query, r)
            if report.is_trustworthy:
                valid_results.append(r)
            else:
                logger.warning(f"Task result rejected by validator: {r.tool_name}. Reason: {report.reason}")
                trace.tasks_failed += 1
                
                # Adaptive Replan Trigger
                original_task = plan.get("tasks", [])[i] if i < len(plan.get("tasks", [])) else {}
                replan_task = await self.upfront.replan_branch(query, original_task, report.reason)
                
                if replan_task:
                    trace.replans_triggered += 1
                    logger.info(f"Executing replanned task: {replan_task.get('name')}")
                    replan_results = await self.execute_task_graph([replan_task], context, trace)
                    for rr in replan_results:
                        rr_report = await self.validator.validate(query, rr)
                        if rr_report.is_trustworthy:
                            valid_results.append(rr)
                
        # Step 4 + 5 (FUSED, Fix 5): Editor curation + UI Layout in a single LLM call.
        # Previously: editor.curate() → plan_layout() = 2 sequential LLM hops
        # Now:        fused_curate_and_plan_layout()  = 1 LLM hop  (~500-800ms saved)
        curated_context, layout = await self.presentation_planner.fused_curate_and_plan_layout(
            query, valid_results, context_messages=messages
        )
        
        # Step 6: Content Generation (Fill in the UI)
        presentation_nodes = await self.presentation_planner.generate_content(query, layout, curated_context, context_messages=messages)
        final_presentation_json = json.dumps(presentation_nodes, indent=2)
        
        # Step 7: Final Quality Evaluation
        passed = await self.evaluator.evaluate(final_presentation_json, curated_context)
        trace.final_quality_score = 1.0 if passed else 0.0
        
        if not passed:
            logger.warning("[Executor] Final response failed quality check. Triggering rewrite.")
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
        
    async def stream_run(self, query: str, context: dict, messages: list[dict], tools_payload: list[dict]) -> AsyncGenerator[str, None]:
        trace = ExecutionTrace(id=str(uuid.uuid4()))
        from app.services.ai.providers.router import ProviderRouter
        router_inst = typing.cast(ProviderRouter, self.planner.provider)

        # --- Fix 2: Hard bypass for pure conversational intents ---
        # Skip UpfrontPlanner, Editor, Validator, PresentationPlanner, Evaluator entirely.
        # Stream directly from the fast model. Saves ~2–3 LLM hops.
        if self.intent.upper() in _CONVERSATIONAL_INTENTS:
            async for chunk in router_inst.stream_chat(messages, tools=None, intent=self.intent):
                if isinstance(chunk, str):
                    payload = json.dumps({"type": "content", "delta": chunk})
                    yield f"data: {payload}\n\n"
            trace.end_time = datetime.now()
            logger.info(f"[Trace] Conversational bypass stream. {trace.model_dump_json()}")
            return

        # --- Fix 7A: Immediate SSE event so Flutter shows spinner within milliseconds ---
        yield f"data: {json.dumps({'type': 'tool', 'name': 'Thinking...'})}\n\n"

        # Fix 11: FastPlanner zero-LLM gate before UpfrontPlanner
        plan = FastPlanner.try_plan(query, self.intent)
        if plan is None:
            plan = await self.upfront.generate_plan(query, context_messages=messages)
        if not plan or not plan.get("tools_needed", False):
            # No tools needed — stream raw text directly
            async for chunk in router_inst.stream_chat(messages, tools=None, intent=self.intent):
                if isinstance(chunk, str):
                    payload = json.dumps({"type": "content", "delta": chunk})
                    yield f"data: {payload}\n\n"
            
            trace.end_time = datetime.now()
            logger.info(f"[Trace] Raw text stream completed. {trace.model_dump_json()}")
            return

        # Signal tool execution starting
        task_names = [t.get("name", "task") for t in plan.get("tasks", [])]
        tool_label = f"Running: {', '.join(task_names[:2])}" if task_names else "Executing tools..."
        yield f"data: {json.dumps({'type': 'tool', 'name': tool_label})}\n\n"

        raw_results = await self.execute_task_graph(plan.get("tasks", []), context, trace)
        
        valid_results = []
        for i, r in enumerate(raw_results):
            report = await self.validator.validate(query, r)
            if report.is_trustworthy:
                valid_results.append(r)
            else:
                original_task = plan.get("tasks", [])[i] if i < len(plan.get("tasks", [])) else {}
                replan_task = await self.upfront.replan_branch(query, original_task, report.reason)
                if replan_task:
                    trace.replans_triggered += 1
                    replan_results = await self.execute_task_graph([replan_task], context, trace)
                    for rr in replan_results:
                        rr_report = await self.validator.validate(query, rr)
                        if rr_report.is_trustworthy:
                            valid_results.append(rr)
                
        # Fix 5: Fused Editor + Layout — one LLM call instead of two sequential hops.
        # editor.curate() + plan_layout() → fused_curate_and_plan_layout()
        curated_context, layout = await self.presentation_planner.fused_curate_and_plan_layout(
            query, valid_results, context_messages=messages
        )
        
        # Stream out Presentation Nodes as they complete
        accumulated_nodes = []
        async for node in self.presentation_planner.generate_content_stream(query, layout, curated_context, context_messages=messages):
            accumulated_nodes.append(node)
            payload = json.dumps({"type": "presentation_node", "node": node})
            yield f"data: {payload}\n\n"
            
        final_presentation_json = json.dumps(accumulated_nodes, indent=2)
        passed = await self.evaluator.evaluate(final_presentation_json, curated_context)
        trace.final_quality_score = 1.0 if passed else 0.0
                 
        trace.end_time = datetime.now()
        logger.info(f"[Trace] Streaming completed. {trace.model_dump_json()}")

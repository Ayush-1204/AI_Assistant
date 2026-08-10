import json
import logging
from typing import Any

from app.services.ai.providers.base import BaseLLMProvider
from app.services.ai.tools.registry import ToolRegistry

logger = logging.getLogger(__name__)


class UpfrontPlanner:
    """
    Evaluates the user's request BEFORE the main executor loop begins,
    outputting a strict JSON plan detailing tasks, output structure, and tools needed.
    """
    def __init__(self, provider: BaseLLMProvider, registry: ToolRegistry | None = None):
        self.provider = provider
        self.registry = registry

    async def generate_plan(self, query: str, context_messages: list[dict] | None = None) -> dict[str, Any] | None:
        memory_context = ""
        if context_messages and len(context_messages) > 0 and context_messages[0].get("role") == "system":
            sys_content = context_messages[0].get("content", "")
            if "=== RELEVANT MEMORIES ===" in sys_content:
                memory_parts = sys_content.split("=== RELEVANT MEMORIES ===")
                if len(memory_parts) > 1:
                    memory_context = "=== RELEVANT MEMORIES ===" + memory_parts[1].split("===")[0]

        # Build a live tool catalog from the registry so the planner knows exact tool names
        tool_catalog_section = ""
        if self.registry:
            tool_list = []
            for schema in self.registry.get_all_schemas():
                tool_list.append(f"  - name: \"{schema['name']}\"  →  {schema['description'][:120]}")
            if tool_list:
                tool_catalog_section = (
                    "\n=== REGISTERED TOOLS (use exact names as 'capability') ===\n"
                    + "\n".join(tool_list)
                    + "\n========================================================\n"
                )

        system_prompt = f"""You are an architectural planning agent. Your job is to evaluate the user's request and output a strict JSON plan.
Do NOT attempt to fulfill the user's request. Only output the plan.

{memory_context}
{tool_catalog_section}
You must decide:
1. `tools_needed`: true/false (Do we need external tools?)
2. `output_structure`: One of [direct_answer, step_by_step_guide, news_briefing, checklist, comparison, report, snippet]
3. `is_parallelizable`: true/false (Can the required tasks run concurrently?)
4. `tasks`: A list of detailed objects representing the execution graph. Each task MUST have:
   - `id`: unique string ID
   - `name`: Human readable task name
   - `capability`: MUST be the EXACT tool name from the REGISTERED TOOLS list above when a registered tool can satisfy the request. Only use abstract names (e.g. 'Current News Search', 'Local Weather') when NO registered tool matches.
   - `tool_arguments`: JSON object of arguments for the tool, matching the tool's expected parameters
   - `dependencies`: list of task IDs that must complete before this runs (empty if independent)
   - `expectedOutput`: What you expect this capability to return
5. `reasoning`: A short explanation of why this plan was chosen.

CRITICAL INSTRUCTIONS:
- ALWAYS prefer a registered tool over web search for tasks it can handle locally (unit conversion, timezone, random choice, text diff, clipboard, file search).
- If the request requires multiple independent facts or news topics, break them into separate tasks.
- For weather requests, the 'Local Weather' capability handles geolocation internally. Do NOT add separate geolocation tasks.
- Do NOT schedule 'Knowledge Search' or 'Image Retrieval' for conversational chatter, user names, or self-introductions.
- If the user asks to process a document, check for `[Attached Document: <name>]`. If absent, set `tools_needed`: false.
- ONLY schedule 'Image Retrieval' if the user explicitly asks for pictures or visual context is essential.
- For search capabilities, use concise keywords in a `query` parameter. NEVER use conversational questions.

Return EXACTLY and ONLY a valid JSON object matching the above keys.
"""
        if context_messages and len(context_messages) > 1 and context_messages[0].get("role") == "system":
            clean_context = [{"role": m.get("role", ""), "content": m.get("content", "")} for m in context_messages[1:]]
            messages = [{"role": "system", "content": system_prompt}] + clean_context
        else:
            messages = [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": query}
            ]
        
        try:
            # We explicitly route this to a fast model (intent='general')
            import typing
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.provider)
            
            result = await router_inst.chat(messages, intent="structured")
            start = result.find("{")
            end = result.rfind("}")
            if start != -1 and end != -1 and end >= start:
                plan_json = typing.cast(dict[str, Any], json.loads(result[start:end+1]))
                logger.info(f"[UpfrontPlanner] Generated plan: {plan_json}")
                return plan_json
        except Exception as e:
            logger.warning(f"[UpfrontPlanner] Failed to generate plan: {str(e)}")
            
        return None

    async def replan_branch(self, query: str, failed_task: dict, failure_reason: str) -> dict[str, Any] | None:
        """
        Dynamically generate an alternate task to fulfill a capability that failed.
        """
        prompt = f"""You are a replanning agent. A task in the execution graph has failed.
User Query: {query}
Failed Task ID: {failed_task.get("id")}
Failed Capability: {failed_task.get("capability")}
Reason for failure: {failure_reason}

You must generate an alternate ExecutionTask (in JSON format) to recover this branch.
Maybe try a different capability, or change the tool arguments.

Return ONLY the JSON object for the single new ExecutionTask:
{{
   "id": "new_task_id",
   "name": "Human readable name",
   "capability": "New Capability (e.g. 'Wikipedia Search' instead of 'News Search')",
   "tool_arguments": {{...}},
   "dependencies": [],
   "expectedOutput": "..."
}}
"""
        messages = [
            {"role": "system", "content": "You are a strict replanning agent outputting ONLY JSON."},
            {"role": "user", "content": prompt}
        ]
        try:
            import typing
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.provider)
            
            result = await router_inst.chat(messages, intent="structured")
            start = result.find("{")
            end = result.rfind("}")
            if start != -1 and end != -1 and end >= start:
                new_task = typing.cast(dict[str, Any], json.loads(result[start:end+1]))
                logger.info(f"[UpfrontPlanner] Generated replan task: {new_task}")
                return new_task
        except Exception as e:
            logger.warning(f"[UpfrontPlanner] Failed to replan: {str(e)}")
            
        return None

    def format_plan_as_system_instruction(self, plan: dict[str, Any]) -> str:
        """
        Converts the JSON plan into a strict system prompt instruction for the main executor.
        """
        tasks = ""
        for t in plan.get("tasks", []):
            deps = f" (Depends on: {t.get('dependencies')})" if t.get('dependencies') else ""
            tasks += f"- [{t.get('id')}] {t.get('name')} -> capability: {t.get('capability')}{deps}\n"
        
        structure = plan.get("output_structure", "direct_answer")
        
        instruction = (
            "\n\n==========================================================\n"
            "UPFRONT EXECUTION PLAN (MANDATORY):\n"
            "You are strictly bound to the following execution plan. You must not deviate.\n"
            f"1. OUTPUT STRUCTURE REQUIRED: '{structure}'. You must format your final response to perfectly match this layout.\n"
            f"2. TASKS TO EXECUTE:\n{tasks}\n"
            "3. TOOL EXECUTION RULE: You must execute the tools needed for these tasks BEFORE writing your final response. "
            "If tasks are distinct, execute them in parallel tool calls within a single turn.\n"
            "==========================================================\n"
        )
        return instruction

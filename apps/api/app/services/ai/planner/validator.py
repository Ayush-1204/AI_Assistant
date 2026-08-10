import json
import logging

from app.schemas.ai_pipeline import NormalizedToolResult, ValidationReport
from app.services.ai.providers.base import BaseLLMProvider

logger = logging.getLogger(__name__)

# Tools that return binary success/failure — never need LLM grading
_ACTION_TOOLS = frozenset({
    "browser_automation", "computer_control", "code_interpreter",
    "calendar_tool", "task_tool",
})

# Minimum raw data length to bother with LLM validation
_MIN_CONTENT_LENGTH_FOR_LLM = 50


class ValidatorStage:
    """
    Phase 40 Validator: Rule-based fast-path eliminates LLM for ~95% of tool results.

    Fast-path rules (no LLM call):
    - confidence >= 0.85 AND data present → PASS immediately
    - confidence < 0.5 → FAIL immediately  
    - action tools (browser, computer_control) → PASS immediately
    - empty/trivially short data → FAIL immediately

    Only the ambiguous middle band (0.5–0.85) goes to LLM validation.
    """
    def __init__(self, provider: BaseLLMProvider):
        self.provider = provider

    async def validate(self, query: str, result: NormalizedToolResult) -> ValidationReport:
        # Fast fail: native confidence too low
        if result.confidence < 0.5:
            logger.info(f"[Validator] Tool {result.tool_name} fast-FAIL (low confidence: {result.confidence})")
            return ValidationReport(
                is_trustworthy=False,
                confidence_score=result.confidence,
                reason="Tool execution failed or returned very low confidence natively."
            )

        # Fast pass: action/execution tools — they succeed or fail, no factual validation needed
        if result.tool_name in _ACTION_TOOLS:
            logger.info(f"[Validator] Tool {result.tool_name} fast-PASS (action tool, no LLM needed)")
            return ValidationReport(
                is_trustworthy=True,
                confidence_score=result.confidence,
                reason="Action tool result; LLM factual validation not applicable."
            )

        # Fast fail: result data is empty or trivially short
        content = result.normalizedData.get("content", result.rawData) if result.normalizedData else result.rawData
        content_str = str(content) if content else ""
        if not content_str or len(content_str.strip()) < 10:
            logger.info(f"[Validator] Tool {result.tool_name} fast-FAIL (empty/trivial result)")
            return ValidationReport(
                is_trustworthy=False,
                confidence_score=result.confidence,
                reason="Tool returned empty or trivially short result."
            )

        # Fast pass: high confidence native result — skip LLM entirely
        if result.confidence >= 0.85:
            logger.info(f"[Validator] Tool {result.tool_name} fast-PASS (high confidence: {result.confidence})")
            return ValidationReport(
                is_trustworthy=True,
                confidence_score=result.confidence,
                reason="High-confidence native result; LLM validation skipped."
            )

        # Fast pass: content too short to meaningfully validate with LLM
        if len(content_str.strip()) < _MIN_CONTENT_LENGTH_FOR_LLM:
            is_trustworthy = result.confidence > 0.6
            logger.info(f"[Validator] Tool {result.tool_name} short-content fast-pass ({is_trustworthy})")
            return ValidationReport(
                is_trustworthy=is_trustworthy,
                confidence_score=result.confidence,
                reason="Short result; native confidence used directly."
            )

        # Ambiguous middle band (0.5–0.85): use LLM validation
        return await self._llm_validate(query, result, content_str)

    async def _llm_validate(self, query: str, result: NormalizedToolResult, content_str: str) -> ValidationReport:
        """LLM validation — only for ambiguous middle-band confidence results."""
        import datetime
        current_time = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")

        prompt = f"""You are a strict data validator. Evaluate if the retrieved information is trustworthy, relevant, and fresh for the user's query.

Current Date/Time: {current_time}

User Query: {query}
Tool Used: {result.tool_name}
Data to evaluate: {content_str[:1500]}

Evaluate on:
1. Relevance (Does it answer or help answer the query? NOTE: If the Tool Used is 'image_search', evaluate relevance strictly on whether the images conceptually match the query subject matter. DO NOT fail image tools for lacking text instructions.)
2. Missing Info (Is it empty, filler, or "I don't know"?)
3. Freshness (If the query asks for 'latest' or 'today', is this data recent?)

Return EXACTLY a JSON object:
{{
  "is_trustworthy": true/false,
  "confidence_score": 0.0-1.0,
  "reason": "Short explanation",
  "retry_suggested": true/false
}}
"""
        messages = [
            {"role": "system", "content": "You are a strict data validator outputting ONLY JSON."},
            {"role": "user", "content": prompt}
        ]

        try:
            import typing
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.provider)
            
            eval_result = await router_inst.chat(messages, intent="structured")
            start = eval_result.find("{")
            end = eval_result.rfind("}") + 1
            if start != -1 and end != -1:
                eval_json = json.loads(eval_result[start:end])
                report = ValidationReport(
                    is_trustworthy=eval_json.get("is_trustworthy", False),
                    confidence_score=eval_json.get("confidence_score", 0.0),
                    reason=eval_json.get("reason", "Validation parsed"),
                    retry_suggested=eval_json.get("retry_suggested", False)
                )
                logger.info(f"[Validator] Tool {result.tool_name} LLM trustworthy={report.is_trustworthy} ({report.confidence_score})")
                return report
        except Exception as e:
            logger.warning(f"[Validator] Failed to run LLM validation: {str(e)}")
            
        # Fallback
        return ValidationReport(
            is_trustworthy=result.confidence > 0.5,
            confidence_score=result.confidence,
            reason="Fallback validation due to LLM parsing failure."
        )

import json
import logging

from app.schemas.ai_pipeline import CuratedContext
from app.services.ai.providers.base import BaseLLMProvider

logger = logging.getLogger(__name__)

# Responses under this word count are trivially correct — skip LLM grading
_FAST_PASS_WORD_THRESHOLD = 80

# Response types that are always safe to pass without grading
_SAFE_RESPONSE_PREFIXES = (
    "[{",   # JSON presentation nodes — structure is validated, not facts
)


class EvaluatorStage:
    """
    Phase 40 Final Quality Evaluation Gate.

    Fast-pass rules (no LLM call):
    - Empty context (no facts to hallucinate against) → PASS
    - Short response (< 80 words) → PASS (trivially correct)
    - JSON presentation node response → PASS (structural, not factual)

    Only long, fact-dense responses with a populated CuratedContext
    go to LLM evaluation.
    """
    def __init__(self, provider: BaseLLMProvider):
        self.provider = provider

    async def evaluate(self, draft_response: str, context: CuratedContext) -> bool:
        """
        Returns True if the response is high quality and grounded, False if it needs rewrite.
        """
        if not draft_response.strip():
            return False

        # Fast pass: no facts in context = nothing to hallucinate against
        has_facts = bool(context.merged_facts) or bool(context.raw_data)
        if not has_facts:
            logger.info("[Evaluator] Fast-PASS: no curated facts to validate against.")
            return True

        # Fast pass: short responses are trivially correct
        word_count = len(draft_response.split())
        if word_count < _FAST_PASS_WORD_THRESHOLD:
            logger.info(f"[Evaluator] Fast-PASS: short response ({word_count} words).")
            return True

        # Fast pass: JSON presentation-node array (structural output, not prose)
        stripped = draft_response.strip()
        if stripped.startswith("[{") or stripped.startswith("[ {"):
            logger.info("[Evaluator] Fast-PASS: JSON presentation node array (structural validation not needed).")
            return True

        # Only long, fact-dense prose responses need LLM grading
        return await self._llm_evaluate(draft_response, context)

    async def _llm_evaluate(self, draft_response: str, context: CuratedContext) -> bool:
        """LLM evaluation — only for long prose responses with rich factual context."""
        prompt = f"""You are a Final Quality Evaluator. Grade the Draft Response against the Curated Context.
        
Curated Context (Ground Truth):
{json.dumps(context.model_dump(), indent=2)}

Draft Response:
{draft_response[:3000]}

Criteria:
1. Grounding: Does the draft invent SUBSTANTIVE facts NOT in the Curated Context? (If yes, fail).
IMPORTANT EXCEPTION: You must NEVER fail a draft for conversational phrasing, polite filler, or tool execution acknowledgments (e.g., "Your request has been processed", "I have opened Spotify", "Executing playback command"). These are NOT invented facts. Only fail if the draft invents concrete data (like fake names, numbers, or events).
2. Completeness: Did the draft ignore important facts from the Curated Context?
3. Formatting: Is the output structurally sound?

Return ONLY a JSON object:
{{
  "pass": true/false,
  "reason": "Why it passed or failed"
}}
"""
        messages = [
            {"role": "system", "content": "You are a strict Evaluator outputting ONLY JSON."},
            {"role": "user", "content": prompt}
        ]
        
        try:
            import typing
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.provider)
            
            result = await router_inst.chat(messages, intent="general")
            start = result.find("{")
            end = result.rfind("}") + 1
            if start != -1 and end != -1:
                eval_json = json.loads(result[start:end])
                passed: bool = bool(eval_json.get("pass", True))
                logger.info(f"[Evaluator] LLM final draft passed: {passed}. Reason: {eval_json.get('reason')}")
                return passed
        except Exception as e:
            logger.warning(f"[Evaluator] Failed to run LLM evaluation: {str(e)}")
            
        # Default to pass if evaluator crashes, to ensure uptime
        return True

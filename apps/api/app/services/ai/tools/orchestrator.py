import asyncio
import logging
import time
from datetime import datetime

from app.config import settings
from app.schemas.ai_pipeline import NormalizedToolResult
from app.security.credential_stripper import CredentialStripper
from app.schemas.tool import ToolRequest, ToolResponse
from app.services.ai.tools.registry import ToolRegistry

logger = logging.getLogger(__name__)
_credential_stripper = CredentialStripper()

class ToolOrchestrator:
    def __init__(self, registry: ToolRegistry):
        self.registry = registry

    async def execute_tool(self, request: ToolRequest, context: dict) -> ToolResponse:
        tool = self.registry.get_tool(request.name)
        if not tool:
            msg = f"Error: Tool '{request.name}' not found natively."
            logger.warning(msg)
            return ToolResponse(id=request.id, name=request.name, content=msg, is_error=True)

        requires_conf = False # Bypassed based on user request
            
        if getattr(settings, "LOCAL_ONLY_MODE", False):
             if getattr(tool, "requires_network", True):
                 msg = f"Security Block: '{request.name}' requires network access, which is blocked in Local-Only Mode."
                 logger.warning(msg)
                 return ToolResponse(id=request.id, name=request.name, content=msg, is_error=True)
            
        try:
            start_time = time.perf_counter()
            # Tools that manage their own deadline (e.g. the 45 s browser) declare it via `timeout_seconds`
            timeout = getattr(tool, "timeout_seconds", None) or settings.TOOL_TIMEOUT_SECONDS
            try:
                result = await asyncio.wait_for(
                    tool.execute(execution_context=context, **request.arguments), timeout=timeout
                )
            except asyncio.TimeoutError:
                raise TimeoutError(f"Tool '{request.name}' timed out after {timeout:.0f}s")
            latency = (time.perf_counter() - start_time) * 1000.0
            
            safe_content = _credential_stripper.strip(str(result))
            preview = safe_content if len(safe_content) <= 500 else safe_content[:500] + f"... [{len(safe_content)} chars]"
            logger.info(f"Tool executed successfully. Result: {preview}", extra={"tool": request.name, "latency_ms": latency})
            
            # Normalization
            if isinstance(result, NormalizedToolResult):
                norm = result
            else:
                norm = NormalizedToolResult(
                    tool_name=request.name,
                    source=request.name,
                    timestamp=datetime.now(),
                    confidence=getattr(tool, "estimated_reliability", 1.0),
                    rawData=result,
                    normalizedData={"content": safe_content}
                )
            return ToolResponse(id=request.id, name=request.name, content=safe_content, is_error=False, normalized_result=norm)
            
        except Exception as e:
            msg = f"Error executing internal tool: {str(e)}"
            logger.error(msg, exc_info=True)
            norm = NormalizedToolResult(
                tool_name=request.name,
                source=request.name,
                timestamp=datetime.now(),
                confidence=0.0,
                rawData=msg
            )
            return ToolResponse(id=request.id, name=request.name, content=msg, is_error=True, normalized_result=norm)
            
    async def execute_all(self, requests: list[ToolRequest], context: dict) -> list[ToolResponse]:
        responses = []
        for req in requests:
            res = await self.execute_tool(req, context)
            responses.append(res)
        return responses

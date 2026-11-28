import re

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.config import settings
from app.dependencies import get_current_user
from app.services.ai.skills.manager import SkillManager
from app.services.ai.tools.registry import ToolRegistry

router = APIRouter(prefix="/skills", tags=["Skills"])

# Create a master, centralized registry for dynamic loading
GLOBAL_SKILL_REGISTRY = ToolRegistry()
skill_manager = SkillManager(GLOBAL_SKILL_REGISTRY)

_SKILL_NAME_RE = re.compile(r"^[a-z0-9_]{1,64}$")

class SkillDownloadRequest(BaseModel):
    name: str
    url: str

class SkillSchemaResponse(BaseModel):
    name: str
    description: str
    parameters: dict

@router.post("/install", response_model=bool)
async def install_skill(request: SkillDownloadRequest, current_user=Depends(get_current_user)):
    """Downloads a python script conforming to agentskills.io format and dynamically registers it.

    Installing a skill executes arbitrary downloaded code, so it is disabled unless
    ENABLE_SKILL_INSTALL=true is set explicitly.
    """
    if not settings.ENABLE_SKILL_INSTALL:
        raise HTTPException(status_code=403, detail="Skill installation is disabled (set ENABLE_SKILL_INSTALL=true).")
    if not _SKILL_NAME_RE.match(request.name):
        raise HTTPException(status_code=400, detail="Skill name must match ^[a-z0-9_]{1,64}$")
    if not request.url.startswith("https://"):
        raise HTTPException(status_code=400, detail="Skill URL must use https://")

    success = await skill_manager.download_skill(request.url, request.name)
    if not success:
        raise HTTPException(status_code=400, detail=f"Failed to install skill {request.name}")
    return True

@router.get("/list", response_model=list[SkillSchemaResponse])
async def list_installed_skills(current_user=Depends(get_current_user)):
    """Lists all dynamically installed skills currently mapped to the Orchestrator."""
    return GLOBAL_SKILL_REGISTRY.get_all_schemas()

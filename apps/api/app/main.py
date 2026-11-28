from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import get_settings
from app.lifespan import lifespan
from app.logging import setup_logging
from app.routers import (
    auth_router,
    conversation_router,
    health_router,
    skills_router,
    users_router,
)
from app.routers.chat import router as chat_router
from app.routers.dashboard import router as dashboard_router
from app.routers.devices import router as devices_router
from app.routers.document import router as document_router
from app.routers.notes import router as notes_router
from app.routers.reminders import router as reminders_router
from app.routers.tasks import router as tasks_router
from app.routers.voice import router as voice_router
from app.routers.media import router as media_router
from app.routers.market import router as market_router
from app.routers.scheduled_tasks import router as scheduled_tasks_router
from app.routers.memory import router as memory_router
from app.routers.webhooks import router as webhooks_router

settings = get_settings()

setup_logging()

app = FastAPI(
    title=settings.APP_NAME,
    version=settings.APP_VERSION,
    lifespan=lifespan,
)

# Allow Flutter Web (any localhost port by default) to call the API.
# Override CORS_ORIGIN_REGEX in .env to serve other origins.
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=settings.CORS_ORIGIN_REGEX,
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health_router)
app.include_router(auth_router)
app.include_router(users_router)
app.include_router(conversation_router)
app.include_router(skills_router)
app.include_router(chat_router)
app.include_router(document_router)
if settings.DEBUG:
    from app.routers.debug import router as debug_router
    app.include_router(debug_router)
app.include_router(notes_router)
app.include_router(tasks_router)
app.include_router(reminders_router)
app.include_router(devices_router)
app.include_router(voice_router)
app.include_router(dashboard_router)
app.include_router(media_router)
app.include_router(market_router)
app.include_router(scheduled_tasks_router)
app.include_router(memory_router)
app.include_router(webhooks_router)
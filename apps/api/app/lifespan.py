import asyncio
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.logging import setup_logging


@asynccontextmanager
async def lifespan(app: FastAPI):

    setup_logging()

    print("===================================")
    print("Second Brain API Starting...")
    print("===================================")

    from app.config import get_settings
    from app.dependencies import boot_scheduler
    settings = get_settings()
    
    scheduler = None
    reflection_task = None
    if getattr(settings, "ENABLE_SCHEDULER", False):
        print("Booting Proactive Scheduler daemon...")
        scheduler = boot_scheduler()
        
        from app.dependencies import get_provider_router
        from app.services.scheduler.reflection import ReflectionLoop
        print("Booting Daily Reflection Loop...")
        # get_provider_router() builds the router on first use; reading the module-level
        # instance here (before any request) handed the loop None.
        reflection = ReflectionLoop(provider=get_provider_router())
        reflection_task = asyncio.create_task(reflection.start_loop())

    from app.services.documents.background import document_cleanup_loop
    print("Booting Document Cleanup Daemon...")
    cleanup_task = asyncio.create_task(document_cleanup_loop())

    yield

    if scheduler:
        print("Shutting down Proactive Scheduler daemon...")
        scheduler.stop()
    
    if reflection_task:
        print("Shutting down Reflection Loop...")
        reflection_task.cancel()

    if cleanup_task:
        print("Shutting down Document Cleanup Daemon...")
        cleanup_task.cancel()

    print("===================================")
    print("Second Brain API Stopped.")
    print("===================================")
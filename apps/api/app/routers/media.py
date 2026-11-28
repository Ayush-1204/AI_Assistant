import asyncio
import os
from collections import OrderedDict
from urllib.parse import urljoin

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import FileResponse, StreamingResponse

from app.config import settings
from app.db.models.user import User
from app.dependencies import get_current_user
from app.security.ssrf import check_ssrf

router = APIRouter(prefix="/media", tags=["media"])

_MAX_PROXY_BYTES = 15 * 1024 * 1024
_MAX_REDIRECTS = 3
_IMAGE_EXTENSIONS = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp", ".gif": "image/gif"}

# Shared client: redirects are followed manually so every hop is SSRF-checked.
_proxy_client = httpx.AsyncClient(
    follow_redirects=False,
    timeout=httpx.Timeout(15.0),
    headers={"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"},
)


async def _ssrf_guard(url: str) -> None:
    if not url.lower().startswith(("http://", "https://")):
        raise HTTPException(status_code=400, detail="Only http(s) URLs can be proxied")
    # check_ssrf does a blocking DNS lookup
    error = await asyncio.to_thread(check_ssrf, url)
    if error:
        raise HTTPException(status_code=400, detail=f"Blocked URL: {error}")


@router.get("/proxy")
async def proxy_image(url: str = Query(..., description="URL of the image to proxy")):
    """
    Proxies external images to bypass browser CORS restrictions.
    Especially useful for CanvasKit rendered Flutter Web Apps.
    Only public http(s) image URLs are allowed.
    """
    try:
        r = None
        for _ in range(_MAX_REDIRECTS + 1):
            await _ssrf_guard(url)
            r = await _proxy_client.send(_proxy_client.build_request("GET", url), stream=True)
            if r.is_redirect and r.headers.get("location"):
                url = urljoin(url, r.headers["location"])
                await r.aclose()
                continue
            break

        if r is None or r.is_redirect or r.status_code != 200:
            status_code = r.status_code if r is not None else 0
            if r is not None:
                await r.aclose()
            raise HTTPException(status_code=400, detail=f"Failed to fetch image: {status_code}")

        content_type = r.headers.get("content-type", "")
        if not content_type.startswith("image/"):
            await r.aclose()
            raise HTTPException(status_code=400, detail="URL is not an image")

        async def image_generator():
            sent = 0
            try:
                async for chunk in r.aiter_bytes(chunk_size=8192):
                    sent += len(chunk)
                    if sent > _MAX_PROXY_BYTES:
                        break
                    yield chunk
            finally:
                await r.aclose()

        response = StreamingResponse(image_generator(), media_type=content_type)
        response.headers["Access-Control-Allow-Origin"] = "*"
        response.headers["Access-Control-Allow-Methods"] = "GET, OPTIONS"
        response.headers["Cache-Control"] = "public, max-age=86400"
        return response

    except HTTPException:
        raise
    except httpx.RequestError as e:
        raise HTTPException(status_code=400, detail=f"Request error: {str(e)}")
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


# Small LRU so re-rendering a step-by-step widget doesn't repeat image searches.
_IMAGE_SEARCH_CACHE: "OrderedDict[tuple[str, int], list[str]]" = OrderedDict()
_IMAGE_SEARCH_CACHE_SIZE = 256


@router.get("/image-search")
async def image_search(
    q: str = Query(..., min_length=2, max_length=160, description="What the image should show"),
    count: int = Query(1, ge=1, le=6),
    current_user: User = Depends(get_current_user),
):
    """Image URLs for a short query. Used by step-by-step chat widgets to illustrate each step
    (the widget sends an image_query per step and loads the result through /media/proxy)."""
    key = (q.strip().lower(), count)
    if key in _IMAGE_SEARCH_CACHE:
        _IMAGE_SEARCH_CACHE.move_to_end(key)
        return {"images": _IMAGE_SEARCH_CACHE[key]}

    from app.services.ai.tools.image_search import ImageSearchTool

    images = await asyncio.to_thread(ImageSearchTool()._fetch_ddg_images, q.strip(), count, True)
    if images:
        _IMAGE_SEARCH_CACHE[key] = images
        if len(_IMAGE_SEARCH_CACHE) > _IMAGE_SEARCH_CACHE_SIZE:
            _IMAGE_SEARCH_CACHE.popitem(last=False)
    return {"images": images}


@router.get("/generated/{user_id}/{filename}")
async def get_generated_image(user_id: int, filename: str):
    # Generated files are stored under random uuid names; only serve image files that
    # resolve inside this user's upload directory (blocks ..\ traversal on Windows).
    safe_name = os.path.basename(filename.replace("\\", "/"))
    ext = os.path.splitext(safe_name)[1].lower()
    if safe_name != filename or ext not in _IMAGE_EXTENSIONS:
        raise HTTPException(status_code=404, detail="Image not found")

    user_dir = os.path.realpath(os.path.join(settings.UPLOAD_DIR, f"user_{user_id}"))
    storage_path = os.path.realpath(os.path.join(user_dir, safe_name))
    if os.path.dirname(storage_path) != user_dir or not os.path.isfile(storage_path):
        raise HTTPException(status_code=404, detail="Image not found")

    return FileResponse(path=storage_path, media_type=_IMAGE_EXTENSIONS[ext])

"""Market data for the stock chat widget (Yahoo Finance, no API key).

GET /market/stock?symbol=NVDA → one year of daily closes + volumes, 52-week range, price, and key
fundamentals (market cap, P/E, forward P/E, gross margin). Results are cached briefly so a widget
switching tickers / ranges doesn't refetch.
"""
import asyncio
import logging
import time

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query

from app.db.models.user import User
from app.dependencies import get_current_user

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/market", tags=["market"])

_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"
_client = httpx.AsyncClient(headers={"User-Agent": _UA}, timeout=12.0, follow_redirects=True)
_crumb: str | None = None
_crumb_lock = asyncio.Lock()
_cache: dict[str, tuple[float, dict]] = {}
_TTL = 60.0


async def _get_crumb(refresh: bool = False) -> str | None:
    """Yahoo's quoteSummary needs a session cookie + crumb."""
    global _crumb
    async with _crumb_lock:
        if _crumb and not refresh:
            return _crumb
        try:
            await _client.get("https://fc.yahoo.com")
        except httpx.HTTPError:
            pass  # the cookie is set even though this host errors
        r = await _client.get("https://query1.finance.yahoo.com/v1/test/getcrumb")
        _crumb = r.text.strip() if r.status_code == 200 and r.text and "<" not in r.text else None
        return _crumb


async def _fundamentals(symbol: str) -> dict:
    for attempt in range(2):
        crumb = await _get_crumb(refresh=attempt == 1)
        if not crumb:
            return {}
        r = await _client.get(
            f"https://query1.finance.yahoo.com/v10/finance/quoteSummary/{symbol}",
            params={"modules": "summaryDetail,financialData,defaultKeyStatistics", "crumb": crumb},
        )
        if r.status_code == 401:
            continue
        if r.status_code != 200:
            return {}
        try:
            res = r.json()["quoteSummary"]["result"][0]
        except (KeyError, IndexError, TypeError, ValueError):
            return {}
        sd, fd = res.get("summaryDetail", {}), res.get("financialData", {})

        def fmt(block: dict, key: str) -> str | None:
            v = block.get(key)
            return v.get("fmt") if isinstance(v, dict) else None

        return {
            "market_cap": fmt(sd, "marketCap"),
            "pe": fmt(sd, "trailingPE"),
            "forward_pe": fmt(sd, "forwardPE"),
            "gross_margin": fmt(fd, "grossMargins"),
            "dividend_yield": fmt(sd, "dividendYield"),
        }
    return {}


async def _chart(symbol: str) -> dict:
    r = await _client.get(f"https://query1.finance.yahoo.com/v8/finance/chart/{symbol}", params={"range": "1y", "interval": "1d"})
    if r.status_code == 404:
        raise HTTPException(status_code=404, detail=f"Unknown symbol '{symbol}'")
    r.raise_for_status()
    try:
        res = r.json()["chart"]["result"][0]
    except (KeyError, IndexError, TypeError):
        raise HTTPException(status_code=404, detail=f"No data for '{symbol}'")
    meta = res.get("meta", {})
    quote = res.get("indicators", {}).get("quote", [{}])[0]
    points = [
        {"t": t, "close": c, "volume": v or 0}
        for t, c, v in zip(res.get("timestamp", []), quote.get("close", []), quote.get("volume", []))
        if c is not None
    ]
    prev = meta.get("chartPreviousClose")
    price = meta.get("regularMarketPrice")
    return {
        "symbol": meta.get("symbol", symbol),
        "name": meta.get("longName") or meta.get("shortName") or symbol,
        "currency": meta.get("currency"),
        "exchange": meta.get("fullExchangeName") or meta.get("exchangeName"),
        "price": price,
        "change_pct": meta.get("regularMarketChangePercent"),
        "high_52w": meta.get("fiftyTwoWeekHigh"),
        "low_52w": meta.get("fiftyTwoWeekLow"),
        "previous_close": prev,
        "points": points,
    }


@router.get("/stock")
async def stock(
    symbol: str = Query(..., min_length=1, max_length=20, pattern=r"^[\^A-Za-z0-9.\-=]+$"),
    current_user: User = Depends(get_current_user),
):
    key = symbol.upper()
    hit = _cache.get(key)
    if hit and time.time() - hit[0] < _TTL:
        return hit[1]
    try:
        chart, fundamentals = await asyncio.gather(_chart(key), _fundamentals(key))
    except HTTPException:
        raise
    except Exception as e:
        logger.warning(f"[Market] {key} failed: {e}")
        raise HTTPException(status_code=502, detail="Market data is unavailable right now")
    data = {**chart, "fundamentals": fundamentals}
    _cache[key] = (time.time(), data)
    return data

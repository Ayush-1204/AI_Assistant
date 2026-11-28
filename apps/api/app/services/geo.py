"""Turn the browser's GPS coordinates into a place (city / state / country) for location-aware answers."""
import logging
from dataclasses import dataclass

import httpx

logger = logging.getLogger(__name__)


@dataclass(frozen=True)
class Place:
    city: str | None
    state: str | None
    country: str | None

    @property
    def display(self) -> str:
        parts = [p for p in (self.city, self.state, self.country) if p]
        # Drop a repeated name ("Delhi, Delhi, India")
        return ", ".join(dict.fromkeys(parts))


# Coordinates rounded to ~1 km; the user rarely moves far between turns.
_CACHE: dict[tuple[float, float], Place | None] = {}
_CACHE_MAX = 512


async def reverse_geocode(lat: float | None, lon: float | None) -> Place | None:
    """City, state and country for coordinates (OpenStreetMap Nominatim), cached. None if unknown."""
    if lat is None or lon is None:
        return None
    key = (round(lat, 2), round(lon, 2))
    if key in _CACHE:
        return _CACHE[key]
    place = None
    try:
        async with httpx.AsyncClient(timeout=5.0, headers={"User-Agent": "SecondBrainAI/1.0"}) as client:
            r = await client.get(
                "https://nominatim.openstreetmap.org/reverse",
                params={"lat": lat, "lon": lon, "format": "json", "zoom": 10, "accept-language": "en"},
            )
            if r.status_code == 200:
                a = r.json().get("address", {})
                city = a.get("city") or a.get("town") or a.get("municipality") or a.get("county") or a.get("state_district")
                place = Place(city=city, state=a.get("state"), country=a.get("country"))
    except Exception as e:
        logger.warning(f"[Geo] Reverse geocoding failed: {e}")
        return None  # don't cache failures
    if len(_CACHE) >= _CACHE_MAX:
        _CACHE.pop(next(iter(_CACHE)))
    _CACHE[key] = place
    return place

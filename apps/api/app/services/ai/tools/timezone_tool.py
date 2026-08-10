"""
TimezoneConvertTool — converts times between timezones.
Distinct from CurrentTimeTool which only returns the current local time.
Uses stdlib zoneinfo (Python 3.9+) and dateutil for fuzzy time parsing.
"""
from __future__ import annotations

import logging
import re
from datetime import datetime, date, time as dtime
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from app.services.ai.tools.base import BaseTool

logger = logging.getLogger(__name__)

# Common timezone aliases that users might speak naturally
_TZ_ALIASES: dict[str, str] = {
    "ist": "Asia/Kolkata",
    "est": "America/New_York",
    "edt": "America/New_York",
    "cst": "America/Chicago",
    "cdt": "America/Chicago",
    "mst": "America/Denver",
    "mdt": "America/Denver",
    "pst": "America/Los_Angeles",
    "pdt": "America/Los_Angeles",
    "gmt": "Etc/GMT",
    "utc": "UTC",
    "bst": "Europe/London",
    "cet": "Europe/Paris",
    "jst": "Asia/Tokyo",
    "cst china": "Asia/Shanghai",
    "aest": "Australia/Sydney",
    "nzst": "Pacific/Auckland",
    "msk": "Europe/Moscow",
    "gst": "Asia/Dubai",
    "eet": "Europe/Athens",
    "wet": "Europe/Lisbon",
    "sgt": "Asia/Singapore",
    "hkt": "Asia/Hong_Kong",
    "ict": "Asia/Bangkok",
    "pkst": "Asia/Karachi",
    "npt": "Asia/Kathmandu",
    "bdt": "Asia/Dhaka",
    "slt": "Asia/Colombo",
    "eat": "Africa/Nairobi",
    "wat": "Africa/Lagos",
}


def _resolve_tz(name: str) -> ZoneInfo:
    """Resolve a timezone name or alias to a ZoneInfo object."""
    n = name.strip().lower()
    # Check aliases first
    if n in _TZ_ALIASES:
        return ZoneInfo(_TZ_ALIASES[n])
    # Try direct IANA name (case-insensitive match)
    try:
        return ZoneInfo(name.strip())
    except ZoneInfoNotFoundError:
        pass
    # Try Title-case common patterns like "New York" → "America/New_York"
    title = name.strip().replace(" ", "_")
    for candidate in [f"America/{title}", f"Europe/{title}", f"Asia/{title}", f"Australia/{title}", f"Pacific/{title}", f"Africa/{title}"]:
        try:
            return ZoneInfo(candidate)
        except ZoneInfoNotFoundError:
            continue
    raise ZoneInfoNotFoundError(f"Unknown timezone: '{name}'. Use IANA names (e.g. 'America/New_York') or abbreviations (e.g. 'IST', 'PST').")


def _parse_time_string(time_str: str) -> dtime:
    """Parse a flexible time string like '3pm', '15:30', '3:30 PM' into a time object."""
    s = time_str.strip().upper()

    # Try dateutil first (handles the widest variety of formats)
    try:
        from dateutil import parser as dparser
        dt = dparser.parse(s, default=datetime(2000, 1, 1))
        return dt.time()
    except Exception:
        pass

    # Manual fallback — handles "3PM", "3:30PM", "3:30 PM", "15:30"
    match = re.match(r"^(\d{1,2})(?::(\d{2}))?\s*(AM|PM)?$", s)
    if match:
        hour = int(match.group(1))
        minute = int(match.group(2) or 0)
        period = match.group(3)
        if period == "PM" and hour != 12:
            hour += 12
        elif period == "AM" and hour == 12:
            hour = 0
        return dtime(hour % 24, minute)

    raise ValueError(f"Could not parse time: '{time_str}'. Use formats like '3pm', '15:30', '3:30 PM'.")


class TimezoneConvertTool(BaseTool):
    name = "timezone_convert"
    description = (
        "Convert a time from one timezone to another. "
        "Example: 'what time is it in Tokyo when it is 3pm in New York', 'convert 9am IST to PST'. "
        "Use this when the user mentions a specific time and wants it in a different timezone."
    )
    parameters_schema = {
        "type": "object",
        "properties": {
            "time": {
                "type": "string",
                "description": "The time to convert, e.g. '3pm', '15:30', '9:30 AM'."
            },
            "from_timezone": {
                "type": "string",
                "description": "Source timezone, e.g. 'IST', 'America/New_York', 'PST', 'UTC'."
            },
            "to_timezone": {
                "type": "string",
                "description": "Target timezone, e.g. 'JST', 'Europe/London', 'EST'. Defaults to local system timezone if omitted."
            }
        },
        "required": ["time", "from_timezone"]
    }

    async def execute(self, execution_context: dict, **kwargs) -> Any:
        try:
            time_str = str(kwargs.get("time", "")).strip()
            from_tz_str = str(kwargs.get("from_timezone", "")).strip()
            to_tz_str = str(kwargs.get("to_timezone", "")).strip()

            if not time_str:
                return {"status": "error", "message": "time is required."}
            if not from_tz_str:
                return {"status": "error", "message": "from_timezone is required."}

            parsed_time = _parse_time_string(time_str)
            from_tz = _resolve_tz(from_tz_str)

            # Build a datetime using today's date so DST is correctly accounted for
            today = date.today()
            source_dt = datetime(today.year, today.month, today.day, parsed_time.hour, parsed_time.minute, tzinfo=from_tz)

            # Resolve target timezone
            if to_tz_str:
                to_tz = _resolve_tz(to_tz_str)
            else:
                to_tz = datetime.now().astimezone().tzinfo  # system local

            target_dt = source_dt.astimezone(to_tz)

            return {
                "status": "success",
                "input": f"{source_dt.strftime('%I:%M %p')} {from_tz_str.upper()}",
                "output": f"{target_dt.strftime('%I:%M %p')} {to_tz_str.upper() if to_tz_str else 'local'}",
                "source_datetime": source_dt.isoformat(),
                "target_datetime": target_dt.isoformat(),
            }

        except ZoneInfoNotFoundError as e:
            return {"status": "error", "message": str(e)}
        except ValueError as e:
            return {"status": "error", "message": str(e)}
        except Exception as e:
            logger.error(f"TimezoneConvertTool error: {e}")
            return {"status": "error", "message": str(e)}

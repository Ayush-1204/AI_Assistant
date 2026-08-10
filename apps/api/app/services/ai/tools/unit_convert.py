"""
UnitConvertTool — converts between common measurement units deterministically.
Uses the 'pint' library if available, falls back to a hardcoded conversion table.
"""
from __future__ import annotations

import logging
from typing import Any

from app.services.ai.tools.base import BaseTool

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Lightweight fallback conversion table (from_unit -> (to SI factor, SI unit))
# SI units: metre, kilogram, kelvin, litre, m/s, m², bit, second
# ---------------------------------------------------------------------------
_CONVERSIONS: dict[str, tuple[float, str]] = {
    # Length → metre
    "m": (1.0, "length"), "metre": (1.0, "length"), "meter": (1.0, "length"),
    "km": (1000.0, "length"), "kilometre": (1000.0, "length"), "kilometer": (1000.0, "length"),
    "cm": (0.01, "length"), "centimetre": (0.01, "length"), "centimeter": (0.01, "length"),
    "mm": (0.001, "length"), "millimetre": (0.001, "length"), "millimeter": (0.001, "length"),
    "mi": (1609.344, "length"), "mile": (1609.344, "length"), "miles": (1609.344, "length"),
    "yd": (0.9144, "length"), "yard": (0.9144, "length"), "yards": (0.9144, "length"),
    "ft": (0.3048, "length"), "foot": (0.3048, "length"), "feet": (0.3048, "length"),
    "in": (0.0254, "length"), "inch": (0.0254, "length"), "inches": (0.0254, "length"),
    # Mass → kilogram
    "kg": (1.0, "mass"), "kilogram": (1.0, "mass"), "kilograms": (1.0, "mass"),
    "g": (0.001, "mass"), "gram": (0.001, "mass"), "grams": (0.001, "mass"),
    "mg": (1e-6, "mass"), "milligram": (1e-6, "mass"),
    "lb": (0.453592, "mass"), "lbs": (0.453592, "mass"), "pound": (0.453592, "mass"), "pounds": (0.453592, "mass"),
    "oz": (0.0283495, "mass"), "ounce": (0.0283495, "mass"), "ounces": (0.0283495, "mass"),
    "t": (1000.0, "mass"), "tonne": (1000.0, "mass"), "ton": (907.185, "mass"), "tons": (907.185, "mass"),
    # Volume → litre
    "l": (1.0, "volume"), "litre": (1.0, "volume"), "liter": (1.0, "volume"),
    "ml": (0.001, "volume"), "millilitre": (0.001, "volume"), "milliliter": (0.001, "volume"),
    "gal": (3.78541, "volume"), "gallon": (3.78541, "volume"), "gallons": (3.78541, "volume"),
    "qt": (0.946353, "volume"), "quart": (0.946353, "volume"),
    "pt": (0.473176, "volume"), "pint": (0.473176, "volume"),
    "cup": (0.236588, "volume"), "cups": (0.236588, "volume"),
    "tbsp": (0.0147868, "volume"), "tablespoon": (0.0147868, "volume"),
    "tsp": (0.00492892, "volume"), "teaspoon": (0.00492892, "volume"),
    # Speed → m/s
    "m/s": (1.0, "speed"), "mps": (1.0, "speed"),
    "km/h": (0.277778, "speed"), "kmh": (0.277778, "speed"), "kph": (0.277778, "speed"),
    "mph": (0.44704, "speed"), "knot": (0.514444, "speed"), "knots": (0.514444, "speed"),
    # Data → bit
    "bit": (1.0, "data"), "bits": (1.0, "data"),
    "byte": (8.0, "data"), "bytes": (8.0, "data"),
    "kb": (8192.0, "data"), "kilobyte": (8192.0, "data"), "kilobytes": (8192.0, "data"),
    "mb": (8388608.0, "data"), "megabyte": (8388608.0, "data"), "megabytes": (8388608.0, "data"),
    "gb": (8589934592.0, "data"), "gigabyte": (8589934592.0, "data"), "gigabytes": (8589934592.0, "data"),
    "tb": (8796093022208.0, "data"), "terabyte": (8796093022208.0, "data"), "terabytes": (8796093022208.0, "data"),
    # Time → second
    "s": (1.0, "time"), "sec": (1.0, "time"), "second": (1.0, "time"), "seconds": (1.0, "time"),
    "min": (60.0, "time"), "minute": (60.0, "time"), "minutes": (60.0, "time"),
    "h": (3600.0, "time"), "hr": (3600.0, "time"), "hour": (3600.0, "time"), "hours": (3600.0, "time"),
    "d": (86400.0, "time"), "day": (86400.0, "time"), "days": (86400.0, "time"),
    "wk": (604800.0, "time"), "week": (604800.0, "time"), "weeks": (604800.0, "time"),
    "mo": (2592000.0, "time"), "month": (2592000.0, "time"), "months": (2592000.0, "time"),
    "yr": (31536000.0, "time"), "year": (31536000.0, "time"), "years": (31536000.0, "time"),
}


def _convert_temperature(value: float, from_unit: str, to_unit: str) -> float:
    """Special-case temperature conversion (non-linear)."""
    # Normalise to Celsius first
    f = from_unit.lower().strip("° ")
    t = to_unit.lower().strip("° ")
    if f == t:
        return value
    # to Celsius
    if f in ("f", "fahrenheit"):
        celsius = (value - 32) * 5 / 9
    elif f in ("k", "kelvin"):
        celsius = value - 273.15
    elif f in ("c", "celsius", "centigrade"):
        celsius = value
    else:
        raise ValueError(f"Unknown temperature unit: {from_unit}")
    # from Celsius
    if t in ("f", "fahrenheit"):
        return celsius * 9 / 5 + 32
    elif t in ("k", "kelvin"):
        return celsius + 273.15
    elif t in ("c", "celsius", "centigrade"):
        return celsius
    else:
        raise ValueError(f"Unknown temperature unit: {to_unit}")


_TEMP_UNITS = {"c", "f", "k", "celsius", "fahrenheit", "kelvin", "centigrade"}


class UnitConvertTool(BaseTool):
    name = "unit_convert"
    description = (
        "Convert between measurement units: length, mass, temperature, volume, speed, data size, and time. "
        "Example: 'convert 100 miles to km', '32 fahrenheit to celsius', '5 GB to MB'."
    )
    parameters_schema = {
        "type": "object",
        "properties": {
            "value": {
                "type": "number",
                "description": "The numeric value to convert."
            },
            "from_unit": {
                "type": "string",
                "description": "The unit to convert FROM, e.g. 'miles', 'kg', 'fahrenheit', 'GB'."
            },
            "to_unit": {
                "type": "string",
                "description": "The unit to convert TO, e.g. 'km', 'lbs', 'celsius', 'MB'."
            }
        },
        "required": ["value", "from_unit", "to_unit"]
    }

    async def execute(self, execution_context: dict, **kwargs) -> Any:
        try:
            value = float(kwargs.get("value", 0))
            from_unit = str(kwargs.get("from_unit", "")).strip().lower()
            to_unit = str(kwargs.get("to_unit", "")).strip().lower()

            # Temperature is a special case
            if from_unit.strip("° ") in _TEMP_UNITS or to_unit.strip("° ") in _TEMP_UNITS:
                result = _convert_temperature(value, from_unit, to_unit)
                return {"status": "success", "result": round(result, 6), "from": f"{value} {from_unit}", "to": f"{round(result, 6)} {to_unit}"}

            # Try pint first
            try:
                import pint
                ureg = pint.UnitRegistry()
                q = value * ureg(from_unit)
                converted = q.to(to_unit)
                result = round(converted.magnitude, 6)
                return {"status": "success", "result": result, "from": f"{value} {from_unit}", "to": f"{result} {to_unit}"}
            except ImportError:
                pass
            except Exception:
                pass  # Fall through to hardcoded table

            # Fallback to hardcoded table
            if from_unit not in _CONVERSIONS:
                return {"status": "error", "message": f"Unknown unit: '{from_unit}'. Please try a standard abbreviation like 'km', 'lbs', 'F'."}
            if to_unit not in _CONVERSIONS:
                return {"status": "error", "message": f"Unknown unit: '{to_unit}'. Please try a standard abbreviation like 'km', 'lbs', 'F'."}

            from_factor, from_category = _CONVERSIONS[from_unit]
            to_factor, to_category = _CONVERSIONS[to_unit]

            if from_category != to_category:
                return {"status": "error", "message": f"Cannot convert '{from_unit}' ({from_category}) to '{to_unit}' ({to_category}) — incompatible unit types."}

            result = round(value * from_factor / to_factor, 6)
            return {"status": "success", "result": result, "from": f"{value} {from_unit}", "to": f"{result} {to_unit}"}

        except Exception as e:
            logger.error(f"UnitConvertTool error: {e}")
            return {"status": "error", "message": str(e)}

"""
RandomChoiceTool — coin flip, dice roll, random picker.
Pure Python stdlib — no external dependencies.
"""
from __future__ import annotations

import random
import logging
from typing import Any

from app.services.ai.tools.base import BaseTool

logger = logging.getLogger(__name__)


class RandomChoiceTool(BaseTool):
    name = "random_choice"
    description = (
        "Make a random choice: flip a coin, roll a dice, or pick randomly from a list of options. "
        "Examples: 'flip a coin', 'roll a d20', 'pick one of pizza, sushi, or tacos'."
    )
    parameters_schema = {
        "type": "object",
        "properties": {
            "action": {
                "type": "string",
                "enum": ["coin_flip", "dice_roll", "pick_from_list"],
                "description": "The type of random action: 'coin_flip', 'dice_roll', or 'pick_from_list'."
            },
            "choices": {
                "type": "array",
                "items": {"type": "string"},
                "description": "List of options to pick from. Required for 'pick_from_list'."
            },
            "sides": {
                "type": "integer",
                "description": "Number of sides on the dice. Defaults to 6. Use 20 for a d20, 100 for percentile, etc.",
                "default": 6
            },
            "count": {
                "type": "integer",
                "description": "Number of dice to roll. Defaults to 1.",
                "default": 1
            }
        },
        "required": ["action"]
    }

    async def execute(self, execution_context: dict, **kwargs) -> Any:
        action = str(kwargs.get("action", "coin_flip")).lower().strip()

        try:
            if action == "coin_flip":
                result = random.choice(["Heads", "Tails"])
                return {
                    "status": "success",
                    "action": "coin_flip",
                    "result": result,
                    "message": f"🪙 The coin landed on **{result}**!"
                }

            elif action == "dice_roll":
                sides = max(2, int(kwargs.get("sides", 6)))
                count = max(1, min(int(kwargs.get("count", 1)), 100))  # cap at 100 dice
                rolls = [random.randint(1, sides) for _ in range(count)]
                total = sum(rolls)
                if count == 1:
                    return {
                        "status": "success",
                        "action": "dice_roll",
                        "sides": sides,
                        "result": rolls[0],
                        "message": f"🎲 Rolled a d{sides}: **{rolls[0]}**"
                    }
                else:
                    return {
                        "status": "success",
                        "action": "dice_roll",
                        "sides": sides,
                        "count": count,
                        "rolls": rolls,
                        "total": total,
                        "message": f"🎲 Rolled {count}d{sides}: {rolls} (Total: **{total}**)"
                    }

            elif action == "pick_from_list":
                choices = kwargs.get("choices", [])
                # Also handle if choices was passed as a comma-separated string
                if isinstance(choices, str):
                    choices = [c.strip() for c in choices.split(",") if c.strip()]
                if not choices:
                    return {"status": "error", "message": "choices list is required for pick_from_list. Provide a list of options."}
                picked = random.choice(choices)
                return {
                    "status": "success",
                    "action": "pick_from_list",
                    "options": choices,
                    "result": picked,
                    "message": f"🎯 Randomly picked: **{picked}**"
                }

            else:
                return {"status": "error", "message": f"Unknown action '{action}'. Use 'coin_flip', 'dice_roll', or 'pick_from_list'."}

        except Exception as e:
            logger.error(f"RandomChoiceTool error: {e}")
            return {"status": "error", "message": str(e)}

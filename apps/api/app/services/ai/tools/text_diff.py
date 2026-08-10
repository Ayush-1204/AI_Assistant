"""
TextDiffTool — compare two pieces of text and show the differences.
Uses stdlib difflib — no external dependencies.
"""
from __future__ import annotations

import difflib
import logging
from typing import Any

from app.services.ai.tools.base import BaseTool

logger = logging.getLogger(__name__)


class TextDiffTool(BaseTool):
    name = "text_diff"
    description = (
        "Compare two pieces of text and show what changed between them. "
        "Returns a summary (lines added/removed) or a full unified diff. "
        "Examples: 'what changed between these two versions', 'show the diff', 'compare these two paragraphs'."
    )
    parameters_schema = {
        "type": "object",
        "properties": {
            "text_a": {
                "type": "string",
                "description": "The original (old) text."
            },
            "text_b": {
                "type": "string",
                "description": "The new (updated) text to compare against."
            },
            "mode": {
                "type": "string",
                "enum": ["summary", "unified", "word"],
                "description": "'summary' gives a plain-English change count (default), 'unified' gives a full diff patch, 'word' gives a word-level inline diff.",
                "default": "summary"
            },
            "label_a": {
                "type": "string",
                "description": "Optional label for text_a, e.g. 'Version 1'.",
                "default": "Original"
            },
            "label_b": {
                "type": "string",
                "description": "Optional label for text_b, e.g. 'Version 2'.",
                "default": "Updated"
            }
        },
        "required": ["text_a", "text_b"]
    }

    async def execute(self, execution_context: dict, **kwargs) -> Any:
        text_a = str(kwargs.get("text_a", ""))
        text_b = str(kwargs.get("text_b", ""))
        mode = str(kwargs.get("mode", "summary")).lower().strip()
        label_a = str(kwargs.get("label_a", "Original"))
        label_b = str(kwargs.get("label_b", "Updated"))

        if not text_a and not text_b:
            return {"status": "error", "message": "Both text_a and text_b are required."}

        lines_a = text_a.splitlines(keepends=True)
        lines_b = text_b.splitlines(keepends=True)

        try:
            if mode == "unified":
                diff_lines = list(difflib.unified_diff(
                    lines_a, lines_b,
                    fromfile=label_a, tofile=label_b,
                    lineterm=""
                ))
                if not diff_lines:
                    return {"status": "success", "mode": "unified", "identical": True, "diff": "", "message": "The two texts are identical — no differences found."}
                return {
                    "status": "success",
                    "mode": "unified",
                    "identical": False,
                    "diff": "\n".join(diff_lines)
                }

            elif mode == "word":
                # Word-level diff using SequenceMatcher on word tokens
                words_a = text_a.split()
                words_b = text_b.split()
                matcher = difflib.SequenceMatcher(None, words_a, words_b)
                result_parts = []
                for opcode, a0, a1, b0, b1 in matcher.get_opcodes():
                    if opcode == "equal":
                        result_parts.append(" ".join(words_a[a0:a1]))
                    elif opcode == "replace":
                        result_parts.append(f"[-{' '.join(words_a[a0:a1])}-]")
                        result_parts.append(f"[+{' '.join(words_b[b0:b1])}+]")
                    elif opcode == "delete":
                        result_parts.append(f"[-{' '.join(words_a[a0:a1])}-]")
                    elif opcode == "insert":
                        result_parts.append(f"[+{' '.join(words_b[b0:b1])}+]")
                identical = text_a == text_b
                return {
                    "status": "success",
                    "mode": "word",
                    "identical": identical,
                    "diff": " ".join(result_parts),
                    "message": "Words in [-brackets-] were removed; words in [+brackets+] were added."
                }

            else:  # summary (default)
                if text_a == text_b:
                    return {"status": "success", "mode": "summary", "identical": True, "message": "The two texts are identical — no differences found."}

                added = sum(1 for line in difflib.ndiff(lines_a, lines_b) if line.startswith("+ "))
                removed = sum(1 for line in difflib.ndiff(lines_a, lines_b) if line.startswith("- "))

                ratio = difflib.SequenceMatcher(None, text_a, text_b).ratio()
                similarity_pct = round(ratio * 100, 1)

                parts = []
                if added:
                    parts.append(f"{added} line{'s' if added != 1 else ''} added")
                if removed:
                    parts.append(f"{removed} line{'s' if removed != 1 else ''} removed")
                change_desc = " and ".join(parts) if parts else "content changed"

                return {
                    "status": "success",
                    "mode": "summary",
                    "identical": False,
                    "lines_added": added,
                    "lines_removed": removed,
                    "similarity_percent": similarity_pct,
                    "message": f"Texts differ: {change_desc}. Overall similarity: {similarity_pct}%."
                }

        except Exception as e:
            logger.error(f"TextDiffTool error: {e}")
            return {"status": "error", "message": str(e)}

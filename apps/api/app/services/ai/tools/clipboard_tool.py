"""
ClipboardTool — read from or write to the system clipboard.
Uses pyperclip (cross-platform). Falls back to Windows ctypes if not installed.
"""
from __future__ import annotations

import logging
from typing import Any

from app.services.ai.tools.base import BaseTool

logger = logging.getLogger(__name__)


def _clipboard_read() -> str:
    """Read text from the system clipboard."""
    try:
        import pyperclip
        return pyperclip.paste() or ""
    except ImportError:
        pass
    # Windows fallback via ctypes
    try:
        import ctypes
        import ctypes.wintypes
        CF_UNICODETEXT = 13
        user32 = ctypes.WinDLL("user32", use_last_error=True)
        if user32.OpenClipboard(None):
            try:
                handle = user32.GetClipboardData(CF_UNICODETEXT)
                if handle:
                    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
                    ptr = kernel32.GlobalLock(handle)
                    if ptr:
                        try:
                            return ctypes.wstring_at(ptr)
                        finally:
                            kernel32.GlobalUnlock(handle)
            finally:
                user32.CloseClipboard()
        return ""
    except Exception as e:
        raise RuntimeError(f"Cannot read clipboard: {e}. Install pyperclip: pip install pyperclip")


def _clipboard_write(text: str) -> None:
    """Write text to the system clipboard."""
    try:
        import pyperclip
        pyperclip.copy(text)
        return
    except ImportError:
        pass
    # Windows fallback via ctypes
    try:
        import ctypes
        import ctypes.wintypes
        CF_UNICODETEXT = 13
        GMEM_MOVEABLE = 0x0002
        user32 = ctypes.WinDLL("user32", use_last_error=True)
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        encoded = (text + "\0").encode("utf-16-le")
        handle = kernel32.GlobalAlloc(GMEM_MOVEABLE, len(encoded))
        ptr = kernel32.GlobalLock(handle)
        ctypes.memmove(ptr, encoded, len(encoded))
        kernel32.GlobalUnlock(handle)
        if user32.OpenClipboard(None):
            user32.EmptyClipboard()
            user32.SetClipboardData(CF_UNICODETEXT, handle)
            user32.CloseClipboard()
    except Exception as e:
        raise RuntimeError(f"Cannot write clipboard: {e}. Install pyperclip: pip install pyperclip")


class ClipboardTool(BaseTool):
    name = "clipboard"
    description = (
        "Read from or write to the system clipboard. "
        "Use 'read' to get what's currently copied, 'write' to copy new text. "
        "Examples: 'what's on my clipboard', 'copy this address to clipboard'."
    )
    parameters_schema = {
        "type": "object",
        "properties": {
            "action": {
                "type": "string",
                "enum": ["read", "write"],
                "description": "'read' to get clipboard contents, 'write' to set clipboard contents."
            },
            "text": {
                "type": "string",
                "description": "The text to write to the clipboard. Required only when action is 'write'."
            }
        },
        "required": ["action"]
    }

    async def execute(self, execution_context: dict, **kwargs) -> Any:
        action = str(kwargs.get("action", "read")).lower().strip()
        text = kwargs.get("text", "")

        try:
            if action == "read":
                content = _clipboard_read()
                if content:
                    return {"status": "success", "action": "read", "content": content}
                else:
                    return {"status": "success", "action": "read", "content": "", "message": "Clipboard is empty."}

            elif action == "write":
                if not text:
                    return {"status": "error", "message": "text is required for write action."}
                _clipboard_write(str(text))
                # Truncate for display if very long
                preview = str(text)[:80] + ("..." if len(str(text)) > 80 else "")
                return {"status": "success", "action": "write", "message": f"Copied to clipboard: '{preview}'"}

            else:
                return {"status": "error", "message": f"Unknown action '{action}'. Use 'read' or 'write'."}

        except RuntimeError as e:
            return {"status": "error", "message": str(e)}
        except Exception as e:
            logger.error(f"ClipboardTool error: {e}")
            return {"status": "error", "message": str(e)}

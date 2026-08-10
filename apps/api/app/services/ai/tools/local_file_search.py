"""
LocalFileSearchTool — search the local filesystem by filename pattern or extension.
Pairs naturally with AppLauncherTool and ComputerControlTool.
Pure stdlib — no external dependencies.
"""
from __future__ import annotations

import fnmatch
import logging
import os
from pathlib import Path
from typing import Any

from app.services.ai.tools.base import BaseTool

logger = logging.getLogger(__name__)

# Directories to always skip (avoid crawling system internals)
_SKIP_DIRS = {
    "__pycache__", ".git", "node_modules", "$Recycle.Bin", "Windows",
    "System32", "SysWOW64", "ProgramData", "AppData",
}


class LocalFileSearchTool(BaseTool):
    name = "local_file_search"
    description = (
        "Search for files on the local filesystem by filename or extension. "
        "Examples: 'find the project report PDF', 'find all mp3 files in Downloads', 'where is my resume'. "
        "Returns a list of matching file paths."
    )
    parameters_schema = {
        "type": "object",
        "properties": {
            "query": {
                "type": "string",
                "description": "Filename or keyword to search for, e.g. 'resume', 'project report', 'notes'."
            },
            "directory": {
                "type": "string",
                "description": "Directory to search in. Defaults to the user's home directory (~). You can also use special names like 'Desktop', 'Downloads', 'Documents'."
            },
            "extension": {
                "type": "string",
                "description": "Filter by file extension, e.g. '.pdf', '.mp3', '.docx'. Include the dot."
            },
            "max_results": {
                "type": "integer",
                "description": "Maximum number of results to return. Defaults to 10.",
                "default": 10
            }
        },
        "required": ["query"]
    }

    async def execute(self, execution_context: dict, **kwargs) -> Any:
        query = str(kwargs.get("query", "")).strip()
        directory = str(kwargs.get("directory", "")).strip()
        extension = str(kwargs.get("extension", "")).strip().lower()
        max_results = int(kwargs.get("max_results", 10))

        if not query and not extension:
            return {"status": "error", "message": "query is required."}

        # Resolve search directory
        home = Path.home()
        if not directory:
            search_root = home
        else:
            # Handle friendly names
            friendly = directory.strip().lower()
            friendly_map = {
                "desktop": home / "Desktop",
                "downloads": home / "Downloads",
                "documents": home / "Documents",
                "music": home / "Music",
                "pictures": home / "Pictures",
                "videos": home / "Videos",
            }
            if friendly in friendly_map:
                search_root = friendly_map[friendly]
            else:
                search_root = Path(directory).expanduser()

        if not search_root.exists():
            return {"status": "error", "message": f"Directory not found: {search_root}"}

        # Build the glob pattern
        if query:
            pattern = f"*{query}*"
        else:
            pattern = "*"

        matches: list[str] = []

        try:
            for root, dirs, files in os.walk(str(search_root)):
                # Skip system/hidden directories
                dirs[:] = [d for d in dirs if d not in _SKIP_DIRS and not d.startswith(".")]

                for filename in files:
                    # Extension filter
                    if extension and not filename.lower().endswith(extension):
                        continue
                    # Name match
                    if fnmatch.fnmatch(filename.lower(), pattern.lower()):
                        matches.append(os.path.join(root, filename))
                        if len(matches) >= max_results:
                            break

                if len(matches) >= max_results:
                    break

        except PermissionError:
            pass  # Skip inaccessible directories silently
        except Exception as e:
            logger.error(f"LocalFileSearchTool walk error: {e}")

        if not matches:
            return {
                "status": "success",
                "found": 0,
                "message": f"No files matching '{query}'{f' with extension {extension}' if extension else ''} found in {search_root}.",
                "results": []
            }

        return {
            "status": "success",
            "found": len(matches),
            "search_root": str(search_root),
            "results": matches,
            "truncated": len(matches) >= max_results
        }

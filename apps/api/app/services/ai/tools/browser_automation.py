import logging
import asyncio
import webbrowser
from typing import ClassVar, Dict, Any

from app.services.ai.tools.base import BaseTool

logger = logging.getLogger(__name__)

class BrowserAutomationTool(BaseTool):
    name = "browser_automation"
    description = "Launch local desktop browser interactions. Use ONLY when the user explicitly wants to OPEN a website or media on their screen (e.g., 'open youtube', 'open wiki'). DO NOT use this tool to retrieve information or answer questions (use web_search or wikipedia tools instead)."
    parameters_schema = {
        "type": "object",
        "properties": {
            "action": {
                "type": "string",
                "description": "Action to take. Allowed: 'open_url', 'play_youtube', 'play_yt_music', 'play_spotify', 'search_google', 'open_maps', 'play_video_stream', 'search_amazon', 'open_wikipedia', 'search_github', 'search_reddit', 'search_twitter'.",
                "enum": ["open_url", "play_youtube", "play_yt_music", "play_spotify", "search_google", "open_maps", "play_video_stream", "search_amazon", "open_wikipedia", "search_github", "search_reddit", "search_twitter"]
            },
            "query": {
                "type": "string",
                "description": "The URL to open, or the search term for YouTube/Spotify."
            }
        },
        "required": ["action", "query"]
    }

    async def execute(self, execution_context: dict, **kwargs) -> Any:
        action = str(kwargs.get("action", "")).lower()
        query = str(kwargs.get("query", ""))
        
        # Handle generic arguments from abstract UpfrontPlanner
        kwargs_str = str(kwargs).lower()
        if not query:
             if kwargs.get("url"):
                 query = str(kwargs.get("url"))
             elif kwargs.get("track"):
                 query = f"{kwargs.get('track')} {kwargs.get('artist', '')}".strip()
             
        if action not in ["open_url", "play_youtube", "play_yt_music", "play_spotify", "search_google", "open_maps", "play_video_stream", "search_amazon", "open_wikipedia", "search_github", "search_reddit", "search_twitter"]:
            if "youtube music" in kwargs_str or "yt music" in kwargs_str:
                action = "play_yt_music"
            elif "youtube" in kwargs_str:
                action = "play_youtube"
            elif "spotify" in kwargs_str:
                action = "play_spotify"
            elif "netflix" in kwargs_str or "prime" in kwargs_str or "movie" in kwargs_str:
                action = "play_video_stream"
            elif "map" in kwargs_str or "directions" in kwargs_str:
                action = "open_maps"
            elif "amazon" in kwargs_str or "buy" in kwargs_str or "shop" in kwargs_str:
                action = "search_amazon"
            elif "wikipedia" in kwargs_str or "wiki" in kwargs_str:
                action = "open_wikipedia"
            elif "github" in kwargs_str or "repo" in kwargs_str:
                action = "search_github"
            elif "reddit" in kwargs_str or "subreddit" in kwargs_str:
                action = "search_reddit"
            elif "twitter" in kwargs_str or "tweet" in kwargs_str:
                action = "search_twitter"
            elif "google" in kwargs_str or "search" in kwargs_str:
                action = "search_google"
            elif "http" in query or "www" in query:
                action = "open_url"
            else:
                action = "play_youtube"  # default fallback for media queries
        
        # We use sync webbrowser natively on Windows default browser without blocking thread too much
        try:
            if action == "open_url":
                if not query: return {"status": "error", "message": "query required"}
                if not query.startswith("http"):
                    query = f"https://{query}"
                webbrowser.open(query)
                return {"status": "success", "message": f"Opened {query} in default browser."}

            elif action == "play_youtube":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                import httpx
                import re
                
                search_url = f"https://www.youtube.com/results?search_query={urllib.parse.quote(query)}"
                url = search_url
                try:
                    async with httpx.AsyncClient(timeout=5.0) as client:
                        res = await client.get(search_url, headers={'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'})
                        match = re.search(r'watch\?v=([a-zA-Z0-9_-]{11})', res.text)
                        if match:
                            url = f"https://www.youtube.com/watch?v={match.group(1)}"
                except Exception as e:
                    logger.warning(f"Failed to extract direct YouTube video ID: {e}")
                    
                webbrowser.open(url)
                return {"status": "success", "message": f"Playing {query} on YouTube"}
                
            elif action == "play_yt_music":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                import httpx
                import re
                
                url = f"https://music.youtube.com/search?q={urllib.parse.quote(query)}"
                try:
                    search_url = f"https://www.youtube.com/results?search_query={urllib.parse.quote(query)}"
                    async with httpx.AsyncClient(timeout=5.0) as client:
                        res = await client.get(search_url, headers={'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'})
                        match = re.search(r'watch\?v=([a-zA-Z0-9_-]{11})', res.text)
                        if match:
                            url = f"https://music.youtube.com/watch?v={match.group(1)}"
                except Exception as e:
                    logger.warning(f"Failed to extract direct YT Music video ID: {e}")
                    
                webbrowser.open(url)
                return {"status": "success", "message": f"Playing {query} on YouTube Music"}
                
            elif action == "play_spotify":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                import httpx
                import re
                
                url = f"https://open.spotify.com/search/{urllib.parse.quote(query)}"
                try:
                    ddg_url = f"https://html.duckduckgo.com/html/?q=site:open.spotify.com/track+{urllib.parse.quote(query)}"
                    async with httpx.AsyncClient(timeout=5.0) as client:
                        res = await client.get(ddg_url, headers={'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'})
                        match = re.search(r'open\.spotify\.com/track/([a-zA-Z0-9]+)', res.text)
                        if match:
                            url = f"spotify:track:{match.group(1)}"
                except Exception as e:
                    logger.warning(f"Failed to extract direct Spotify track ID: {e}")
                    
                webbrowser.open(url)
                return {"status": "success", "message": f"Playing {query} on Spotify"}
                
            elif action == "search_google":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                url = f"https://www.google.com/search?q={urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Searched Google for {query}"}
                
            elif action == "open_maps":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                url = f"https://www.google.com/maps/search/{urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Opened Google Maps for {query}"}
                
            elif action == "play_video_stream":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                # Default to Netflix search since we don't know the exact platform
                url = f"https://www.netflix.com/search?q={urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Searching for video stream {query}"}
                
            elif action == "search_amazon":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                url = f"https://www.amazon.com/s?k={urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Searching Amazon for {query}"}

            elif action == "open_wikipedia":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                url = f"https://en.wikipedia.org/wiki/Special:Search?search={urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Opening Wikipedia for {query}"}

            elif action == "search_github":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                url = f"https://github.com/search?q={urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Searching GitHub for {query}"}

            elif action == "search_reddit":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                url = f"https://www.reddit.com/search/?q={urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Searching Reddit for {query}"}

            elif action == "search_twitter":
                if not query: return {"status": "error", "message": "query required"}
                import urllib.parse
                url = f"https://twitter.com/search?q={urllib.parse.quote(query)}"
                webbrowser.open(url)
                return {"status": "success", "message": f"Searching Twitter for {query}"}

            else:
                return {"status": "error", "message": "Invalid browser action."}

        except Exception as e:
            logger.error(f"BrowserAutomationTool error: {e}")
            return {"status": "error", "message": str(e)}

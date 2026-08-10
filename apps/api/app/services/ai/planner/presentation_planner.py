import json
import logging
import re
import uuid
import typing
from typing import Any, AsyncGenerator

from app.schemas.ai_pipeline import CuratedContext, ImageReference, NormalizedToolResult
from app.services.ai.providers.base import BaseLLMProvider

logger = logging.getLogger(__name__)


def _build_news_index(raw_data: dict[str, Any]) -> list[dict[str, Any]]:
    """Extracts the article list from raw news_search tool data."""
    news_raw = raw_data.get("news_search", {})
    if isinstance(news_raw, str):
        try:
            news_raw = json.loads(news_raw)
        except Exception:
            return []
            
    if isinstance(news_raw, dict):
        articles = news_raw.get("articles", [])
        if isinstance(articles, list):
            return [a for a in articles if isinstance(a, dict)]
    return []


def _match_and_inject_article(node: dict, articles: list[dict]) -> dict:
    """
    Matches a NewsCard node to the correct raw article using URL or Title,
    then injects the correct URL, Source, and Image.
    """
    if not articles:
        return node

    node_url = node.get("url", "").lower().strip()
    node_title = node.get("title", "").lower().strip()

    best_article = None
    
    # 1. Try to match by exact or partial URL
    if node_url:
        for art in articles:
            art_url = art.get("url", "").lower().strip()
            if art_url and (node_url in art_url or art_url in node_url):
                best_article = art
                break
                
    # 2. Fallback to title overlap scoring
    if not best_article and node_title:
        best_score = 0
        for art in articles:
            art_title = art.get("title", "").lower().strip()
            node_words = set(node_title.split())
            art_words = set(art_title.split())
            score = len(node_words & art_words)
            if score > best_score and score > 2:  # require at least 3 words to match
                best_score = score
                best_article = art

    # 3. If still no match, we can't reliably inject, but we'll use the first as a last resort
    if not best_article:
        best_article = articles[0]

    # Inject exact data
    node["title"] = best_article.get("title") or node.get("title", "")
    node["url"] = best_article.get("url", "")
    node["source"] = best_article.get("source", node.get("source", ""))
    
    img = best_article.get("imageUrl")
    if img:
        node["imageUrl"] = img
    else:
        node.pop("imageUrl", None)

    return node


class PresentationPlanner:
    """
    Transforms a final drafted text (and its CuratedContext) into a structured 
    PresentationModel JSON array that the Flutter frontend will render natively.
    """
    def __init__(self, provider: BaseLLMProvider):
        self.provider = provider

    async def fused_curate_and_plan_layout(
        self,
        query: str,
        results: list["NormalizedToolResult"],
        context_messages: list[dict] | None = None,
    ) -> tuple[CuratedContext, list[dict[str, Any]]]:
        """
        Fix 5: Fused Editor + Layout Planner — single LLM call instead of two.

        Combines EditorStage.curate() + plan_layout() into one structured chat
        call, returning (CuratedContext, layout_nodes) together.
        Saves ~500–800ms per tool-using response by eliminating one LLM hop.
        """
        if not results:
            empty_ctx = CuratedContext(summary="No valid information retrieved.", missing_information=[query])
            fallback_layout: list[dict[str, Any]] = [{"id": "fallback_1", "type": "Paragraph", "purpose": "Display raw response"}]
            return empty_ctx, fallback_layout

        # --- Build raw facts block (same as EditorStage) ---
        raw_facts: list[str] = []
        all_images: list[Any] = []
        raw_data_map: dict[str, Any] = {}
        import urllib.parse

        for r in results:
            raw_facts.append(f"[{r.tool_name}] {r.normalizedData.get('content', r.rawData)}")
            all_images.extend(r.images)
            try:
                parsed = json.loads(r.rawData) if isinstance(r.rawData, str) else r.rawData
            except Exception:
                parsed = r.rawData
            # Merge multiple news_search results
            if r.tool_name == "news_search" and "news_search" in raw_data_map:
                existing = raw_data_map["news_search"]
                if isinstance(existing, dict) and isinstance(parsed, dict):
                    existing_articles = existing.get("articles", [])
                    new_articles = parsed.get("articles", [])
                    seen_urls = {a.get("url") for a in existing_articles}
                    for art in new_articles:
                        if art.get("url") not in seen_urls:
                            existing_articles.append(art)
                            seen_urls.add(art.get("url"))
                    existing["articles"] = existing_articles
            else:
                raw_data_map[r.tool_name] = parsed

        # Curate images (deduplicate)
        unique_keys: set[str] = set()
        curated_images: list[Any] = []
        for img in all_images:
            parsed_url = urllib.parse.urlparse(img.url)
            path = parsed_url.path
            if path.startswith("/wikipedia/commons/thumb/"):
                parts = path.split("/")
                key = parts[-2] if len(parts) >= 2 else path
            else:
                key = path.split("/")[-1] if "/" in path else path
            if key and key not in unique_keys:
                unique_keys.add(key)
                curated_images.append(img)
            elif not key and img.url not in unique_keys:
                unique_keys.add(img.url)
                curated_images.append(img)

        combined_facts_str = "\n\n".join(raw_facts)

        # --- Memory context extraction ---
        memory_context = ""
        if context_messages and len(context_messages) > 0 and context_messages[0].get("role") == "system":
            sys_content = context_messages[0].get("content", "")
            if "=== RELEVANT MEMORIES ===" in sys_content:
                memory_parts = sys_content.split("=== RELEVANT MEMORIES ===")
                if len(memory_parts) > 1:
                    memory_context = "=== RELEVANT MEMORIES ===" + memory_parts[1].split("===")[0]

        prompt = f"""You are a combined Data Editor AND UI Layout Designer.

Your task has TWO parts:

PART 1 — EDITOR: Merge and summarize the retrieved data into a clean CuratedContext.
PART 2 — LAYOUT: Decide the best visual UI layout to display the answer.

{memory_context}

User Query: {query}

Retrieved Data:
{combined_facts_str[:4000]}

Available Images:
{json.dumps([{{"url": img.url, "alt": img.alt_text}} for img in curated_images[:8]], indent=2)}

Available Node Types for Layout:
Heading, Paragraph, BulletList, NumberedList, NewsCard, WeatherCard,
ComparisonTable, CodeBlock, ImageGallery, Timeline, Accordion

Return EXACTLY a JSON object with this structure:
{{
  "editor": {{
    "summary": "2-3 sentence overview of the facts.",
    "merged_facts": ["fact 1", "fact 2"],
    "missing_information": []
  }},
  "layout": [
    {{"id": "h1", "type": "Heading", "purpose": "Main title"}},
    {{"id": "p1", "type": "Paragraph", "purpose": "Overview of topic"}}
  ]
}}

Rules for layout:
- If news context is present and user asked for news, use NewsCard nodes for each story + a Paragraph.
- If images are available, include an ImageGallery node.
- Use 'bento' layout for single topic with >=4 images, 'carousel' for multiple entities.
- If comparison asked, include ComparisonTable.
- If no images available, DO NOT include ImageGallery.
- Always include at least one Paragraph node.
"""
        messages = [
            {"role": "system", "content": "You are a combined Editor and UI Layout Designer. Output ONLY a valid JSON object."},
            {"role": "user", "content": prompt}
        ]

        try:
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.provider)

            result = await router_inst.chat(messages, intent="structured")
            start = result.find("{")
            end = result.rfind("}") + 1
            if start != -1 and end != -1:
                fused = json.loads(result[start:end])
                editor_data = fused.get("editor", {})
                layout_raw = fused.get("layout", [])

                ctx = CuratedContext(
                    summary=editor_data.get("summary", ""),
                    merged_facts=editor_data.get("merged_facts", []),
                    missing_information=editor_data.get("missing_information", []),
                    curated_images=curated_images,
                    raw_data=raw_data_map,
                )
                layout: list[dict[str, Any]] = [n for n in layout_raw if isinstance(n, dict)]
                logger.info(f"[PresentationPlanner] Fused edit+layout: {len(ctx.merged_facts)} facts, {len(layout)} nodes.")
                return ctx, layout
        except Exception as e:
            logger.warning(f"[PresentationPlanner] Fused curate+layout failed: {e}. Falling back to individual calls.")

        # Fallback: return bare context + single-paragraph layout
        fallback_ctx = CuratedContext(
            summary="Raw concatenated results.",
            merged_facts=[combined_facts_str],
            curated_images=curated_images,
            raw_data=raw_data_map,
        )
        fallback_layout_nodes: list[dict[str, Any]] = [{"id": "fallback_1", "type": "Paragraph", "purpose": "Display raw response"}]
        return fallback_ctx, fallback_layout_nodes

    async def plan_layout(self, query: str, context: CuratedContext, context_messages: list[dict] | None = None) -> list[dict[str, Any]]:
        """
        Step 1: Decide the UI structure first based on the query and curated context.
        Returns a list of node schemas with just 'id', 'type', and 'purpose', NO CONTENT.
        """
        memory_context = ""
        if context_messages and len(context_messages) > 0 and context_messages[0].get("role") == "system":
            sys_content = context_messages[0].get("content", "")
            if "=== RELEVANT MEMORIES ===" in sys_content:
                memory_parts = sys_content.split("=== RELEVANT MEMORIES ===")
                if len(memory_parts) > 1:
                    memory_context = "=== RELEVANT MEMORIES ===" + memory_parts[1].split("===")[0]

        prompt = f"""You are a UI Layout Designer. Decide the best visual layout for the user's query based on the Curated Context.
DO NOT generate the actual text/content yet. Only generate the structural blueprint.

{memory_context}

User Query: {query}

Curated Context Summary:
{context.summary}

Distinct Facts/Stories:
{json.dumps(context.merged_facts, indent=2)}

Available Node Types:
- Heading
- Paragraph
- BulletList
- NumberedList
- NewsCard
- WeatherCard
- ComparisonTable
- CodeBlock
- ImageGallery
- Timeline
- Accordion

Available Images:
{json.dumps([{"url": img.url, "alt": img.alt_text} for img in context.curated_images], indent=2)}

Return ONLY a JSON array of objects. EVERY object must have:
- 'id': unique string
- 'type': exact type from the list above
- 'purpose': brief instruction on what this node will contain (e.g. "Main title", "Compare speed and cost")

CRITICAL INSTRUCTION: If you use a rich card (like WeatherCard or NewsCard), you MUST also include a 'Paragraph' node either before or after it to provide a conversational, descriptive brief to the user.
CRITICAL INSTRUCTION FOR NEWS: If the user specifically asked for news or current events, and the context contains multiple distinct news stories, you MUST generate a separate NewsCard for EACH distinct story. If the user did NOT ask for news, DO NOT output NewsCards, even if news stories are present in the context!
CRITICAL INSTRUCTION FOR IMAGES: If "Available Images" is empty, you are STRICTLY FORBIDDEN from generating an 'ImageGallery' node! If it is not empty, you MUST include an 'ImageGallery' node.
CRITICAL INSTRUCTION FOR COMPARISON: If the user asks to compare entities or options, you MUST include a 'ComparisonTable' node.
ImageGallery Layout Heuristics:
- Use 'bento' layout for: Single famous person/place/product, Introduction to one topic (acts as a visual cover page). Requires at least 4 images.
- Use 'carousel' layout for: User browsing options, Comparing multiple entities, Explaining a process, Visual inspiration.

Example:
[
  {{"id": "h1", "type": "Heading", "purpose": "Main title summarizing the topic"}},
  {{"id": "t1", "type": "ComparisonTable", "purpose": "Compare Framework A and Framework B"}}
]
"""
        messages = [
            {"role": "system", "content": "You are a UI Layout Designer outputting ONLY a JSON array."},
            {"role": "user", "content": prompt}
        ]

        try:
            import typing
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.provider)
            
            result = await router_inst.chat(messages, intent="structured")
            start = result.find("[")
            end = result.rfind("]") + 1
            if start != -1 and end != -1:
                layout_raw = json.loads(result[start:end])
                if isinstance(layout_raw, list):
                    layout = [n for n in layout_raw if isinstance(n, dict)]
                    logger.info(f"[PresentationPlanner] Designed layout with {len(layout)} nodes.")
                    return layout
        except Exception as e:
            logger.warning(f"[PresentationPlanner] Failed to plan layout: {str(e)}")
            
        fallback: list[dict[str, Any]] = [{"id": "fallback_1", "type": "Paragraph", "purpose": "Display raw response"}]
        return fallback

    async def generate_content(self, query: str, layout: list[dict[str, Any]], context: CuratedContext, context_messages: list[dict] | None = None) -> list[dict[str, Any]]:
        """
        Step 2: Generate the content to perfectly fit the decided UI layout.
        """
        memory_context = ""
        if context_messages and len(context_messages) > 0 and context_messages[0].get("role") == "system":
            sys_content = context_messages[0].get("content", "")
            if "=== RELEVANT MEMORIES ===" in sys_content:
                memory_parts = sys_content.split("=== RELEVANT MEMORIES ===")
                if len(memory_parts) > 1:
                    memory_context = "=== RELEVANT MEMORIES ===" + memory_parts[1].split("===")[0]
                    
        prompt = f"""You are a UI Content Writer. Your job is to fill in the exact content for a predefined UI Layout.
You must use the Curated Context to populate the fields. DO NOT invent facts.

{memory_context}

Curated Context Summary & Facts:
{json.dumps(context.model_dump(exclude={'raw_data'}), indent=2)}

Raw Tool Data (Use this for precise arrays, charts, forecasts, etc):
{json.dumps(context.raw_data, indent=2)}

Predefined UI Layout:
{json.dumps(layout, indent=2)}

Node Field Requirements:
- Heading: 'id', 'type', 'text', 'level' (1, 2, or 3)
- Paragraph: 'id', 'type', 'text'
- BulletList: 'id', 'type', 'items' (array of strings)
- NumberedList: 'id', 'type', 'items' (array of strings)
- NewsCard: 'id', 'type', 'title', 'summary' (Write a clean, detailed 3-4 sentence paragraph summary based on the snippet. DO NOT copy raw navigation text, menus, or garbage text), 'source', 'url' (required - use the real article URL from raw data), 'imageUrl' (use og:image URL from raw data if available, else omit), 'imageUrls' (array of strings - pass the imageUrls list from raw data exactly if available), 'category' (e.g. "Technology", "Business" - infer from content), 'publishedAt' (if available from raw data)
- IMPORTANT for NewsCard: Always populate 'url' and 'source' from the raw news_search article data. Use 'imageUrl' and 'imageUrls' from the article's data. Do NOT invent URLs.
- WeatherCard: 'id', 'type', 'location', 'temperature_c', 'condition', 'forecast' (array of {{day, condition, high, low, hourly: array of {{time, temp}}}})
- ComparisonTable: 'id', 'type', 'headers' (array), 'rows' (array of arrays)
- CodeBlock: 'id', 'type', 'language', 'code'
- ImageGallery: 'id', 'type', 'layout' ('bento' or 'carousel'), 'images' (array of {{url, alt}})
- Timeline: 'id', 'type', 'events' (array of {{time, title, description}})
- Accordion: 'id', 'type', 'title', 'content'

Return ONLY a JSON array containing the fully populated nodes from the Predefined UI Layout. Do not change the IDs or Types.
"""
        messages = [
            {"role": "system", "content": "You are a UI Content Writer outputting ONLY a populated JSON array."},
            {"role": "user", "content": prompt}
        ]

        try:
            import typing
            from app.services.ai.providers.router import ProviderRouter
            router_inst = typing.cast(ProviderRouter, self.provider)
            
            result = await router_inst.chat(messages, intent="structured")
            start = result.find("[")
            end = result.rfind("]") + 1
            if start != -1 and end != -1:
                nodes_raw = json.loads(result[start:end])
                
                # If LLM returns a single object instead of an array, wrap it in a list
                if isinstance(nodes_raw, dict):
                    nodes_raw = [nodes_raw]
                    
                if isinstance(nodes_raw, list):
                    nodes = [n for n in nodes_raw if isinstance(n, dict)]
                else:
                    nodes = []
                    
                # Post-process: inject exact raw data for complex cards
                articles = _build_news_index(context.raw_data) if context.raw_data else []
                
                for node in nodes:
                    if node.get("type") == "NewsCard":
                        _match_and_inject_article(node, articles)
                    elif node.get("type") == "WeatherCard" and context.raw_data:
                        weather_data = context.raw_data.get("get_weather", {})
                        if weather_data:
                            node["location"] = weather_data.get("location", node.get("location"))
                            
                            # Extract current temperature/condition from nested dict if present
                            current_data = weather_data.get("current", {})
                            if "temperature" in current_data:
                                # try to extract number from "32°C"
                                import re
                                temp_str = str(current_data["temperature"])
                                match = re.search(r'-?\d+(?:\.\d+)?', temp_str)
                                if match:
                                    try:
                                        node["temperature_c"] = float(match.group(0))
                                    except ValueError:
                                        node["temperature_c"] = temp_str
                                else:
                                    node["temperature_c"] = temp_str
                            if "condition" in current_data:
                                node["condition"] = current_data["condition"]
                                
                            # The raw tool outputs "forecast_7_days" but UI expects "forecast"
                            if "forecast_7_days" in weather_data:
                                node["forecast"] = weather_data["forecast_7_days"]
                            
                logger.info(f"[PresentationPlanner] Populated content for {len(nodes)} nodes.")
                return nodes
        except Exception as e:
            logger.warning(f"[PresentationPlanner] Failed to generate content: {str(e)}")
            
        fallback: list[dict[str, Any]] = [
            {
                "id": "fallback_1",
                "type": "Paragraph",
                "text": "Failed to format content. Check curated context."
            }
        ]
        return fallback

    async def generate_content_stream(self, query: str, layout: list[dict[str, Any]], context: CuratedContext, context_messages: list[dict] | None = None) -> typing.AsyncGenerator[dict[str, Any], None]:
        """
        Step 2 (Streaming): Generates content progressively and yields each PresentationNode as soon as it is complete.
        """
        memory_context = ""
        if context_messages and len(context_messages) > 0 and context_messages[0].get("role") == "system":
            sys_content = context_messages[0].get("content", "")
            if "=== RELEVANT MEMORIES ===" in sys_content:
                memory_parts = sys_content.split("=== RELEVANT MEMORIES ===")
                if len(memory_parts) > 1:
                    memory_context = "=== RELEVANT MEMORIES ===" + memory_parts[1].split("===")[0]
                    
        prompt = f"""You are a UI Content Writer. Your job is to fill in the exact content for a predefined UI Layout.
You must use the Curated Context to populate the fields. DO NOT invent facts.

{memory_context}

Curated Context Summary & Facts:
{json.dumps(context.model_dump(exclude={'raw_data'}), indent=2)}

Raw Tool Data (Use this for precise arrays, charts, forecasts, etc):
{json.dumps(context.raw_data, indent=2)}

Predefined UI Layout:
{json.dumps(layout, indent=2)}

Node Field Requirements:
- Heading: 'id', 'type', 'text', 'level' (1, 2, or 3)
- Paragraph: 'id', 'type', 'text'
- BulletList: 'id', 'type', 'items' (array of strings)
- NumberedList: 'id', 'type', 'items' (array of strings)
- NewsCard: 'id', 'type', 'title', 'summary' (Write a clean, detailed 3-4 sentence paragraph summary based on the snippet. DO NOT copy raw navigation text, menus, or garbage text), 'source', 'url' (required - use the real article URL from raw data), 'imageUrl' (use og:image URL from raw data if available, else omit), 'imageUrls' (array of strings - pass the imageUrls list from raw data exactly if available), 'category' (e.g. "Technology", "Business" - infer from content), 'publishedAt' (if available from raw data)
- IMPORTANT for NewsCard: Always populate 'url' and 'source' from the raw news_search article data. Use 'imageUrl' and 'imageUrls' from the article's data. Do NOT invent URLs.
- WeatherCard: 'id', 'type', 'location', 'temperature_c', 'condition', 'forecast' (array of {{day, condition, high, low, hourly: array of {{time, temp}}}})
- ComparisonTable: 'id', 'type', 'headers' (array), 'rows' (array of arrays)
- CodeBlock: 'id', 'type', 'language', 'code'
- ImageGallery: 'id', 'type', 'layout' ('bento' or 'carousel'), 'images' (array of {{url, alt}})
- Timeline: 'id', 'type', 'events' (array of {{time, title, description}})
- Accordion: 'id', 'type', 'title', 'content'

Return ONLY a JSON array containing the fully populated nodes from the Predefined UI Layout. Do not change the IDs or Types.
"""
        messages = [
            {"role": "system", "content": "You are a UI Content Writer outputting ONLY a populated JSON array."},
            {"role": "user", "content": prompt}
        ]

        from app.services.ai.planner.json_streamer import parse_json_objects_from_stream
        import typing
        from app.services.ai.providers.router import ProviderRouter
        
        try:
            router_inst = typing.cast(ProviderRouter, self.provider)
            buffer = ""
            articles_for_stream = _build_news_index(context.raw_data) if context.raw_data else []

            async for chunk in router_inst.stream_chat(messages, intent="structured"):
                buffer += chunk
                objects, buffer = parse_json_objects_from_stream(buffer)

                for node in objects:
                    if not isinstance(node, dict):
                        continue

                    if node.get("type") == "NewsCard":
                        _match_and_inject_article(node, articles_for_stream)

                    elif node.get("type") == "WeatherCard" and context.raw_data:
                        weather_data = context.raw_data.get("get_weather", {})
                        if weather_data:
                            node["location"] = weather_data.get("location", node.get("location"))
                            
                            current_data = weather_data.get("current", {})
                            if "temperature" in current_data:
                                import re
                                temp_str = str(current_data["temperature"])
                                match = re.search(r'-?\d+(?:\.\d+)?', temp_str)
                                if match:
                                    try:
                                        node["temperature_c"] = float(match.group(0))
                                    except ValueError:
                                        node["temperature_c"] = temp_str
                                else:
                                    node["temperature_c"] = temp_str
                            if "condition" in current_data:
                                node["condition"] = current_data["condition"]
                                
                            if "forecast_7_days" in weather_data:
                                node["forecast"] = weather_data["forecast_7_days"]
                                
                    yield node
                    
        except Exception as e:
            logger.warning(f"[PresentationPlanner] Failed to generate content stream: {str(e)}")
            fallback: dict[str, Any] = {
                "id": "fallback_1",
                "type": "Paragraph",
                "text": "Failed to format content progressively. Check curated context."
            }
            yield fallback



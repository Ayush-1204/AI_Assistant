# Development Log: Phase 9 to Phase 28

This document aggregates the implementation plans and walkthrough summaries for Phases 9 through 28, detailing the architectural decisions, structural refactoring, and UI/UX improvements deployed to the Personal AI Assistant.

---

## Phase 9: High-Speed OSS Model Orchestration
**Status**: `Completed`
- **Plan**: Inject a list of advanced high-compatibility open-source models (Qwen, Llama 3, Compound, Orpheus-VL, GPT-OSS). Dynamically load them via standard `OpenAICompatibleProvider` shims over the Groq/OpenRouter configurations, prioritizing ultra-fast inference first.
- **Implementation**: Successfully instantiated native parsing arrays for Groq (`llama-3.3-70b-versatile`, `qwen3.6-27b`, `groq/compound`, etc) and OpenRouter (`openai/gpt-oss-120b`, `canopylabs/orpheus-vl-english`). Reshaped `IntentBasedRoutingStrategy` to immediately prioritize fast edge models for quick conversational loops, code requests, and UI abstractions.

## Phase 10: Multi-Tiered TTS Orchestrator
**Status**: `Completed`
- **Plan**: Integrate premium text-to-speech providers to radically improve latency and prosody. Deploy a cascading fallback system spanning Deepgram, ElevenLabs, and Edge TTS.
- **Implementation**: Configured highly specialized abstract wrapper classes mimicking the AI's BaseTTS interface (`DeepgramTTSProvider` and `ElevenLabsTTSProvider`). Overhauled the central `/voice/tts` API, generating full-payload bytes specifically for Flutter Web, structurally wrapped with a rigid try-except sequence: `Deepgram -> ElevenLabs -> EdgeTTS`. Re-mapped the native Voice WebSocket to intelligently instantiate the precise `BaseTTSProvider` derivative based on available configuration keys.

## Phase 11: Frontend Audio Sandbox
**Status**: `Completed`
- **Plan**: Build a standalone diagnostics page within the Flutter web application to mirror the exact `pcm16bits` dictation recording sequence and play back the physical bytestream locally.
- **Implementation**: 
  - Implemented `audio_debug_view.dart` encapsulating a native RIFF-WAVE header generator directly in Dart. 
  - Registered `AudioDebugView` natively inside the application's root Sidebar (`Audio Sandbox`). 
  - Wired up `dart:html` Blobs linked directly to dynamic Anchor URLs for instant, zero-backend native downloading of byte-perfect recording frames. 
  - Overhauled `chat_provider.dart` to poll raw microphone amplitude decibel mappings at ultra-low latency frequencies (50ms). Injected these streams into `ChatState` to normalize background floors and manipulate `ActiveVoiceBar` natively.

## Phase 12: Chat UI & UX Overhaul
**Status**: `Completed`
- **Plan**: Restrict chat message `ListView` to `800px` max-width. Wire native Keyboard Handlers to trap `Enter` and `Shift+Enter`. Add richer Markdown Elements. Clean up "Empty State".
- **Implementation**: 
  - Overhauled renderer constraining both history stream and compose bar into an absolute `800px` max-width container locked to the viewport center. 
  - Reprogrammed hardware `Focus` input listeners wrapping the main textfield for native keyboard payload drops. 
  - Rewrote the raw `MarkdownStyleSheet` injection points binding uniform syntax styling. 
  - Scrubbed hardcoded UI greetings and integrated a pristine new centralized landing screen complete with a hovering compose bar.

## Phase 13: DNS & Network Resilience Patch
**Status**: `Completed`
- **Plan**: Expand backend capabilities to bypass `getaddrinfo failed` network exceptions across async TCP/DNS loops.
- **Implementation**: Diagnosed OS-level DNS socket dropping mapping `ssl_connect` inside Python's async event loop. Implemented `httpx.Limits(max_keepalive_connections=50, max_connections=100)` inside `OpenAICompatibleProvider` to rigorously throttle unbound TCP socket generation on multi-LLM endpoints. Expanded `dashboard.py` to intercept structural network layer destruction and organically yield a "Sensors Offline" payload.

## Phase 14: Advanced Interactive Voice Mode
**Status**: `Completed`
- **Plan**: Build a standalone `voice_view.dart` interface powered by a continuous, organic "liquid gradient blob" reminiscent of ChatGPT's Voice UX.
- **Implementation**: Engineered a dedicated Voice Sandbox screen structurally detached from standard text-chat routing. Implemented `BlobPainter` and `BlobOrb` utilizing sum-of-sines noise variants to yield a continuous, liquid-gradient "Aura Orb" interface. Hardcoded continuous Voice Flow sequential execution rules into `chat_provider.dart` dynamically toggling audio player streams against Voice Mode limits.

## Phase 15: Voice Physics & Morphology
**Status**: `Completed`
- **Plan**: Separate the Voice blob visually into distinct physics states (idle, listening, and speaking) by incorporating damped spring physics and an active cross-fade flatten modifier into a layered waveform.
- **Implementation**: Restructured `voice_view.dart` into `ReactiveOrbPainter` and `ReactiveVoiceOrb` relying on raw Ticker interactions native to Flutter `Scheduler`. Separated interactions into strict boundaries (Idle, Listening, Speaking). Fully wired the backend payload streams inside `ChatProvider` mapping raw `Uint8List` buffer packets into the `calculateRms` engine to render native PCM waveform metrics into screen physics.

## Phase 16: API Optimization & Token Rate Limiting
**Status**: `Completed`
- **Implementation**: Eradicated extreme API polling loop causing heavy token limit spikes entirely localized to `fetchDashboardWidgets()` by caching the UI resolution inside `_ChatViewState.initState()`.

## Phase 17: Apple Intelligence Fluid Typography
**Status**: `Completed`
- **Implementation**: Overhauled visual components within `voice_view.dart` to rely on parametric Lissajous curves (utilizing sine and cosine wave cross-mapping instead of baseline horizontal bands). Mimics a volumetric Sweep Gradient emitting twisting figure-8 ribbons dynamically reacting to `dt` physical spring simulations while natively drawing an additive fusion core across overlapping paths.

## Phase 18: Continuous Live TTS Reply Loop
**Status**: `Completed`
- **Plan**: Continuously loop transcription and STT when operating in the continuous voice sandbox mapping.
- **Implementation**: Hooked `readAloud(assistantReply)` directly onto the completion phase of `sendMessage()` isolated heavily around the `isContinuousVoiceMode` toggle. Built a natively persistent conversation loop inside `ChatProvider` where the Voice interface speaks aloud automatically, inherently tripping the `.onPlayerComplete` stream logic to instantly open the Mic to listen for the next input without human touch.

## Phase 19: Voice Mode Transcript UI Integration 
**Status**: `Completed`
- **Plan**: Render active historical textual data dynamically bounded across the active Voice Orb background.
- **Implementation**: Replaced the singular generic `liveTranscript` label inside Voice Mode with a fully native `ListView(reverse: true)` mapping the actual active conversation history (`state.messages`). Injected a `ShaderMask` combining `BlendMode.dstIn` and a vertical `LinearGradient` across the ListView allowing historic text to smoothly fade into transparency at the upper bounds exactly like iOS Siri.

## Phase 20: Dictation Artifact Filtration and STT Accuracy
**Status**: `Completed`
- **Implementation**: Stripped the obsolete `_drawDashedRing` function inherently attached to the Voice Painter context. Injected conditional operators around transcription payloads triggering message cascades to discard identical matches on Voice-Activity hallucinations specifically targeting single period and ellipsis (`.` and `...`) structures. Updated the recording payload hardware constraint explicitly bridging 16kHz to natively match Whisper bounds for reduced latency.

## Phase 21: Voice Mode Deep Integration
**Status**: `Completed`
- **Plan**: Replace text box icons triggering transitions natively with localized page builders replacing standard popups with fluid boundaries locked to layout width standards.
- **Implementation**: Eradicated `Voice Mode` from the overarching layout sidebar mapping to convert the sandbox into a localized chat flow. Built a natively drawn custom `WaveformCircleIcon` mimicking Apple-Intelligence. Replaced Chat Interface 'Listening' toggle with the new Voice action attaching a 500ms curved `PageRouteBuilder` to achieve a fluent Aura expansion mechanic into Voice Mode. Refactored tracking logic to recognize `System:` tags injecting explicit 1-pixel horizontal Timeline Dividers natively marking entry boundaries.

## Phase 22: UI Polish and Dynamic Send/Voice Button
**Status**: `Completed`
- **Plan**: Overhaul trailing modifiers resolving Send vs Action boundaries, strip timeline markers from Voice histories automatically, format `User:` tags smoothly.
- **Implementation**: 
  - Bound the Voice Mode `WaveformCircleIcon` dynamically onto an identical `IconButton` action cluster via a `ValueListenableBuilder` (yields mimicking ChatGPT native behaviors: Empty fields show Voice Aura; explicit strings swap to standard Send Array).
  - Pared the Custom Voice Icon explicitly down to 4 visual payload bars matching strict design limits exactly.
  - Re-routed historic conversation parsing schemas masking arbitrary `System:` payload data out of the Voice UI completely, along with stripping active persistent `User: ` prefixes off chat bubbles natively.
  - Dropped excessive `Sessions/Recent` popup array layouts directly from the overarching top action bar per user UX refinements.

## Phase 23: Native Function Calling Strategy & Provider Tool Mapping
**Status**: `Completed`
- **Plan**: Restore native function calling across all LLM providers (Gemini, Groq, OpenRouter) and fix tool translation schemas.
- **Implementation**:
  - Re-enabled `supports_native_tools = True` in `router.py` to bypass unstable XML fallback strategies.
  - Updated `openai_provider.py` to map Gemini `function_declarations` schemas into OpenAI-compatible `tools` schemas seamlessly.
  - Ensured native function call extraction and execution work uniformly across all providers.

## Phase 24: Scheduled Task UI Separators & Automation Pipeline
**Status**: `Completed`
- **Plan**: Align automated scheduled job outputs with normal user chat flows while standardizing UI representation.
- **Implementation**:
  - Updated `dispatcher.py` to append Date/Title metadata to automated job triggers while preserving raw user directives intact.
  - Built a frontend interceptor in `chat_view.dart` to hide raw `[AUTOMATED SCHEDULED TRIGGER]` text, rendering a pristine system separator pill displaying the task Title and Date.

## Phase 25: Open-Meteo Weather Service API Tool
**Status**: `Completed`
- **Plan**: Provide dedicated weather lookup capabilities directly to both live chat and background tasks to prevent LLM web search hallucinations.
- **Implementation**:
  - Implemented `WeatherTool` in `app/services/ai/tools/weather.py` utilizing the Open-Meteo Geocoding and Forecast APIs via `httpx`.
  - Registered `WeatherTool` in `ToolOrchestrator` (`dependencies.py`), providing exact current conditions, humidity, wind, and 5-day forecasts.

## Phase 26: OpenAI Streaming Tool-Call Delta Buffering & Forced Tool Choice
**Status**: `Completed`
- **Plan**: Resolve tool execution failures during SSE streaming requests on OpenAI/Groq endpoints and enforce tool calls when intent requires search.
- **Implementation**:
  - Added a `tool_calls_buffer` inside `stream_chat` in `openai_provider.py` to accumulate streamed function arguments and yield a `MockResponse` upon stream completion.
  - Added dynamic `tool_choice: "required"` injection when `intent == "SEARCH"` for initial execution steps (safeguarded against loop recursion).
  - Enhanced `PromptBuilder.chat()` to safely serialize native `parts` array structures in message history, resolving `KeyError: 'content'` during provider failover.

## Phase 27: E2B Cloud Sandbox Code Interpreter Integration
**Status**: `Completed`
- **Plan**: Fix desktop computer control dependencies and implement a secure Python code interpreter sandbox for complex computation and data analysis.
- **Implementation**:
  - Installed `pyautogui`, `Pillow`, and `e2b_code_interpreter` in the backend virtual environment, restoring full functionality to `ComputerControlTool`.
  - Implemented `CodeInterpreterTool` in `app/services/ai/tools/code_interpreter.py` using `Sandbox.create()` from `e2b_code_interpreter`.
  - Added `E2B_API_KEY` to `config.py` and registered `CodeInterpreterTool` in `dependencies.py` to run untrusted code in Firecracker microVM sandboxes.

## Phase 28: Native Knowledge & Research Tools Suite
**Status**: `Completed`
- **Plan**: Expand the AI's research capabilities with specialized factual, scientific, and mathematical lookup APIs.
- **Implementation**:
  - Built 4 zero-dependency tools using raw `httpx` and built-in Python parsers:
    - `WikipediaTool`: Fast, factual entity lookups via Wikipedia REST API.
    - `WolframAlphaTool`: Quantitative and scientific reasoning via Wolfram Alpha Spoken Results API (added `WOLFRAM_ALPHA_APP_ID` to `config.py`).
    - `ArxivTool`: Academic paper search and abstract retrieval via arXiv Atom feed API.
    - `SemanticScholarTool`: Citation graphs and literature search via Semantic Scholar API.
  - Registered all 4 tools in `dependencies.py` and updated the `ai_tools_list.md` artifact.

## Phase 29: Image Verification, Local Proxy, and ImageSearchTool
**Status**: `Completed`
- **Plan**: Eliminate broken/hallucinated image URLs in LLM responses and bypass CORS/hotlinking restrictions (e.g. Wikimedia blocks).
- **Implementation**:
  - Created `ImageSearchTool` in `app/services/ai/tools/image_search.py` using Wikipedia API to search images, performing HTTP `HEAD` verification requests to ensure the image exists (`200 OK`) and has `Content-Type: image/*`.
  - Routed verified image URLs through the local backend proxy endpoint `/media/proxy?url=...` (in `app/routers/media.py`) to bypass CORS and hotlinking blocks on Flutter Web.
  - Updated system prompt in `context_builder.py` to strictly forbid hallucinated/unverified image URLs and Wikimedia hotlinks.
  - Registered `ImageSearchTool` in `dependencies.py`.

## Phase 30: Tool Hardening & Resilience Patches
**Status**: `Completed`
- **Plan**: Resolve 308 redirects, output capture bugs, rate-limit failures, and keypress handling across tools.
- **Implementation**:
  - Fixed `WolframAlphaTool` to use `https://api.wolframalpha.com` instead of `http://`, resolving 308 Permanent Redirect errors.
  - Updated `CodeInterpreterTool` to capture standard output from `execution.logs.stdout` and `execution.logs.stderr` (matching the updated `e2b_code_interpreter` V1 SDK) instead of legacy `execution.text`.
  - Added an `asyncio.sleep` retry loop to `SemanticScholarTool` for handling HTTP 429 rate limit responses.
  - Enhanced `ComputerControlTool` to handle key combinations (e.g., `win+down`) by splitting on `+` and calling `pyautogui.hotkey()`.

## Phase 31: Edit Message & Conversation Truncation
**Status**: `Completed`
- **Plan**: Allow users to edit their historical messages in the chat interface, automatically truncating subsequent conversation history and resubmitting the edited prompt.
- **Implementation**:
  - Implemented `delete_many` in `MessageRepository` and `delete_messages_from_index` in `MessageService` to purge messages after a specific index.
  - Exposed POST `/conversations/{conversation_id}/truncate` in the backend API to handle truncation requests securely.
  - Built `_UserMessageEditor` widget in `chat_view.dart` to support inline editing of User messages while preserving markdown layout.
  - Updated `ChatProvider` to slice local state arrays and resubmit the conversation payload natively after truncation.
  - **UI/UX Refinements**: Redesigned the User Message pill layout to correctly encapsulate only the markdown body. Moved Edit and Copy icons into a unified `MouseRegion` right-aligned beneath the pill that appears natively exclusively on hover. Updated the editor Save button to a clean "Submit" in black text over a white background.

## Phase 32: Adaptive AI Pipeline Resilience & Split-Intent Routing
**Status**: Completed
- **Plan**: Eliminate extreme latency bottlenecks during provider failovers (e.g., Groq rate limits) and optimize the AI pipeline to stream simple conversational queries without triggering heavy JSON UI layout planners.
- **Implementation**:
  - **Concurrent Health Checks**: Refactored _get_available_providers in 
outer.py to use syncio.gather, executing health pings concurrently to reduce N*5s sequential blocking overhead to a flat 5s max.
  - **Inference Verification**: Updated openai_provider.py health check to ping the actual /chat/completions inference endpoint (rather than the lightweight /models) to accurately map strict provider rate limits and timeouts.
  - **Split-Intent JSON Routing**: Established a "structured" routing intent mapped strictly to highly capable models (Gemini Flash, Llama 70B). Updated UpfrontPlanner, PresentationPlanner, ValidatorStage, EditorStage, and ToolRouter to use "structured", eliminating invalid JSON syntax errors previously caused by smaller 8B models.
  - **Conversational Bypass**: Refactored AgentExecutor.stream_run to bypass PresentationPlanner and heavy JSON layout stages entirely when 	ools_needed == False, streaming raw conversational text natively for basic queries.
  - **Weather Geolocation Fallback**: Enhanced WeatherTool to interpret location: "auto" dynamically fetching real-time coordinates via IP-geolocation, resolving hallucinations where the AI fetched weather for the village of "Auto, American Samoa".

## Phase 33: Animation Physics & Canvas Rendering Optimization
**Status**: `Completed`
- **Plan**: Resolve severe UI frame drops across the sidebar and voice blob animations, implement premium iOS-style spring curves, and fix underlying layout crashes.
- **Implementation**: 
  - **Layout Crash Resolution**: Replaced broken `OverflowBox` structures with `UnconstrainedBox` and `SizedBox` in `layout.dart` to prevent the sidebar from disappearing/crashing on collapse.
  - **GPU Bottleneck Fix**: Updated `chat_view.dart` to disable redundant text-field waveform rendering when operating in continuous voice mode.
  - **Explicit Animation Controllers**: Reprogrammed Sidebar animations from implicit `AnimatedContainer` widgets to explicit `AnimationController` and `AnimatedBuilder` setups to guarantee frame-by-frame reliability and avoid silent frame dropping in complex widget trees.
  - **Premium Physics**: Implemented iOS-style animation physics (`easeInCubic`, `2500ms`) for a dynamic, slow-to-fast accelerated feel.
  - **Texture Churn Elimination (The "Teleporting" Bug)**: Diagnosed the root cause of the "instant snap" or "teleporting" animations. The blob's `CustomPaint` size was being animated directly, forcing Flutter Web (CanvasKit) to destroy and re-allocate a brand new WebGL surface texture 60 times a second. This destroyed the UI thread, causing it to drop all frames and snap straight to the end state. Fixed this by wrapping the `CustomPaint` in an `OverflowBox` to lock the CanvasKit texture dimensions to a static `400x240`, passing target bounds explicitly to `ReactiveOrbPainter`. This completely eliminated WebGL texture re-allocations, achieving buttery smooth 60fps morphological rendering.

## Phase 34: Advanced News Architecture & Image WAF Bypass
**Status**: `Completed`
- **Plan**: Overhaul the news search pipeline to guarantee high-quality publisher extraction and reliably bypass aggressive WAFs (Web Application Firewalls) and paywalls that were blocking rich image metadata.
- **Implementation**: 
  - **Tavily Integration Enhancements**: Redesigned `news_search` to explicitly map `topic='news'` and a `days` parameter to pull the most recent data and avoid stale mega-threads. Restored strict `include_domains` restrictions based on user-provided trusted publishers.
  - **Multi-Tiered Image Extraction**: Engineered a highly resilient fallback cascade for paywalled images:
    1. **Tavily API**: Harvest per-article image fields directly from the primary index.
    2. **CloudScraper**: Integrated to organically bypass standard anti-bot protections/WAFs.
    3. **Discord Webhook Crawler**: Built a crawler fallback to emulate Discord's user-agent, forcing servers to yield rich embeds.
    4. **Playwright Ultimate Fallback**: Implemented a headless browser sequence to fundamentally bypass aggressive paywalls, explicitly extracting the raw `og:image` meta property for rich UI cards.
  - **Presentation Planner Adjustments**: Finalized backend typing adjustments (Pyright casting) and orchestration parameters for the presentation engine.

## Phase 35: Standardized Image Pipeline & Client Gallery Support
**Status**: `Completed`
- **Plan**: Resolve silent failure of image rendering for Wikipedia and Web Search lookups caused by raw JSON strings stripping `ImageReference` nodes. Implement missing native UI components in the Flutter client to render these image streams.
- **Implementation**:
  - **Tool Pipeline Standardization**: Upgraded `wikipedia.py` and `web_search.py` tools to explicitly wrap output data in a `NormalizedToolResult` object. This correctly formats image URLs as explicit `ImageReference` objects (rather than raw dictionary strings), preventing the `Editor` stage from dropping the images and allowing the `PresentationPlanner` to access them.
  - **Flutter Presentation Engine**: Discovered and resolved an unhandled exception where `ImageGalleryNode` lacked a corresponding `ImageGalleryWidget` in the client UI `registry.dart`.
  - Built a horizontally scrolling, responsive `ImageGalleryWidget` directly into `widgets.dart` complete with proxy routing (`wsrv.nl`) for CORS bypass, network loading states, and error handling. Registered the new widget natively in `PresentationRegistry`.

## Phase 36: Dynamic Layouts & Premium Hover Zoom Effects
**Status**: `Completed`
- **Plan**: Eliminate broken/hallucinated image URLs for recipe searches, prevent valid image data from being rejected, and upgrade the Flutter UI engine to feature responsive layouts and premium hover effects.
- **Implementation**:
  - **Tool Pipeline & Validator**: Upgraded `upfront_planner.py` to correctly schedule `Image Retrieval` tasks for "ANY physical object, concept, event, food, or visually representable entity". Updated `context_builder.py` with fail-safes preventing LLM hallucination of dummy image URLs. Patched `validator.py` to stop rejecting purely visual ImageSearch responses for lacking instructional text.
  - **Premium Hover Zoom**: Built `HoverZoomWrapper` utilizing native `MouseRegion` and `AnimatedScale` for a smooth 1.05x hover zoom. Applied this globally to all image types (Carousel, Bento, Single, News) ensuring it stays cleanly clipped within existing `ClipRRect` bounds.
  - **Dynamic Carousel Sizing**: Ripped out hardcoded pixel widths in `_CarouselGalleryWidget`. Wrapped the renderer in a `LayoutBuilder`, dynamically calculating `itemWidth` based on actual window `constraints.maxWidth` minus gap space, perfectly scaling exact 3-image square clusters onto any device screen without forced scrolling.

## Phase 37: Image Attachment Pipeline & Proactive Personalization
**Status**: `Completed`
- **Plan**: Resolve image upload hallucination bugs caused by base64 flooding, and implement proactive persona adjustments using user metadata and high-level memory extraction.
- **Implementation**:
  - **Context Scrubbing**: Engineered a regex filter within `ContextBuilder` to strip raw base64 data URLs (`![attachment](data:image...)`) injected by the frontend for rendering. This prevents massive payload flooding of the text prompt, allowing LLMs to process the true byte stream via `Part.from_bytes` seamlessly without confusion.
  - **Memory Refinement**: Overhauled `MemoryExtractor` logic to explicitly harvest high-level themes (e.g., industry, interests, field of study) from uploaded documents while strictly blocking verbatim text/fact memorization.
  - **Proactive Persona**: Mapped the `current_user.full_name` completely through the API routing layer (`chat.py` -> `ai_service.py` -> `ContextBuilder`), securely injecting the user's name natively into the central system prompt for proactive salutations and seamless buddy-like personalization.
## Phase 38: UI Refinements for Attachments and Message Editing
**Status**: `Completed`
- **Plan**: Eliminate UI discrepancies between compose/sent states for attachments, enforce exact file extensions with color themes, and resolve redundant prefixing on edited messages.
- **Implementation**:
  - **Message Editing Fix**: Corrected a state misalignment where `chat_provider.dart` mistakenly hardcoded a `"User: "` prefix during message edit submissions, causing duplicate UI tags on reload.
  - **Dynamic Attachment Pills**: Ripped out generic "PDF" labels, engineering dynamic extraction to correctly label and color-theme attachment pills based on exact file extensions (DOCX = Blue, XLSX = Green, PDF = Red). Added `maxWidth` layout constraints and overflow ellipsis to prevent long document titles from breaking responsive layouts.
  - **Unified Chat History Layout**: Rebuilt `chat_view.dart`'s rendering of sent attachments to identically match the clean, unified "pill" UI from the input area.
  - **Image Size Constraints**: Prevented raw markdown image bloat in sent chats. Instead of rendering huge full-width base64 images, extracted them cleanly into scaled `120x120` squared-off thumbnails clustered neatly above the chat bubble.
  - **History Permanence**: Rolled back premature context scrubbing in `ai_service.py`, guaranteeing that raw base64 data correctly saves to the backend SQLite DB for persistent frontend UI rendering, while relying solely on `ContextBuilder` for real-time prompt protection.

## Phase 39: AI Pipeline Optimization & Native Utility Tools
**Status**: `Completed`
- **Plan**: Drastically reduce AI latency by eliminating redundant LLM hops and expand native local utility tools to handle deterministic tasks (timezone, conversion, etc.) without web search.
- **Implementation**:
  - **LLM Pipeline Pruning**: Rewrote `intent_classifier.py` to route deterministic intents (TASK, UTILITY, SEARCH) using pure Regex, bypassing the Llama 3.1 8b classifier call entirely on 90% of requests.
  - **Fuzzy Tool Routing**: Refactored `router.py` to use Python's `difflib` for fuzzy capability matching, completely eliminating the Gemini Flash routing hop.
  - **Evaluator Short-Circuit**: Injected a rule-based bypass into `evaluator.py`, skipping the final Llama grading stage on purely conversational or short responses that don't need grounding.
  - **Native Utility Tool Suite**: Added zero-latency, local execution tools to bypass the slow LLM web search engine for simple tasks:
    - `ClipboardTool`: Read/write local clipboard data.
    - `LocalFileSearch`: Ultra-fast native workspace search.
    - `RandomChoiceTool`: Randomizer and dice rolls.
    - `TextDiffTool`: Perform unified text diffs locally.
    - `TimezoneTool`: Fetch localized global times.
    - `UnitConvertTool`: Standardized deterministic unit conversions.
  - Registered all new tools in `dependencies.py` and strictly enforced exact capability mappings in `upfront_planner.py`.

 Phase 42 — Image Positioning Fix + Intra-Node Text Streaming

## Issues Being Solved

1. **Images at bottom** — `ImageGallery` nodes are generated last in the LLM's output order, so they always appear at the bottom of the response.
2. **Blink-y nodes** — With only 2–4 nodes per response, each node still "pops in" fully formed. Text within nodes doesn't stream, so they feel identical to a non-streaming response.

---

## Fix 1 — Image Positioning (Server-side post-process, trivial)

### Root Cause
`plan_layout()` asks the LLM to design the layout, and the LLM consistently puts `ImageGallery` last. We can't reliably fix this via prompt alone (LLMs tend to put images at the end for narrative flow reasons).

### Fix
After `plan_layout()` returns the layout array, add a **sort pass** that moves `ImageGallery` nodes to index 1 (right after the first Heading, or index 0 if there's no heading). This is pure Python list manipulation — zero LLM calls, zero quality impact.

```python
def _hoist_image_gallery(layout: list[dict]) -> list[dict]:
    \"\"\"Move ImageGallery to just after the first Heading (or index 0).\"\"\"
    galleries = [n for n in layout if n.get("type") == "ImageGallery"]
    rest = [n for n in layout if n.get("type") != "ImageGallery"]
    if not galleries:
        return rest
    # Insert after first Heading, otherwise at front
    insert_at = 1 if rest and rest[0].get("type") == "Heading" else 0
    for g in galleries:
        rest.insert(insert_at, g)
        insert_at += 1
    return rest
```

#### [MODIFY] [presentation_planner.py](file:///c:/Users/AYUSH%20VERMA/Documents/AI_Assistant/apps/api/app/services/ai/planner/presentation_planner.py)
- Add `_hoist_image_gallery()` helper
- Call it on the returned layout in `plan_layout()` before returning

---

## Fix 2 — Intra-Node Text Streaming

### Strategy: Partial Text Extractor + `node_text_delta` SSE Event

The key insight: we don't need to stream every field. **Only text-bearing nodes** need streaming: `Heading`, `Paragraph`, `BulletList`, `NumberedList`, `CodeBlock`. Rich cards (`WeatherCard`, `NewsCard`, `ImageGallery`, `ComparisonTable`) appear instantly once parsed — that's fine, they have no meaningful text to stream.

#### New SSE protocol events

```
// Announces a new node is starting (lets Flutter create a skeleton immediately)
{"type": "node_start", "id": "p1", "node_type": "Paragraph"}

// Streams text delta for the primary text field of the node
{"type": "node_text_delta", "id": "p1", "delta": "Narendra Modi is "}

// Sends the fully formed node (with all fields filled in) when JSON object is closed
{"type": "presentation_node", "node": {...}}
```

#### How it works — Backend (`presentation_planner.py`)

The raw LLM token stream looks like this for a Paragraph node:
```
{"id": "p1", "type": "Paragraph", "text": "Narendra Modi is the 14th Prime ..."}
```

We need a **partial text extractor** that works on the in-flight buffer:
1. After each `{` opens a new object at depth 1, extract `"id"` and `"type"` from partial JSON → emit `node_start`
2. Once we see `"text": "` (or `"code": "`, etc.), emit `node_text_delta` for every subsequent token until the closing `"`
3. When `parse_json_objects_from_stream` yields the complete object → emit `presentation_node` as before

The extractor is entirely **additive** to the current `generate_content_stream` — it sits alongside the existing `parse_json_objects_from_stream` call and yields additional events from the same buffer.

#### New helper: `stream_text_fields_from_buffer(buffer, prev_buffer) -> list[events]`

```python
TEXT_STREAMING_FIELDS = {
    "Paragraph": "text",
    "Heading": "text",
    "BulletList": None,    # stream items array text instead
    "NumberedList": None,
    "CodeBlock": "code",
}
```

For each node type, we detect:
- **Node start**: `{"id": "X", "type": "Paragraph"` (or any ordering) → emit `node_start`  
- **Text delta**: once `"text": "` prefix is seen in buffer, the new characters added to the buffer since the last call are the delta → emit `node_text_delta`

This is **stateful** — the generator tracks:
- `current_node_id: str | None` — which node we're currently inside
- `current_node_type: str | None`
- `text_field_start_pos: int | None` — buffer position where the text value began
- `last_emitted_pos: int` — how far we've emitted text deltas

#### New backend event stream in `generate_content_stream`:
```python
async for chunk in router_inst.stream_chat(messages, intent="structured"):
    new_events, state = extract_partial_events(buffer, buffer + chunk, state)
    buffer += chunk
    
    for event in new_events:
        yield event  # node_start or node_text_delta
    
    complete_nodes, buffer = parse_json_objects_from_stream(buffer)
    for node in complete_nodes:
        # post-process (news/weather injection)...
        yield {"event_type": "presentation_node", "node": node}
```

---

### Flutter Side

#### [MODIFY] [chat_provider.dart](file:///c:/Users/AYUSH%20VERMA/Documents/AI_Assistant/apps/client/web/lib/providers/chat_provider.dart)

Add to `ChatState`:
```dart
/// Partial node text being streamed intra-node, keyed by node id
final Map<String, String> partialNodeText;
/// Set of node ids that have been announced (node_start received)
final Set<String> streamingNodeIds;
```

Handle new events:
```dart
} else if (data['type'] == 'node_start') {
    final nodeId = data['id'] as String;
    final nodeType = data['node_type'] as String;
    // Add a skeleton node with empty text to streamingNodes
    final skelNode = {'id': nodeId, 'type': nodeType, 'text': ''};
    // append to live list...
    
} else if (data['type'] == 'node_text_delta') {
    final nodeId = data['id'] as String;
    final delta = data['delta'] as String;
    // Find the skeleton node in streamingNodes and append delta to its text field
    // Trigger rebuild — Flutter re-renders the growing text
    
} else if (data['type'] == 'presentation_node') {
    // Replace the skeleton node (if any) with the final full node
    // This ensures all fields (images, lists, etc.) are correct
```

#### [MODIFY] [chat_view.dart](file:///c:/Users/AYUSH%20VERMA/Documents/AI_Assistant/apps/client/web/lib/chat_view.dart)

No changes needed — the `PresentationRenderer` already rebuilds when `streamingNodes` changes. Since the skeleton node has the same `id` as the final node, the `TweenAnimationBuilder(key: ValueKey(node.id))` will NOT re-animate it — it simply updates the text in place.

The `AiMessageRenderer` (which renders `HeadingWidget`/`ParagraphWidget` text) already handles live text updates since it's a pure stateless widget — it just reads `node.text`.

---

## Execution Order

1. **`presentation_planner.py`** — Add `_hoist_image_gallery()` + call in `plan_layout()` *(2 min, trivial)*
2. **`presentation_planner.py`** — Add `_PartialStreamState` dataclass + `extract_partial_events()` helper + update `generate_content_stream()` to emit `node_start`/`node_text_delta`
3. **`executor.py`** — Update the SSE yield in `stream_run` to handle the new event types from the generator
4. **`chat_provider.dart`** — Add `partialNodeText` + `streamingNodeIds` to `ChatState`, handle `node_start`/`node_text_delta` events, update the skeleton node in place
5. **`models.dart`** — No changes needed (nodes are already mutable maps in state before `fromJson`)
6. autoscroll


## Phase 40: Chat Streaming & Voice Scroll Refinement
**Status**: `Completed`
- **Plan**: Refine the chat auto-scrolling behavior to perfectly track dynamically generated presentation nodes and text in real-time, removing visual fighting between UI components. Fix the auto-title generator to reliably process AI responses containing specialized JSON widgets.
- **Implementation**:
  - Overhauled title generation in `chat_provider.dart` to parse completely formed raw network JSON buffers, resolving an issue where the title generator failed on non-text widgets like WeatherCards due to reading incomplete typewriter state.
  - Refactored auto-scroll listeners in `chat_view.dart` to continuously smooth-track to the bottom during the UI typewriter effect, eliminating jarring scroll interruptions.
  - Removed conflicting explicit `animateTo` scroll commands when voice mode shrinks, allowing the default smooth-scrolling algorithm to perfectly track the AI widget without hampering UX.
  - Patched the backend AI service layer to properly catch disconnects via `await fastapi_request.is_disconnected()` inside generation loops, immediately halting LLM execution if the user aborts.


## Phase 41: Chat Input Component Refactoring & Layout Polish
**Status**: Completed
- **Plan**: Unify the main interaction element across the app by extracting the complex chat input logic into a standalone component (ChatInputPill), allowing it to be used universally on the Workspace dashboard and the Chat views. Clean up animations and fix dashboard widget loading hangups.
- **Implementation**:
  - Abstracted the chat textfield, microphone, attachment UI, and hover logic into a new ChatInputPill widget.
  - Replaced the hardcoded input areas in workspace_view.dart and chat_view.dart with the new unified ChatInputPill.
  - Polished the chat_view.dart empty state layout to perfectly vertically center the greeting text and ChatInputPill. Implemented AnimatedAlign and AnimatedOpacity to elegantly morph the pill to the bottom center and fade out the greeting when a chat session initiates.
  - Prevented infinite loading states on the dashboard by applying aggressive syncio.wait_for timeouts (3-5 seconds) to slow backend generative services (LLM and Tavily web searches) inside dashboard.py, ensuring instantaneous fallback rendering if third-party services degrade.

## Phase 42: Chat Section & History Sidebar implementation
**Status**: Completed
- **Plan**: Create a dedicated Chat Section separating the chat interface from the Workspace homepage, introducing a left-hand history sidebar for easy access to pinned and recent conversations.
- **Implementation**:
  - Built a new chat_section.dart layout combining a master-detail Row architecture.
  - Implemented ChatHistorySidebar widget to display chat lists using the backend's is_pinned schema property.
  - Added etchConversations() to the API client and created a chatHistoryProvider to fetch and render the list with error handling and empty states.
  - Re-routed the main app layout (layout.dart) to render the ChatSection instead of the bare ChatView.


## Phase 39: AI Tool Resilience & Local App Launch Optimization
**Status**: Completed
- **Plan**: Resolve AI hallucination bugs where the planner suppresses tool usage for local desktop applications. Enhance open_url and app_launcher tools to accurately handle media playback and desktop app launches dynamically.
- **Implementation**:
  - **Browser Automation Enhancements**: Expanded the browser automation schema to formally include play_ytmusic. Injected a fallback redirect converting natural language phrases into Google Searches when accidentally routed to open_url instead of media playback.
  - **App Launcher Lenience**: Relaxed pp_launcher.py arguments schema to accept pplication_name or query safely.
  - **Windows Start Intercept**: Refactored os.system in the App Launcher to explicitly support URIs using explorer and wrap executable commands natively inside empty-title strings for reliable execution.
  - **Planner Prompt Refinements**: Hardcoded instructions into the upfront_planner.py indicating that executing local system operations (such as opening apps/music) fundamentally requires tool execution, completely eliminating 	ools_needed: False bypasses on local requests.


## Phase 43: Calendar UI Overhaul & Performance Optimization
**Status**: Completed
- **Plan**: Refactor the central Calendar UI architecture to support high-performance infinite scrolling, implement Google Calendar styling aesthetics, and optimize rendering loops.
- **Implementation**:
  - Restructured _events storage mapping to O(1) lookups to dramatically improve week/day view extraction.
  - Implemented dynamic _loadedMonths caching matrix, entirely eradicating redundant backend fetches during fast horizontal month swiping.
  - Revamped global color palette (_kEventColors) replacing dull colors with vibrant, high-contrast Material/Google standard variants.
  - Overhauled styling across all calendar modes: replaced invisible black time prefixes with properly scaled white text, introduced Google-style vibrant event blocks, and increased date/label sizing constraints for legibility.
  - Fixed horizontal _CurrentTimeLine bounding anomalies injecting floating red-pill time tracking.

## Phase 39 Update: UI Polish & Chat Layout Refactoring
**Status**: Completed
- **Plan**: Refactor the document and image rendering layout in the chat view to cleanly separate attachments from text bubbles, and implement a universal hover zoom effect for images.
- **Implementation**:
  - Refactored `chat_view.dart` layout to place `_SentAttachmentPill` items entirely outside the `_UserMessageEditor` chat bubble.
  - Repositioned the attachment pill layout order (placing them horizontally grouped above the main text bubble).
  - Fixed a `404` backend bug in `ai_service.py` stream teardown, and updated `document_search.py` routing intent description.
  - Created a universal `HoverZoomImage` widget (`hover_zoom_image.dart`) to cache decoded base64 strings (eliminating flicker/blink artifacts on rebuilds).
  - Implemented an elegant 10-second `1.05x` inner-image zoom animation and deployed it across general AI image outputs in `ai_message_renderer.dart` and `chat_view.dart`.

## Phase 44: Library PDF & Chat Input UX Refinements
**Status**: Completed
- **Plan**: Fix library file previews forcing downloads instead of rendering inline. Resolve visual layout and splash radius inconsistencies inside the universal `ChatInputPill`. Wire up "Recently deleted" soft/hard delete functionality.
- **Implementation**:
  - **Inline PDF Previews**: Refactored `routers/document.py` download endpoints to actively guess MIME types via Python's native `mimetypes` library when flutter web clients supply generic `application/octet-stream` headers, successfully forcing browser-native inline PDF preview rendering via `launchUrl`.
  - **Chat Input Alignment**: Hand-calibrated the `ChatInputPill` input field and icon positioning. Shrunk the `splashRadius` across all 36x36 `IconButton` constraints from default 48px to 18px to prevent bleeding and ugly horizontal pushing. Balanced input `contentPadding` and layout constraints.
  - **Library Deletion Workflow**: Wired the `_showDeleted` boolean flag through the `LibraryView` sidebar into `LibraryProvider` passing it downstream to the FastAPI `/documents` parameter. Bound the `delete` context buttons dynamically to trigger soft or hard destruction depending on current filter state.
  - **Library Hover FX**: Resolved a bug clipping the active selected boundary ring during `HoverZoomImage` interaction by inverting the stack and drawing the boundary border directly on the non-scaled outer container.




## Phase 45: Image Generation & Dashboard UX Fixes
**Status**: Completed
- **Plan**: Add free image generation via Pollinations.ai, handle layout jitter in library list view, and fix image load failures in chat history and library views. Temporarily disable active dashboard widgets while planning backend concurrency overhaul.
- **Implementation**:
  - **Image Generation Pipeline**: Integrated Pollinations.ai via IMAGE_GENERATION intent in  i_service.py. Images are persisted to physical storage and DB, emitting a GeneratedImageNode to Flutter for rendering.
  - **UI Jitter Fix**: Replaced conditional rendering if (showOverlay) Row(...) with a Visibility(maintainSize: true) wrapper inside library_view.dart, eliminating structural width changes and completely resolving the severe hover-jitter issue in list-view mode.
  - **Dashboard Disable**: Commented out the FutureBuilder component in workspace_view.dart and forced the backend /dashboard/widgets endpoint to return an empty array, gracefully downgrading the dashboard to static _SkeletonDashboardCard placeholders.
  - **Image Preview/History Bugs**: Fixed chat history breaking on image loads by dumping single-line JSON nodes instead of pretty-printed multi-line arrays (which crashed the streaming parser). Fixed library thumbnail broken image links by normalizing document.storage_path against absolute/relative edge cases in document.py. Bypassed wsrv.nl external proxy in ullscreen_gallery.dart for local development endpoints to prevent network blocks.


## Phase 46: News Dashboard Optimization & Responsive UI Polish
**Status**: Completed
- **Plan**: Optimize the News Dashboard backend scraper to reduce LLM calls, implement a robust responsive grid system for the workspace layout, and polish the News widget UI with glassmorphism and gesture controls.
- **Implementation**:
  - **Backend Scraper Optimization**: Rewrote `_fetch_curated_news_domains` in `dashboard_rules.py` to make a single targeted Tavily API call (`include_raw_content=True`) instead of 6 separate searches. Replaced LLM parsing with intelligent regex and string-matching to instantly extract and categorize bullets under domain headers.
  - **Dashboard Responsiveness**: Upgraded the `_buildDashboardWidgets` layout in `workspace_view.dart` from static `MediaQuery` constraints to a fully dynamic `LayoutBuilder`. It now gracefully adapts `crossAxisCount` (1, 2, or 3 columns) and `childAspectRatio` based precisely on the available width.
  - **News UI Refinements**: 
    - Replaced raw text blobs with beautifully spaced, custom bullet rows.
    - Implemented a `SingleChildScrollView` to prevent text cut-offs.
    - Introduced a sleek frosted glass pill (`BackdropFilter`) at the bottom right to house navigation arrows cleanly.
    - Added an animated dot indicator bound directly to the `_pageController` to display the active swipe state.
    - Applied `PageScrollPhysics(parent: ClampingScrollPhysics())` to the `PageView` to enable horizontal gesture swiping while explicitly removing native trackpad bouncing effects.


## Phase 47: Security Hardening & Repo Hygiene
**Status**: Completed (git history rewrite pending)
- **Plan**: Close remotely exploitable endpoints and stop tracking private data in a public repo.
- **Implementation**:
  - **Repo hygiene**: Untracked `apps/client/web/.chrome_profile/` (cookies, saved logins, history), the SQLite DBs, `apps/api/data/`, `storage/uploads/` (personal PDFs), `calendars_debug.txt` and scratch files; extended `.gitignore`. History rewrite (filter-repo + force push) still to do.
  - **`/skills/install`** (was unauthenticated remote code execution): now requires login, is off unless `ENABLE_SKILL_INSTALL=true`, validates the skill name and https URL.
  - **`/media/generated`**: blocks `..\` traversal on Windows (basename + realpath containment), images only. **`/media/proxy`**: SSRF-checked on every redirect hop (`check_ssrf`, now also IPv6 / IPv4-mapped), images only, 15 MB cap, shared client.
  - **Voice**: WebSockets reject missing/invalid tokens (they silently became user 1 because `SECRET_KEY` ≠ `JWT_SECRET`); `/voice/tts` and `/voice/transcribe` require login. JWT moved from python-jose to PyJWT on `SECRET_KEY` only.
  - **OAuth**: `frontend_url` allowlist (localhost + `FRONTEND_ORIGINS`) so the JWT can't be redirected to another site. `/dashboard/budgets` requires login. CORS restricted to a localhost regex; debug routers merged and mounted only when `DEBUG`.
  - **Desktop tools**: `close_app` matches exact process names with a protected-process list (it used to kill every process whose name *contained* the text); no `shell=True`; PowerShell input passed via env var. InjectionScanner is log-only for the user's own prompts.

## Phase 48: AI Pipeline Bug Fixes & Latency
**Status**: Completed
- **Plan**: Fix silent pipeline bugs and cut the number of sequential LLM calls per message.
- **Implementation**:
  - **Bugs**: Intent classifier captured a `None` router at import; intent names compared in the wrong case (swarm/antigravity never ran); scheduled jobs built `MemoryService` without an extractor; the ReflectionLoop got `provider=None`; stream retries re-sent text already shown; Gemini treated every error (incl. 400/404) as retryable, sent the system prompt as a user turn and labelled all images JPEG; past images were re-sent every turn (and kept routing to vision); the oldest tool results were kept instead of the newest; literal `\n` strings reached the LLM; fake weather was returned on failure; fire-and-forget tasks could be garbage-collected (`core/background.spawn`).
  - **Latency**: removed the unused evaluator call from streaming; validators and replans run in parallel and skip the LLM for deterministic/action tools; ToolRouter resolves capabilities by alias before asking an LLM; intent classification runs alongside context building; memory extraction moved to the background; history summaries are incremental and cached (one LLM call per 10 turns) and only unsummarized messages are loaded; passive provider health instead of blocking Gemini "ping" calls; pooled HTTP clients; per-tool timeouts; stateless tools built once.
  - **Rate limits**: 429/quota errors now bench a model for its `retryDelay` and fall over instantly instead of retrying with sleeps (plain chat 34 s → 16 s while the Gemini Flash quota was exhausted).
  - **Robustness**: a pipeline exception mid-stream now shows an apology message instead of dropping the connection; `AntigravityAgent` receives the API key; sandbox, swarm and image-generation intents only trigger on explicit wording (e.g. "plot sine waves" no longer becomes an image or a sandbox run).

## Phase 49: Dependencies, Config & Provider Cleanup
**Status**: Completed
- **Plan**: Make a fresh install work and stop calling models that no longer exist.
- **Implementation**:
  - `requirements.txt` rewritten from a UTF-16 `pip freeze` (with unrelated neuroimaging packages and the stdlib-shadowing `pathlib` backport) into UTF-8 direct dependencies; added the missing `croniter`, `ddgs`, `e2b-code-interpreter`, `cloudscraper` (its absence made every news image fall back to launching Chromium); dev tools moved to `requirements-dev.txt`.
  - Verified model IDs against each provider's `/models` endpoint: all 7 configured Groq models and the OpenRouter orpheus model were retired. Replaced with `openai/gpt-oss-20b`, `openai/gpt-oss-120b`, `qwen/qwen3.8-27b`; rebuilt routing chains (general stays on Gemini Flash; new `fast` chain for the intent classifier).
  - `.env.example` now lists every setting including the required `SECRET_KEY`/`GEMINI_API_KEY`. 50 backend tests added (`tests/test_security.py`, `test_pipeline.py`, `test_widget_state.py`).

## Phase 50: Web UI Consistency, Feedback & Navigation
**Status**: Reverted — all web-client changes from Phases 50–51 (and the client parts of 47–48: SSE decoding fix, token persistence, configurable API URL) were rolled back at the user's request; the user's own in-progress client edits were kept. Backend changes remain.
- **Plan**: One consistent look across pages, working buttons, visible feedback, correct redirects. Existing animation durations untouched.
- **Implementation**:
  - **Design tokens** (`ui/theme/app_tokens.dart`, `app_widgets.dart`): one surface/border/text palette, a single accent `#7B8CDE`, shared radii, type scale, `AppPageHeader` (72 px), primary/secondary buttons, `GlassCard`, `AppEmptyState`.
  - **Shell**: page cross-fade on navigation, aligned sidebar icons, fade mask on the chat history list; frosted-glass composer pill plus a blurred scrim so messages don't show through under it.
  - **Pages**: shared headers on Workspace, Chat, Library, Notes, Scheduled Jobs (Calendar bar aligned to the same height); Workspace mini-calendar weekday row and accent, news empty/error state with Retry, duplicate news/weather fetches removed; paused jobs readable with a PAUSED chip.
  - **Working actions**: Chat header Search / Pinned / ⋮ (rename, pin, delete); message 👍/👎 and Copy confirmation; Library Start chat / Download with toasts; Notes New Note editor and full-note view; Calendar description formatting toolbar; tooltips on all icon-only buttons.
  - **Navigation fixes**: Settings page was blank (nav index 10 vs 8 pages); Google account linking returned raw JSON outside the app and now lands back in Settings with a result toast; OAuth token scrubbed from the URL; login persists across refresh and expired sessions return to login.
  - **Client fixes**: streamed emoji/Hindi no longer corrupted (`�`); configurable `API_BASE_URL`; new jobs keep their end-repeat date.

## Phase 51: Interactive Chat Widgets
**Status**: Rolled back and archived, then restored in Phase 52. The client code (widget engine + theme) and the backend widget prompt / planner rules were removed from the live code and saved with restore steps in `docs/archive/interactive-widgets/`. Still live: the checklist `PATCH` endpoint (`services/widget_state.py`) and the intent opt-in guards.
- **Plan**: Gemini-style rich answers rendered from ```` ```widget:<type> ```` JSON blocks the model writes into its markdown (works in plain chats and tool answers).
- **Implementation**:
  - **Engine** (`lib/ui/widgets_engine/`): checklist, steps, timeline, stats tiles, quiz (scoring, explanations, retry), tabs, follow-up suggestions, heatmap, treemap, gauge, and `chart` with 16 kinds via fl_chart (bar, hbar, grouped/stacked bar, line, multi-line, area, stacked area, step line, scatter, bubble, pie, donut, radar, candlestick, histogram) with tooltips, legend toggles and nice axis steps.
  - **Formula plots** (`function_plot`, math_expressions): live curves with parameter sliders, parametric mode and computed stat tiles.
  - **Streaming**: half-received blocks show "Generating interactive visual…"; invalid blocks fall back to a normal code block. The presentation-node parser now ignores JSON inside code fences.
  - **Checklist memory**: `PATCH /conversations/{id}/messages/{index}/widgets/{widget_id}` writes ticks into the stored message, so they survive reloads and the assistant sees them (verified live: "Done: item 2 … Remaining: 1, 3, 4, 5").
  - **Prompts**: widget catalogue added to the system prompt and the presentation planner; the upfront planner no longer web-searches for plots/quizzes/checklists.
  - **Review page**: debug-only `/#/widget-gallery` renders every widget and chart kind from sample JSON.

## Phase 52: Frontend Feedback, Two Bug Fixes & Widgets Restored
**Status**: Completed
- **Plan**: Narrow, no-redesign pass over the web client: tell the user what is happening (errors, loading, icon labels), fix the two worst bugs, and bring the Phase 51 widgets back behind a deterministic intent pipeline. No layout/theme changes; existing animation durations untouched.
- **Implementation**:
  - **Feedback** (`lib/ui/feedback.dart`): app-wide toasts through a root `ScaffoldMessenger` key. A dio interceptor shows "Can't reach the server" (throttled to one per 10 s) and "Server error (5xx)". A failed chat reply now becomes an inline "⚠️ I couldn't finish this reply — reason" message instead of silently vanishing (only the Stop button stays quiet). Success/error toasts for Library upload/delete, Calendar add/delete, Scheduled Jobs create/update/delete/pause, and Tasks errors. Spinner while a conversation's history loads; news card shows "Couldn't load headlines" + Retry instead of a blank card.
  - **Hover labels**: tooltips on every icon-only button (26 `IconButton`s plus the message actions Copy / Read aloud / Good / Bad / Regenerate, calendar ‹ › and formatting icons, voice-typing Cancel/Send, Remove attachment).
  - **Bug: `�` in streamed emoji/Hindi**: SSE bytes are now decoded as one continuous UTF-8 stream (`Utf8Decoder` → `LineSplitter`) in a shared `_sse()` helper; an older stream can no longer close a newer one.
  - **Bug: refresh logged you out**: the JWT is kept in `localStorage` and restored on start if not expired; a 401 from the server logs out with "Your session expired" and returns to Login.
  - **Widgets back** (`lib/ui/widgets_engine/`, private `widget_tokens.dart` — not an app theme): all 12 widget types and 16 chart kinds from Phase 51. Gallery at `/#/widget-gallery` in debug builds or with `--dart-define=WIDGET_GALLERY=true`. Fixed: checklist ticks were saved against the wrong message index.
  - **Widget pipeline** (`services/ai/widget_intent.py`): explicit rules decide *whether* a turn gets a widget and *which* (quiz, checklist, function_plot, chart, timeline, steps). A hinted turn gets a one-turn format instruction; when no fresh data is needed the upfront planner and web search are skipped (`skip_tools`). Plots beat the image-generation/sandbox intents; vision, research and swarm keep their pipelines. Each turn logs `[Widgets] hint=… skip_tools=…`. Widget catalogue lives in `services/ai/context/widgets_prompt.py`.
  - **Verified**: 93 backend tests (43 new in `tests/test_widget_intent.py`); `flutter analyze` 0 errors; release build OK. Live: emoji + Hindi stream clean; "Quiz me on OS" → quiz, "plot two interfering sine waves with sliders" → function_plot, "steps to set up a python venv" → steps (all with no tool calls, valid JSON); "capital of France" → no widget. Headless Chrome: gallery renders, refresh keeps you signed in, a rejected token shows the toast and returns to Login, tooltips appear on hover.

## Phase 53: Widget Loading Card, Chat-Bar Blur, Duplicate Replies & Pinch Peek
**Status**: Completed
- **Plan**: Fix issues found using Phase 52: widget JSON visible while generating, no blur behind the chat bar, empty duplicate replies, two-finger zoom not working on chat images.
- **Implementation**:
  - **No code while a widget generates**: the reply stream finished before the typewriter did, so the typewriter kept "typing" widget JSON after generation had ended, and half-typed JSON fell back to a code block. The typewriter now reveals a fence's opening line at once and a ```widget block's JSON in one step (`_revealTarget` in `chat_provider.dart`); ordinary code blocks still type out. While the block streams in, a new loading card (`widgets_engine/widget_placeholder.dart`) previews the widget type: wave-animated bars for charts, moving curves for formula plots, option pills for quizzes, rows for lists, with a shimmer sweep and a glowing type icon (1400 ms loop, the existing skeleton timing). Shown in the gallery under "Loading".
  - **Blur behind the chat bar**: the composer pill is frosted glass (BackdropFilter, 72% fill) and a progressive blur band with a dark fade sits under the bar, so messages scrolling behind it blur out. The band's top edge sits exactly at the top of the pill: its height is the pill's measured height (`_MeasureSize`) plus the 24 px bottom padding, so it follows the pill when it grows (multi-line text, attachments). Hidden on the empty, centred-bar screen.
  - **Duplicate empty replies** (pre-existing): `addMessage` and `switchSession` stored the same list object in the per-conversation cache and the visible state, so the first reply chunk added "Assistant: " twice and left an empty reply with an action row. The cache now holds its own copy. The chat view also read a reply's metadata and live nodes at `index - 1`, so "Why did you say that?" landed on the wrong (empty) message; now uses the message's own index.
  - **Two-finger peek zoom**: a trackpad pinch over a chat or library image (`HoverZoomImage`) zooms it toward the cursor and eases back when the pointer leaves; the pinch is claimed so the browser no longer zooms the whole page. The existing hover zoom and its timing are unchanged. Pinch inside the full-screen viewers already worked.
  - **Verified** in headless Chrome against the running backend: a live quiz reply never showed JSON; two follow-up messages in an existing chat produced exactly one reply each; pinch zoomed the inline image; blur visible behind the bar. `flutter analyze` 0 errors.

## Phase 54: Animated Plots, Network Graph & Illustrated Step Slides
**Status**: Completed
- **Plan**: Match the reference workbench widgets: live-animated waves, a springy draggable network graph, and recipe / how-to answers as an illustrated step-by-step presentation (a "how to make a Neapolitan pizza" answer had come back as a plain numbered list).
- **Implementation**:
  - **Real-time plots** (`function_plot`): any formula using `t` (or `time` in parametric mode) animates live, e.g. `A*sin(k*x - w*t)`, with play/pause, restart, a live clock and 0.5×/1×/2× speed. The y-axis only grows while animating (no jitter), one evaluation context per frame keeps it smooth, and hover tooltips are on only while paused.
  - **`widget:network`** (`network_graph.dart`): force-directed graph (Coulomb repulsion, Hooke springs, centring pull) on a Ticker. Drag a node and let go to see it spring back; tap to select (highlights its edges, "Selected: X (group) · n connections"); group legend; Repulsion / Spring-length sliders; Perturb. Hubs are drawn larger, and the simulation sleeps once settled.
  - **Illustrated step slides** (`step_slides.dart`): steps with `image_query` (or `image`) play one step per slide: a photo per step, a progress bar, Prev/Next, "Start over", and a list-view toggle. Photos come from the new login-only `GET /media/image-search` (DDG, in-memory LRU cache) and load through `/media/proxy`; the other steps' photos preload. Step photos use the app's universal `HoverZoomImage` (10 s hover zoom plus two-finger peek), and slides page exactly like the Workspace news card (`PageView`, `nextPage`/`previousPage` at 300 ms `Curves.ease`, swipeable); the page area animates to each slide's measured height. An earlier 10 s fade was replaced at the user's request.
  - **Pipeline**: "how to make/cook/bake/build/fix/draw …" and "recipe for …" → illustrated steps (an image_query on every step; software how-tos stay plain); "how to set up …" → steps; knowledge/dependency/topology graphs → network; plot instructions ask for `t` when the topic moves over time. How-to and graph hints now beat the image-generation intent ("how to draw a cat" is a guide; "draw me a cat" still makes an image), and all widget turns use the general model chain (the classifier had filed the pizza question as a "task" and a weaker model invented an "achar sauce" step).
  - **Verified**: 106 backend tests; `flutter analyze` 0 errors. Live on the running backend: "how to make a neapaliton pizza?" → steps widget, 9 steps, an image_query on every step, no web search, rendered as photo slides. Headless Chrome: wave animates (clock running), node drag and spring-back, gallery samples for all three.

## Phase 55: Requirements First (with Photos) for Things You Make
**Status**: Completed
- **Plan**: Guides for making something must list what's needed before the steps, and those items can have pictures too.
- **Implementation**:
  - **Widget**: `widget:steps` gains `requirements` (strings, `{item, amount?, image_query?}`, or groups `{group, items}`) and `requirements_image_query`. In slide view it is slide 1, "What you'll need" / "Before you start": a hero photo, groups, tick-off items with "x of y ready" (ticks survive slide changes), photo cards when items have pictures, and a "Got everything — start" button. The list view shows the same section above the steps. Amount placeholders like "–" are hidden.
  - **Prompt / pipeline**: the catalogue and the per-turn instruction say that whenever something is made or built (recipes, crafts, DIY, projects) `requirements` come FIRST with amounts, grouped, with image queries for key items; software how-tos get a prerequisites list.
  - **Image quality**: `/media/image-search` only keeps results whose title or URL mentions a word of the query (a celebrity poster had come back for "pizza stone") and returns 3 candidates; the client falls through to the next candidate when an image host refuses to serve one (basil and mozzarella were blank). The tick has a dark backing so it stays visible on bright photos.
  - **Verified**: 106 backend tests; `flutter analyze` 0 errors. Live: "how to make a neapolitan pizza?" → requirements in 4 groups (Dough, Sauce, Cheese & Toppings, Tools, 17 items, each with amount + photo) plus a hero photo, then 9 illustrated steps.

## Phase 56: Location-Aware News Briefing
**Status**: Completed
- **Plan**: "Tell me latest news today" returned a Brazil-centric global roundup for a user in Faridabad. A general news request should cover local (city, state), national (politics, economy, tech, sports, science) and world news.
- **Implementation**:
  - **Place from GPS** (`services/geo.py`): reverse geocoding (Nominatim, cached per ~1 km) turns the browser's coordinates into city / state / country. The system prompt now says where the user is and to prefer local → national → international results; the tool context gets `location`, so `news_search` picks regional publishers.
  - **Briefing pipeline** (`services/ai/news_briefing.py`): whole-message general news requests ("latest news today", "headlines", "what's happening") skip the LLM upfront planner and run a fixed plan of parallel news searches: city, state, national × 5 topics, world, world tech, world business. Topic requests ("AI news", "cricket news") still go to the planner. The answer gets a section-order instruction, and the layout planner now honours `news_briefing` (per section: heading, one-line overview, one NewsCard per story, no story-only paragraphs, no duplicate stories).
  - **Speed / quality**: briefing results skip the per-result LLM validation (sources are already trusted and 24 h fresh): 85 s → 53 s, first section at ~35 s. NewsCards are de-duplicated by URL/title while streaming. `executor.run/stream_run` accept a `plan_override`.
  - **Verified**: 124 backend tests (new `tests/test_news_briefing.py`). Live on the running backend with Faridabad coordinates: sections Faridabad & Haryana → National (Politics, Economy & Business, Technology, Sports, Science & Health) → International; 14 unique NewsCards with images from HT, India Today, TOI, Moneycontrol, ET, Indian Express, The Hindu, CNBC.

## Phase 57: News Card Redesign & Briefing Fixes
**Status**: Completed
- **Plan**: Fix the empty image area on news cards without pictures, a ```widget block showing as raw text inside a paragraph, and make the cards look better.
- **Implementation**:
  - **NewsCard redesign** (`presentation_engine/widgets.dart`): an image mosaic (hero + up to two stacked thumbnails, de-duplicated by host+path) with a colour-coded category tag on the photo (Politics red, Business amber, Tech accent, Sports green, Health sky, World violet, Local orange, …); a source row with the publisher's favicon (Google favicon service via `/media/proxy`) and relative time ("5h ago"); a headline with the repeated " - The Economic Times" / " | India Today" suffix removed; a 3-line summary; a coloured "Read full story →" whose arrow nudges on hover; and a hover lift with a stronger border and shadow (150 ms). The user's `HoverZoomWrapper` and full-screen gallery are kept.
  - **No empty picture area**: each photo tries wsrv.nl, then our own `/media/proxy`, and is dropped if both fail; with no photos left the card collapses to text with a coloured category edge.
  - **Widget fences in paragraphs**: a `widget:<type>{…}` squeezed onto one line (or into inline code) inside a Paragraph node is put back on its own lines, so it renders as the widget instead of raw text.
  - **Briefings**: instruction and layout rule now say no widget blocks or market numbers that aren't in the articles (the first run had invented Nifty/Sensex values).
  - **Verified**: 124 backend tests; `flutter analyze` 0 errors; live briefing in the browser shows the new cards with mosaics, tags, favicons and relative times.

## Phase 58: Flowchart, System Pipeline, Sankey, 3D Surface, 3D Molecule, Stock & Match Widgets
**Status**: Completed
- **Plan**: Add seven new interactive widgets, following the reference screenshots: a real flowchart (not a network tree), a system-pipeline diagram, a Sankey flow, a 3D surface z=f(x,y), a 3D ball-and-stick molecule/crystal, a live stock card and a cricket match scorecard. Also make intent detection pick each one reliably, without false hits.
- **Implementation** (client, `lib/ui/widgets_engine/`):
  - **`flowchart.dart`**:
    - Node kinds: start/end pills, process, decision diamond, input/output parallelogram, subprocess.
    - Layered layout: back-edge detection, longest-path ranks, barycenter ordering.
    - Orthogonal rounded edges with arrowheads and Yes/No labels.
    - Loops are dashed and routed round the side they start on.
    - Straight drops when the target sits underneath.
    - "Walk through the flow" (Prev/Next step) with marching dashes into the current step, plus a details panel (note + code).
  - **`pipeline.dart`**:
    - Numbered stage cards (fixed height) joined by arrows. The active stage glows and its arrows march.
    - Stats panel merges the global stats with the active stage's stats.
    - Details panel has Prev/Next stage and a sample payload.
  - **`sankey.dart`**:
    - Columns from longest path, one shared scale, bezier ribbons.
    - Hover tooltip "Flow: A → B".
    - Tap a node, or a "Highlight a path" chip, to focus its upstream and downstream flows.
  - **`surface3d.dart`**:
    - Formula presets (math_expressions) with parameter sliders and a resolution control.
    - Auto-rotate, drag to rotate.
    - Depth-sorted, Lambert-shaded mesh with wireframe; animates when the formula uses `t`.
    - Extrema stats.
  - **`molecule3d.dart`**:
    - Presets: water, methane, ammonia, CO₂, benzene, ethanol, NaCl 3×3×3, diamond/silicon. Custom atoms are supported, with bonds inferred by distance.
    - Hill-order formula; element legend.
    - Tap an atom for its details.
    - Rotation-speed and atom-size sliders.
  - **`stock.dart`**:
    - Loads its own live data.
    - Header: name, ticker, price, range change, 52-week range.
    - RSI(14) badge. Market cap, P/E, forward P/E and gross margin tiles (index tiles for ^NSEI etc.).
    - Ticker chips; SMA 20/50 and Volume toggles; 10D/1M/3M/6M/1Y ranges.
    - Price line with dashed and dotted SMAs, volume bars, legend.
  - **`match.dart`**:
    - Team score tiles (overs, CRR, target) and a result pill.
    - Worm chart with wicket falls as red dots / Over Manhattan toggle.
    - "Focus death overs" (T20 last 5, ODI last 10).
    - Charts only appear when real per-over data is supplied.
  - Registry, placeholder labels/skeletons and gallery samples for all seven; `ApiClient.fetchStock`.
- **Backend**:
  - **`routers/market.py`**: `GET /market/stock?symbol=` (auth).
    - Yahoo Finance v8 chart (1y daily: price, change, 52W high/low, close+volume points).
    - quoteSummary fundamentals with cookie+crumb.
    - 60 s cache; 404 for unknown symbols, 502 on upstream failure.
  - **`widget_intent.py`**: rules for:
    - flowchart: "flowchart", "flow diagram", "decision tree", "control flow";
    - pipeline: "architecture of", "system diagram", "X pipeline" when explained/shown, not "my CI pipeline is failing";
    - sankey: "sankey", "energy flow", "where does my budget go";
    - surface3d: "z = f(x,y)", "3d surface", "loss landscape";
    - molecule3d: "molecular structure", "3d model of methane", "crystal lattice";
    - stock: tickers / "share price" / indices, not "in stock" or "chicken stock";
    - match: "X vs Y score", "who won the match", not "credit score".
  - The stock hint needs no web search (the card fetches prices, and the model must never write prices). The match hint forces live search and forbids inventing scores. Catalogue and planner rule updated in `widgets_prompt.py`.
- **Verified**:
  - 149 backend tests pass.
  - `flutter analyze lib/ui/widgets_engine` reports no issues.
  - Release gallery screenshots: flowchart loop/straight drops, equal pipeline cards, Sankey, 3D surface, molecule, live NVDA card (RSI, fundamentals, SMA lines, volume), match worm → Manhattan → death-overs focus.

## Phase 59: README Redesign & Aiden Identity
- **README**: rewritten from scratch.
  - Covers features, request flow, widgets, voice mode, architecture, tech stack, project structure and quick start.
  - Five custom SVG illustrations in `docs/assets/`: `banner`, `flow`, `widgets`, `voice`, `architecture`. Every label was checked against the code (routes, provider chains, model names).
  - Quick start installs `psycopg[binary]`, because `alembic.ini` uses the psycopg driver and it is not in `requirements.txt`.
  - Dropped the old license badge (the repo has no LICENSE file) and the placeholder banner.
- **System prompt** (`context_builder.py`): the assistant is now named **Aiden**.
  - It introduces itself as Aiden and answers to the name.
  - It never calls itself Gemini, GPT or Llama, whichever provider serves the reply.
- **Verified**: all five SVGs rendered with Playwright Chromium and checked visually.

# Interactive chat widgets (archived)

Gemini-style rich answers (checklists, step guides, timelines, stat tiles, quizzes, tabs,
follow-up suggestion cards, heatmaps, treemaps, gauges, 16 chart kinds, and live formula plots
with sliders). The AI writes a fenced block whose language is `widget:<type>` and whose body is
one JSON object; the web client renders it as an interactive widget.

The feature was built in DEV_LOG Phase 51, rolled back, and **restored in Phase 52**. The live code
now lives in `apps/client/web/lib/ui/widgets_engine/` (theme constants moved to a private
`widget_tokens.dart`) and `apps/api/app/services/ai/context/widgets_prompt.py`, with turn routing in
`apps/api/app/services/ai/widget_intent.py`. This folder is kept only as the Phase 51 snapshot.

## What's in this folder

| Path | What it is |
|---|---|
| `backend/widgets_prompt.py` | The `WIDGETS_PROMPT` system-prompt section, the presentation-planner Paragraph line, and the upfront-planner rule, copied verbatim. |
| `client/lib/ui/widgets_engine/` | The Flutter widget engine: registry, chart engine (fl_chart), formula plots (math_expressions), quiz, checklist, and the debug `/#/widget-gallery` page. |
| `client/lib/ui/theme/` | Design tokens and shared widgets (`AppColors`, `AppText`, `AppPageHeader`, `GlassCard` …) that the widget engine imports. |

Still live in the backend (harmless without the prompt):
`PATCH /conversations/{id}/messages/{index}/widgets/{widget_id}` (saves checklist ticks) and
`apps/api/app/services/widget_state.py`, with tests in `apps/api/tests/test_widget_state.py`.

## How to restore

### Backend (`apps/api`)
1. `app/services/ai/context/context_builder.py`: paste the `WIDGETS_PROMPT` constant from
   `backend/widgets_prompt.py` near the top. Then end the system prompt's rule 7 line with
   `+ WIDGETS_PROMPT` (inside the same parentheses, before `) + loc_str + name_str`).
2. `app/services/ai/planner/presentation_planner.py`: add
   `from app.services.ai.context.context_builder import WIDGETS_PROMPT`. In both content prompts,
   replace the `- Paragraph: 'id', 'type', 'text'` line with `PRESENTATION_PLANNER_PARAGRAPH_LINE`,
   and add a `{WIDGETS_PROMPT}` line directly above `Raw Tool Data (Use this for precise arrays …`.
3. `app/services/ai/planner/upfront_planner.py`: add `UPFRONT_PLANNER_WIDGET_RULE` right after the
   "CRITICAL INSTRUCTION: If the request requires multiple independent facts …" line.

### Client (`apps/client/web`)
1. Copy `client/lib/ui/widgets_engine/` and `client/lib/ui/theme/` into `lib/ui/`.
2. `flutter pub add fl_chart math_expressions` (built against fl_chart 1.3.0, math_expressions 3.2.0).
3. `lib/ui/markdown/builders/code_block_builder.dart`: import `../../widgets_engine/widget_registry.dart`,
   change `return Container(` to `final codeBlock = Container(`, and end the method with:
   ```dart
   if (language.startsWith('widget:')) {
     return InteractiveWidgetBlock(
       type: language.substring('widget:'.length),
       source: textContent,
       fallback: codeBlock,
     );
   }
   return codeBlock;
   ```
4. `lib/ui/presentation_engine/renderer.dart` — `StreamingParser.parseStream` must skip JSON inside
   ``` fences, otherwise a one-line widget JSON replaces the whole answer:
   ```dart
   var inFence = false;
   for (var line in lines) {
     line = line.trim();
     if (line.isEmpty) continue;
     if (line.startsWith('```')) { inFence = !inFence; continue; }
     if (inFence || !line.startsWith('{')) continue;
     // … existing jsonDecode; also `continue` unless it is a Map with a 'type' key
   }
   ```
5. `lib/chat_view.dart`: wrap the assistant message body (`mdBody`) so widgets know their message:
   ```dart
   WidgetBlockScope(
     conversationId: chatState.conversationId,
     messageIndex: index - 1,
     isStreaming: chatState.isSending && index - 1 == chatState.messages.length - 1,
     onPrompt: (prompt) => ref.read(chatProvider.notifier).sendMessage(prompt),
     child: mdBody,
   ),
   ```
6. `lib/api_client.dart`: add
   ```dart
   Future<void> updateWidgetState(int conversationId, int messageIndex, String widgetId, List<String> checkedIds) async {
     try {
       await _dio.patch(
         '/conversations/$conversationId/messages/$messageIndex/widgets/${Uri.encodeComponent(widgetId)}',
         data: {'checked': checkedIds},
       );
     } on DioException catch (e) {
       throw Exception(e.response?.data?['detail'] ?? 'Failed to save');
     }
   }
   ```
7. Optional review page: in `main.dart`'s `onGenerateRoute`, route `/widget-gallery` (debug builds
   only, `kDebugMode`) to `WidgetGalleryPage()`.

The theme files reference only Flutter; the widget engine uses `apiClientProvider` from
`providers/auth_provider.dart` and `AiMessageRenderer` from `ui/markdown/`.

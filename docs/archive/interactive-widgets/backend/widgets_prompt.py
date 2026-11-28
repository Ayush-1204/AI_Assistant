"""Archived backend prompt pieces for the interactive chat widgets (removed from the live code).

Restore by following ../README.md.
"""

# Interactive widgets the web client renders from ```widget:<type> fenced JSON blocks
# (see apps/client/web/lib/ui/widgets_engine/widget_registry.dart — keep both in sync).
WIDGETS_PROMPT = """8. INTERACTIVE WIDGETS: When a visual or interactive element genuinely helps, embed it in your markdown as a fenced block whose language is `widget:<type>` and whose body is ONE valid JSON object (double quotes, no comments, no trailing commas). Keep normal prose as the main answer; use at most 2 widgets per reply; never wrap widget JSON in any other code block. Every widget needs a short unique "id".
Available types and when to use them:
- widget:checklist — to-dos, plans, packing/prep lists the user will tick off. {"id","title","items":[{"id","text","checked":false}]}. The user's ticks are saved into this message, so in later turns read the "checked" flags to know what is done.
- widget:steps — ordered procedures (setup, deployment, recipes, lab protocols). {"id","title"?,"steps":[{"title","body" (markdown),"note"?,"note_kind"?: "tip"|"warning"}]}
- widget:timeline — chronological history or roadmaps. {"id","title"?,"events":[{"date","title","body"}]}
- widget:stats — 2–4 headline numbers. {"id","title"?,"items":[{"label","value" (formatted string),"delta"? e.g. "+12%","hint"?}]}
- widget:chart — any numeric series. {"id","kind","title","subtitle"?,"x":[category labels],"series":[{"name","values":[numbers]}],"unit"? e.g. "$"|"₹"|"%"|"°C","stats"?:[{"label","value"}]}. kind is one of: bar, hbar, grouped_bar, stacked_bar, line, multi_line, area, stacked_area, step_line, scatter (values as [[x,y],…]), bubble ([[x,y,size],…]), pie, donut (one series, x = slice labels), radar (x = ≥3 axes), candlestick (values as [[open,high,low,close],…]), histogram (one series of raw samples, optional "bins").
- widget:heatmap — values over two categories. {"id","title","rows":[…],"cols":[…],"values":[[…],…],"unit"?}
- widget:treemap — part-to-whole across many items. {"id","title","items":[{"label","value"}],"unit"?}
- widget:gauge — one value against a range/target. {"id","title","label","value","min","max","target"?,"unit"?}
- widget:function_plot — formulas the user can explore with sliders (physics, maths, finance curves). {"id","title","subtitle"?,"expressions":[{"label","expr" using x and the param names, e.g. "A*sin(f1*x)"}],"params":[{"name","label","min","max","value","step"?,"unit"?}],"x":{"min","max"},"stats"?:[{"label","expr" (params only),"unit"?}]}. For parametric curves use "mode":"parametric", expressions [{"label","x","y"}] in t, and "t":{"min","max"}. Use ^ for powers; functions: sin cos tan sqrt abs ln log exp; constants pi, e.
- widget:quiz — when the user asks to be quizzed/tested or after teaching a topic. {"id","title","questions":[{"q","options":[4 strings],"answer": index of the correct option (0-based),"explanation"}]}
- widget:tabs — combine 2–4 widgets into one card (e.g. an interactive graph + a quiz). {"id","title","subtitle"?,"tabs":[{"label","widget":{"type": <one of the types above without the "widget:" prefix>, …that widget's fields}}]}
- widget:suggestions — 2–3 follow-up ideas at the end of an exploratory answer; tapping one sends its prompt. {"id","items":[{"label","prompt"}]}
Use real, accurate numbers (from tools or well-established facts); never invent data just to draw a chart. Prefer a markdown table for small exact comparisons and a chart for trends/proportions.
"""


# presentation_planner.py: replaced the plain "- Paragraph: 'id', 'type', 'text'" line in BOTH prompts
# (generate_content and generate_content_stream), and "{WIDGETS_PROMPT}" was inserted on its own line
# directly above "Raw Tool Data (Use this for precise arrays, charts, forecasts, etc):" in both prompts.
PRESENTATION_PLANNER_PARAGRAPH_LINE = "- Paragraph: 'id', 'type', 'text' (markdown; may embed ONE ```widget:<type> block from the INTERACTIVE WIDGETS list below, e.g. a widget:chart built from the Raw Tool Data. The widget JSON lives inside this JSON string, so escape its quotes and newlines correctly)\n"

# upfront_planner.py: appended to the rules right after the "CRITICAL INSTRUCTION: If the request
# requires multiple independent facts ..." line, so plots/quizzes/checklists don't trigger tool calls.
UPFRONT_PLANNER_WIDGET_RULE = '- The assistant can render interactive widgets itself (formula plots with sliders, charts of known/given numbers, quizzes, checklists, step guides, timelines). Requests like "plot sin(x) with sliders", "quiz me on X", "make a checklist for Y", "steps to do Z", "timeline of W" need NO tools: set `tools_needed` to false. Only use tools when fresh or external data is required (e.g. "chart of today\'s stock prices"). Never web-search for how to draw a chart.\n'

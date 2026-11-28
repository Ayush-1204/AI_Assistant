"""Deterministic detection of turns that should be answered with an interactive widget.

The LLM still writes the widget, but *whether* a turn gets one (and which type) is decided here
with explicit, tested rules instead of hoping the model notices a paragraph in the system prompt.
"""
import re
from dataclasses import dataclass

# Words that mean "draw this for me".
_VISUAL = r"\b(plot|plots|plotting|graph|graphs|graphing|chart|charts|visuali[sz]e|visuali[sz]ation|draw|sketch|interactive)\b"

_FORMULA = re.compile(
    r"\b(sin|cos|tan|sine|cosine|tangent|log|ln|exp|sqrt|equation|equations|function|functions|formula|"
    r"parabola|hyperbola|polynomial|quadratic|cubic|exponential|logarithmic|wave|waves|curve|curves|derivative|"
    r"integral|projectile|trajectory|oscillat\w*|pendulum|harmonic|slider|sliders)\b"
    r"|y\s*=|f\s*\(\s*x\s*\)|x\s*\^\s*\d|x\s*\*\*\s*\d"
)

_CHART_KIND = re.compile(
    r"\b(bar|pie|line|donut|doughnut|radar|scatter|area|bubble|candlestick|stacked)\s+(chart|graph|plot)s?\b"
    r"|\b(histogram|heatmap|heat map|treemap)\b"
)

_DATA = re.compile(
    r"\b(growth|trend|trends|share|shares|breakdown|distribution|over time|over the (?:last|past)|"
    r"by (?:year|month|quarter|country|region|state|category|sector)|population|gdp|revenue|sales|price|prices|"
    r"market|compare|comparison|vs\.?|versus|percentage|percent|statistics|stats|data|inflation|rate|rates|"
    r"usage|budget|expenses|spending|scores|marks|emissions|literacy|unemployment|per capita|"
    r"\d{4}\s*(?:-|to|–)\s*\d{4})\b"
)

# Needs fresh numbers, so it should still go through the tool planner (web search etc.).
_LIVE = re.compile(
    r"\b(today|todays|today's|tonight|current|currently|latest|live|right now|this (?:week|month|quarter|year)|"
    r"recent|real[- ]time|stock|stocks|share price|nifty|sensex|nasdaq|crypto|bitcoin|btc|eth|weather|forecast|"
    r"exchange rate|yesterday)\b"
)

_QUIZ = re.compile(
    r"\b(quiz me|quiz (?:on|about)|give me (?:a )?quiz|make (?:me )?(?:a )?quiz|create (?:a )?quiz|"
    r"test me|test my (?:knowledge|understanding)|mcqs?|multiple[- ]choice|practice questions|"
    r"flash ?cards? quiz)\b"
)

_CHECKLIST = re.compile(r"\b(check ?list|to-?do list|packing list|prep(?:aration)? list|shopping list|grocery list)\b")
_CHECKLIST_CREATE = re.compile(
    r"\b(make|create|build|give|prepare|draft|write|generate|need|want|plan|suggest|put together)\b|^\s*(a\s+)?(check ?list|to-?do list|packing list)\b"
)
# "what's on my to-do list" / "add milk to my shopping list" are task-tool requests, not new widgets.
_CHECKLIST_EXISTING = re.compile(r"\bmy\s+(check ?list|to-?do list|todo|tasks?|shopping list|grocery list)\b|\b(add|remove|delete|mark)\b")

_TIMELINE = re.compile(r"\b(timeline|history of|evolution of|roadmap|chronology|chronological|key events|milestones of)\b")

_STEPS = re.compile(
    r"\b(steps to|steps for|step[- ]by[- ]step|walk me through|instructions (?:to|for)|"
    r"how (?:to|do i|can i|should i|would i) (?:set ?up|install|deploy|configure|build|create|make|connect|"
    r"migrate|upgrade|publish|host|run|compile)|guide (?:to|for) (?:setting up|installing|deploying|configuring))\b"
)

# Physical how-tos (recipes, crafts, DIY): steps illustrated with a photo per step.
_ILLUSTRATED_STEPS = re.compile(
    r"\b(how (?:to|do i|can i|should i|do you|would i) (?:make|cook|bake|prepare|brew|grill|roast|fry|knead|"
    r"craft|knit|crochet|sew|fold|origami|plant|grow|prune|repot|clean|fix|repair|replace|change|paint|draw|"
    r"sketch|tie|wrap|assemble|decorate|build a (?:shelf|table|desk|birdhouse|bookshelf|planter|bench))|"
    r"recipe (?:for|of)|steps? to (?:make|cook|bake|prepare|brew|craft|knit|sew|fold|plant|grow|clean|fix|repair|paint|draw))\b"
)
# Software / abstract "make" targets stay as plain steps.
_SOFTWARE_TARGET = re.compile(
    r"\b(app|website|web ?site|api|server|bot|script|program|function|database|docker|container|repo|repository|"
    r"website|game|model|dataset|pipeline|backend|frontend|extension|plugin|package|cli|component)\b"
)

_NETWORK = re.compile(
    r"\b(network graph|knowledge graph|dependency graph|relationship graph|relationships? map|force[- ]directed|"
    r"mind ?map|graph of (?:the )?(?:relationships|connections|dependencies|links)|"
    r"(?:system|network|service|microservices?) topology|topology (?:of|graph|diagram))\b"
)
_NETWORK_WEAK = re.compile(r"\b(network|connections|relationships|dependencies|interconnected|connected to)\b")


_FLOWCHART = re.compile(
    r"\b(flow ?charts?|flow diagram|process (flow|diagram|map)|decision (tree|flow|diagram)|workflow (diagram|chart)|"
    r"algorithm (flow|diagram|chart)|control flow|logic flow|flow of (the )?(logic|algorithm|process|program|control))\b"
)
_PIPELINE_STRONG = re.compile(
    r"\b(system diagram|architecture diagram|pipeline diagram|data ?flow diagram|block diagram|request lifecycle|"
    r"lifecycle of an? (http )?request)\b"
)
_PIPELINE_WORD = re.compile(r"\b(pipeline|architecture|data ?flow|request flow|end[- ]to[- ]end flow|stages of)\b")
_PIPELINE_CUE = re.compile(
    r"\b(explain|show|diagram|visuali[sz]e|walk me through|how does|how do|break ?down|stages|overview|draw|map out|works?)\b"
)
_TROUBLE = re.compile(r"\b(failing|failed|fails|error|errors|broken|fix|debug|not working|crash\w*)\b")
_SANKEY = re.compile(
    r"\b(sankey|flow of (money|funds|energy|traffic|users|budget|cash|revenue)|"
    r"where (does|do) (my|the|our|their) (\w+ )?(money|budget|salary|energy|traffic|users|spending) go|"
    r"(budget|money|cash|energy|traffic|revenue|spending) (flow|flows|split|allocation)|energy flows?)\b"
)
_SURFACE = re.compile(
    r"(\b3d (surface|plot|graph|function)|\bsurface plot|z\s*=\s*f\s*\(\s*x\s*,\s*y\s*\)|\bplot z\s*=|"
    r"\bloss (surface|landscape)|\bsaddle (point|surface)|\bheight ?map|\bparaboloid|\bhyperboloid)"
)
_MOLECULE = re.compile(
    r"\b(molecul(e|ar) (structure|model|geometry|shape)|crystal (structure|lattice)|lattice structure|unit cell|"
    r"ball[- ]and[- ]stick|3d (model|structure) of|(chemical|molecular) structure|"
    r"(show|draw|visuali[sz]e|model) (me )?(an? |the )?(\w+ )?molecule|"
    r"(structure|shape|geometry|model) of (an? |the )?(water|methane|ammonia|benzene|ethanol|co2|carbon dioxide|nacl|"
    r"sodium chloride|table salt|salt crystal|diamond|silicon)( molecule| crystal)?)\b"
)
_STOCK = re.compile(
    r"\b(stocks?|share price|shares of|ticker|nifty|sensex|nasdaq|dow jones|s&p ?500|market cap|p/?e ratio|"
    r"stock price|equity|share market|stock market)\b"
)
_NOT_STOCK = re.compile(r"\b(in stock|out of stock|stock up|stocking|livestock|stock photo|chicken stock|vegetable stock)\b")
_MATCH_WORD = re.compile(r"\b(score|scores|scorecard|who won|result|live)\b")
_SPORT = re.compile(
    r"\b(match|vs\.?|versus|cricket|t20i?|odi|ipl|test match|innings|football|soccer|premier league|la liga|nba|game)\b"
)
_NOT_MATCH = re.compile(r"\b(credit score|exam|marks|grade|cibil|score in (my )?(test|exam))\b")


@dataclass(frozen=True)
class WidgetHint:
    type: str
    needs_live_data: bool
    instruction: str


_EXTRA = {
    "quiz": " with 5 questions unless a different number was asked for",
    "checklist": ", grouping related items; keep it to 6–15 items",
    "function_plot": (
        " with a slider for every adjustable parameter; if the phenomenon changes over time (waves, beats,"
        " oscillations, orbits) use t for time so it animates in real time"
    ),
    "illustrated_steps": (
        ": FIRST a \"requirements\" list of everything needed (ingredients / materials / tools, each with its amount,"
        " grouped, with an \"image_query\" on the key items) plus a \"requirements_image_query\" for the"
        " everything-laid-out photo; then 5–10 steps, each with a short title, a concise markdown body (quantities, times, temperatures),"
        " tips/warnings as notes, and an \"image_query\" on EVERY step describing what that step looks like"
        " (e.g. \"kneading pizza dough on a floured counter\") so each step shows a real photo;"
        " don't number the step titles (the widget numbers them)"
    ),
    "network": ": 5–25 nodes with short labels, grouped into 2–4 meaningful groups, edges weighted 1–4 by importance",
    "chart": ". Pick the most suitable chart kind and use accurate, well-established numbers; if you don't know reliable figures, say so instead of inventing them",
    "steps": (
        "; if something is being made or built, start with a \"requirements\" list of prerequisites / tools /"
        " materials before the steps; don't number the step titles (the widget numbers them)"
    ),
    "timeline": " in chronological order",
    "flowchart": (
        ": 6–16 nodes with exactly one start node and at least one end node; decisions are short yes/no questions"
        " whose outgoing edges are labelled \"Yes\"/\"No\"; loops go back to an earlier node; labels of at most"
        " 6 words; give every node a one-sentence \"note\" explaining it"
    ),
    "pipeline": (
        ": 3–8 stages in order, each with a short title, a subtitle or metric, a 1–2 sentence detail and, where it"
        " helps, a small sample payload; add 1–3 overall stats and per-stage stats if there are real numbers"
    ),
    "sankey": (
        ": nodes in 3–4 named columns (\"columns\"), links with numeric values that balance at every node"
        " (inflow = outflow) and a \"unit\"; use the user's numbers or well-established figures, never made-up data"
    ),
    "surface3d": (
        ": a formula in x and y (use ^ for powers, t for time if it should animate), sliders for its"
        " parameters, a sensible x/y range, and 2–3 related surfaces as presets when helpful"
    ),
    "molecule3d": (
        ": use \"preset\" (and \"presets\" for related structures) when it is one of water, methane, ammonia, co2,"
        " benzene, ethanol, nacl, diamond, silicon; otherwise give \"atoms\" (element and x, y, z in ångström with"
        " realistic geometry) and \"bonds\" as [i, j, order]"
    ),
    "stock": (
        ": put Yahoo Finance ticker symbols in \"symbols\" (e.g. AAPL, NVDA, RELIANCE.NS, TCS.NS, ^NSEI for NIFTY 50,"
        " ^BSESN for Sensex; up to 3 to compare) and a \"range\" (10D/1M/3M/6M/1Y). The widget loads live prices"
        " itself, so never write prices or financial figures yourself; keep the text to a sentence of context"
    ),
    "match": (
        ": both teams with runs, wickets, overs, run rate and target from the search results, plus the result or"
        " status; include \"overs\" (runs in each over per team) and \"wickets\" (over of each wicket) ONLY if the"
        " sources list them over by over, never estimate or invent them"
    ),
}


def _instruction(widget_type: str, needs_live_data: bool, variant: str | None = None) -> str:
    no_tools = "" if needs_live_data else " No web search is needed for this."
    return (
        f"\n\n(Format: write a short intro, then exactly one ```widget:{widget_type} block following the "
        f"INTERACTIVE WIDGETS rules in your instructions{_EXTRA[variant or widget_type]}.{no_tools})"
    )


def _hint(widget_type: str, text: str, variant: str | None = None) -> WidgetHint:
    # Scores need a live search; stock widgets fetch their own market data (no search needed).
    live = widget_type == "match" or (bool(_LIVE.search(text)) and widget_type in ("chart", "timeline", "pipeline"))
    return WidgetHint(widget_type, live, _instruction(widget_type, live, variant))


def detect_widget(prompt: str | None) -> WidgetHint | None:
    """Returns the widget a turn should be answered with, or None to leave it to the model."""
    if not prompt:
        return None
    text = prompt.strip().lower()
    if not text or len(text) > 2000:
        # Very long inputs are usually pasted documents; don't force a format on them.
        return None

    if _QUIZ.search(text):
        return _hint("quiz", text)

    if _CHECKLIST.search(text) and _CHECKLIST_CREATE.search(text) and not _CHECKLIST_EXISTING.search(text):
        return _hint("checklist", text)

    # Specific diagram types first, so generic "plot / graph / steps" rules can't steal them.
    if _FLOWCHART.search(text):
        return _hint("flowchart", text)
    if _SANKEY.search(text):
        return _hint("sankey", text)
    if _MOLECULE.search(text):
        return _hint("molecule3d", text)
    if _SURFACE.search(text):
        return _hint("surface3d", text)
    if _STOCK.search(text) and not _NOT_STOCK.search(text):
        return _hint("stock", text)
    if _MATCH_WORD.search(text) and _SPORT.search(text) and not _NOT_MATCH.search(text):
        return _hint("match", text)
    if (_PIPELINE_STRONG.search(text) or (_PIPELINE_WORD.search(text) and _PIPELINE_CUE.search(text))) and not _TROUBLE.search(text):
        return _hint("pipeline", text)

    if _NETWORK.search(text):
        return _hint("network", text)

    visual = re.search(_VISUAL, text)
    if visual and _FORMULA.search(text) and not _CHART_KIND.search(text):
        return _hint("function_plot", text)
    if _CHART_KIND.search(text) or (visual and (_DATA.search(text) or _LIVE.search(text))):
        return _hint("chart", text)
    if visual and _NETWORK_WEAK.search(text):
        return _hint("network", text)

    if _TIMELINE.search(text):
        return _hint("timeline", text)

    if _ILLUSTRATED_STEPS.search(text) and not _SOFTWARE_TARGET.search(text):
        return _hint("steps", text, variant="illustrated_steps")
    if _STEPS.search(text):
        return _hint("steps", text)

    return None

"""When does a turn get an interactive widget, and which one (widget_intent.detect_widget + routing)."""
import asyncio
from types import SimpleNamespace

import pytest

from app.services.ai.ai_service import _append_turn_instruction, _resolve_widget_hint, _skip_tools
from app.services.ai.planner.executor import AgentExecutor
from app.services.ai.widget_intent import detect_widget


@pytest.mark.parametrize("prompt,expected", [
    # quiz
    ("Quiz me on operating systems", "quiz"),
    ("give me a quiz about the French revolution", "quiz"),
    ("Test my knowledge of SQL joins", "quiz"),
    ("10 MCQs on photosynthesis please", "quiz"),
    # checklist
    ("Make a packing list for a 3 day trek", "checklist"),
    ("create a checklist for launching my app", "checklist"),
    ("I need a to-do list for moving house", "checklist"),
    # function plot
    ("Plot two interfering sine waves with sliders", "function_plot"),
    ("graph y = x^2 - 3x + 2", "function_plot"),
    ("visualise projectile motion for different launch angles", "function_plot"),
    ("draw a damped pendulum curve", "function_plot"),
    # chart
    ("Make a pie chart of India's energy mix", "chart"),
    ("chart the population growth of Japan since 1950", "chart"),
    ("plot GDP of the top 5 economies", "chart"),
    ("show a bar chart comparing Python and Java usage", "chart"),
    ("histogram of these exam scores: 55, 62, 70, 81, 90", "chart"),
    # timeline
    ("history of the roman army", "timeline"),
    ("Timeline of the space race", "timeline"),
    ("evolution of the iPhone", "timeline"),
    # steps
    ("steps to set up a python venv", "steps"),
    ("How do I deploy a FastAPI app to Railway?", "steps"),
    ("walk me through configuring nginx as a reverse proxy", "steps"),
    ("how to set up docker on ubuntu", "steps"),
    # illustrated steps (recipes / physical how-tos)
    ("how to make a neapaliton pizza?", "steps"),
    ("How do I bake sourdough bread", "steps"),
    ("recipe for butter chicken", "steps"),
    ("how to draw a cat", "steps"),
    # network
    ("show me a knowledge graph of the Greek gods", "network"),
    ("visualize the dependencies between these microservices", "network"),
    ("draw the network topology of a typical web app", "network"),
    # flowchart
    ("make a flowchart of the login process", "flowchart"),
    ("draw a flow diagram for order checkout", "flowchart"),
    ("decision tree for choosing a laptop", "flowchart"),
    ("show the control flow of binary search", "flowchart"),
    # system pipeline
    ("explain the ML training pipeline", "pipeline"),
    ("show me the architecture of a web app", "pipeline"),
    ("system diagram of a voice assistant", "pipeline"),
    # sankey
    ("sankey of where my salary goes", "sankey"),
    ("show the energy flow in a power plant", "sankey"),
    ("where does our marketing budget go", "sankey"),
    # 3D surface
    ("plot z = sin(x)*cos(y) in 3d", "surface3d"),
    ("show me a loss landscape", "surface3d"),
    # 3D molecule / crystal
    ("show the molecular structure of benzene", "molecule3d"),
    ("3d model of methane", "molecule3d"),
    ("crystal lattice of NaCl", "molecule3d"),
    # stocks (live data loaded by the widget)
    ("how is NVDA stock doing", "stock"),
    ("show reliance share price", "stock"),
    ("nifty today", "stock"),
    # match scores
    ("india vs new zealand score", "match"),
    ("who won the ipl match yesterday", "match"),
])
def test_detects_widget_type(prompt, expected):
    hint = detect_widget(prompt)
    assert hint is not None, prompt
    assert hint.type == expected
    assert f"```widget:{expected}" in hint.instruction


@pytest.mark.parametrize("prompt", [
    "what's the capital of France",
    "draw me a cat in a spacesuit",
    "what's on my to-do list?",
    "add milk to my shopping list",
    "remind me to call mom at 6",
    "explain how TCP works",
    "show my browser history",
    "hi",
    "",
    None,
])
def test_no_widget_for_ordinary_turns(prompt):
    assert detect_widget(prompt) is None


def test_recipes_get_a_photo_per_step_but_software_how_tos_do_not():
    recipe = detect_widget("how to make a neapolitan pizza?")
    assert recipe and recipe.type == "steps"
    assert "image_query" in recipe.instruction and not recipe.needs_live_data
    # Things you make: requirements (ingredients / materials / tools) come first, with photos.
    assert recipe.instruction.index('"requirements"') < recipe.instruction.index("5–10 steps")
    assert "requirements_image_query" in recipe.instruction

    software = detect_widget("how to make a website with flask")
    assert software and software.type == "steps"
    assert "image_query" not in software.instruction
    assert '"requirements"' in software.instruction


def test_moving_phenomena_ask_for_animation():
    hint = detect_widget("plot a travelling sine wave")
    assert hint and hint.type == "function_plot"
    assert "animates in real time" in hint.instruction


def test_no_network_widget_for_ordinary_network_talk():
    assert detect_widget("my network is slow today") is None


@pytest.mark.parametrize("prompt", [
    "my CI pipeline is failing",          # troubleshooting, not a diagram
    "is this jacket in stock?",           # shopping, not markets
    "what's my credit score",             # not a match
    "add chicken stock to the soup",
])
def test_lookalike_phrases_do_not_trigger_diagrams(prompt):
    assert detect_widget(prompt) is None


def test_live_data_rules_for_stock_and_match():
    stock = detect_widget("how is NVDA stock doing")
    assert stock and not stock.needs_live_data          # the widget fetches its own market data
    assert "never write prices" in stock.instruction
    match = detect_widget("india vs new zealand score")
    assert match and match.needs_live_data              # scores need a web search
    assert "never estimate or invent" in match.instruction


def test_live_data_charts_still_use_tools():
    # Market indices get the live stock card (it loads its own prices).
    nifty = detect_widget("chart of today's NIFTY 50 movement")
    assert nifty and nifty.type == "stock"

    hint = detect_widget("chart of today's petrol prices across indian cities")
    assert hint and hint.type == "chart" and hint.needs_live_data
    assert not _skip_tools(hint)
    assert "No web search" not in hint.instruction

    hint = detect_widget("plot sin(x) and cos(x)")
    assert hint and not hint.needs_live_data
    assert _skip_tools(hint)


@pytest.mark.parametrize("intent,prompt,expected_intent,expected_type", [
    # The classifier sometimes sends plots to image generation / the sandbox: the widget wins.
    ("image_generation", "draw a sine wave with sliders", "general", "function_plot"),
    ("antigravity", "plot GDP growth of India", "general", "chart"),
    # Explicit special pipelines keep the turn and get no hint.
    ("image_generation", "draw me a cat", "image_generation", None),
    ("image_generation", "how to draw a cat", "general", "steps"),
    ("deep_research", "timeline of the cold war", "deep_research", None),
    ("swarm", "make a checklist for a release", "swarm", None),
    # Ordinary intents just get the hint.
    ("task", "make a checklist for my move", "general", "checklist"),
    ("task", "how to make a neapolitan pizza?", "general", "steps"),
    ("general", "what's the weather like", "general", None),
])
def test_routing(intent, prompt, expected_intent, expected_type):
    new_intent, hint = _resolve_widget_hint(prompt, intent, images=None)
    assert new_intent == expected_intent
    assert (hint.type if hint else None) == expected_type


def test_no_hint_when_images_attached():
    intent, hint = _resolve_widget_hint("plot this data", "vision", images=["data:image/png;base64,AAAA"])
    assert intent == "vision" and hint is None


def test_instruction_goes_on_current_user_turn_only():
    messages = [
        {"role": "system", "content": "sys"},
        {"role": "user", "content": "earlier"},
        {"role": "assistant", "content": "ok"},
        {"role": "user", "content": "quiz me on OS"},
    ]
    original_last = messages[-1]
    _append_turn_instruction(messages, "\n\n(Format: widget)")
    assert messages[-1]["content"] == "quiz me on OS\n\n(Format: widget)"
    assert original_last["content"] == "quiz me on OS"  # the stored dict is not mutated
    assert messages[1]["content"] == "earlier"


def test_widget_turn_skips_upfront_planner():
    """A hinted turn streams straight from the model: no plan, no web search."""

    class _Router:
        def __init__(self):
            self.streamed = []

        async def stream_chat(self, messages, tools=None, intent="general"):
            self.streamed.append(messages)
            yield "Here is your quiz"

    router = _Router()
    planner = SimpleNamespace(provider=router)
    orchestrator = SimpleNamespace(registry={})
    executor = AgentExecutor(planner, orchestrator, strategy=None)

    async def _fail(*args, **kwargs):
        raise AssertionError("upfront planner must not run for widget turns")

    executor.upfront.generate_plan = _fail

    async def run():
        return [c async for c in executor.stream_run("quiz me", {}, [{"role": "user", "content": "quiz me"}], [], skip_tools=True)]

    chunks = asyncio.run(run())
    assert any("Here is your quiz" in c for c in chunks)
    assert len(router.streamed) == 1

<div align="center">

<img src="docs/assets/banner.svg" alt="Aiden: your personal AI that talks, plans, remembers and shows its answers as live, interactive widgets" width="100%">

<br>

<img src="https://img.shields.io/badge/Python-3.12-3776AB?logo=python&logoColor=white" alt="Python 3.12">
<img src="https://img.shields.io/badge/FastAPI-async-009688?logo=fastapi&logoColor=white" alt="FastAPI">
<img src="https://img.shields.io/badge/Flutter-Web-02569B?logo=flutter&logoColor=white" alt="Flutter">
<img src="https://img.shields.io/badge/PostgreSQL-pgvector-4169E1?logo=postgresql&logoColor=white" alt="PostgreSQL + pgvector">
<img src="https://img.shields.io/badge/LLMs-Gemini%20·%20Groq%20·%20OpenRouter%20·%20Ollama-8B5CF6" alt="LLM providers">

</div>

**Aiden** is a full-stack personal AI assistant. You chat with it or talk to it, and it searches the web, reads your documents, manages your calendar and tasks, runs code, and remembers what matters about you. Instead of walls of text, it answers with image galleries, charts, flowcharts and 3D models you can interact with, right inside the conversation.

## ✨ What Aiden can do

| | |
|---|---|
| 💬 **Chat that streams** | Token-by-token replies with markdown, LaTeX, code highlighting, tables and image galleries. Edit or regenerate any message. |
| 🎙️ **Voice mode** | Hands-free conversation with a live animated orb. Speech is transcribed by Whisper and answered out loud with a four-provider TTS fallback chain. |
| 🧠 **Long-term memory** | Facts about you are pulled out of conversations in the background and used to personalise later answers. |
| 📚 **Your documents** | Upload PDFs, DOCX, TXT or MD. They are chunked, embedded and searched with hybrid vector + keyword retrieval. |
| 🛠️ **25+ tools** | Web, news and image search, Wikipedia, arXiv, Wolfram Alpha, weather, a Python sandbox, a headless browser, Google Calendar / Gmail / Drive / Tasks and more. |
| 📊 **Interactive widgets** | 20 widget types: charts, flowcharts, sankeys, gauges, stock cards, 3D molecules, quizzes and more. |
| 📰 **Location-aware briefings** | News and answers prefer what is local to you, then national, then global. |
| ⏰ **Proactive jobs** | Cron-style scheduled tasks and reminders that run on their own and notify you. |
| 🖥️ **Desktop control** | On Windows it can launch apps and adjust volume and brightness. |
| 🎨 **Image generation** | Create or edit images from a prompt, saved straight to your library. |
| 🔒 **Security built in** | JWT auth, SSRF protection on every fetch, a prompt-injection scanner, and remote skill installs off by default. |

## 🔄 How it works

<img src="docs/assets/flow.svg" alt="Request flow: you ask, Aiden understands, plans, acts with tools, streams the answer, and remembers" width="100%">

A classifier routes each message to the right path. Everyday questions go through the planner and executor. Images go to a vision model, `deep research` runs multi-hop research, and coding tasks can use a multi-agent swarm or the cloud sandbox. Every LLM call goes through a **provider router** that picks a model for the intent (fast, coding, reasoning, vision, long documents) and falls back to the next provider if one fails or hits a rate limit.

## 📊 Answers you can touch

<img src="docs/assets/widgets.svg" alt="Examples of interactive widgets: charts, flowcharts, sankey, gauge, 3D molecule, stock card, network graph and quiz" width="100%">

Ask *"explain how TCP handshakes work"* and you get a flowchart you can step through. *"Compare these phones"* gives you a chart. *"Show me caffeine"* gives you a molecule you can rotate.

## 🎙️ Voice mode

<img src="docs/assets/voice.svg" alt="Voice pipeline: microphone to Whisper speech-to-text, to Aiden, to a text-to-speech fallback chain, to the speaker" width="100%">

A **fast brain** speaks a short filler the moment you stop talking, so there is no dead air while the full pipeline fetches results. The answer is then spoken sentence by sentence as it streams.

## 🏗️ Architecture

<img src="docs/assets/architecture.svg" alt="Architecture: Flutter client talks to the FastAPI backend over REST, SSE and WebSocket; the backend uses an LLM provider router, PostgreSQL with pgvector, voice providers and external integrations" width="100%">

## 🧰 Tech stack

| Layer | Technology |
|---|---|
| **Frontend** | Flutter (web), Riverpod, Dio, fl_chart, flutter_markdown, flutter_math, Syncfusion PDF viewer |
| **Backend** | FastAPI, Python 3.12, Pydantic v2, async SQLAlchemy 2, Alembic, structlog |
| **Database** | PostgreSQL 17 with pgvector (Docker) |
| **LLMs** | Google Gemini, Groq (GPT-OSS, Qwen), OpenRouter, Ollama for local models |
| **Retrieval** | Gemini / Ollama embeddings, pgvector + keyword search fused with Reciprocal Rank Fusion |
| **Voice** | Groq Whisper (STT) · Deepgram Aura, ElevenLabs, Groq Orpheus, Edge TTS |
| **Tools** | Tavily, DuckDuckGo, Playwright, E2B, Wolfram Alpha, Open-Meteo, Google Workspace APIs |
| **Background** | In-process asyncio scheduler with `croniter`, Firebase push and email notifications |

<details>
<summary><b>📁 Project structure</b></summary>

```
AI_Assistant/
├── apps/
│   ├── api/                  FastAPI backend
│   │   ├── app/
│   │   │   ├── routers/      HTTP + WebSocket endpoints
│   │   │   ├── services/ai/  planner, providers, tools, memory, context
│   │   │   ├── services/     documents, retrieval, voice, scheduler, notifications
│   │   │   ├── security/     SSRF guard, injection scanner, credential stripper
│   │   │   └── db/models/    SQLAlchemy models
│   │   ├── alembic/          database migrations
│   │   └── tests/
│   └── client/web/           Flutter app
│       └── lib/
│           ├── ui/widgets_engine/      the 20 interactive widgets
│           ├── ui/presentation_engine/ galleries, cards, layouts
│           └── ui/markdown/            markdown, code and LaTeX rendering
├── docs/                     architecture, API, database notes
├── docker-compose.yml        Postgres + pgvector
└── DEV_LOG.md                build log, phase by phase
```

</details>

## 🚀 Quick start

**You need:** Python 3.12, Flutter 3, Docker, and a [Gemini API key](https://aistudio.google.com/apikey).

**1. Start the database**

```bash
docker compose up -d
```

**2. Run the API**

```bash
cd apps/api
python -m venv venv
source venv/bin/activate          # Windows: venv\Scripts\activate
pip install -r requirements.txt "psycopg[binary]"
playwright install chromium       # for the browser tool

cp .env.example .env              # set SECRET_KEY and GEMINI_API_KEY
alembic upgrade head
uvicorn app.main:app --reload
```

The API runs at `http://localhost:8000` (interactive docs at `/docs`). The scheduler starts with it.

**3. Run the app**

```bash
cd apps/client/web
flutter pub get
flutter run -d chrome
```

> [!TIP]
> Only `DATABASE_URL`, `SECRET_KEY` and `GEMINI_API_KEY` are required. Add `GROQ_API_KEY` for faster replies and voice, `TAVILY_API_KEY` for better web search, and the Google OAuth keys for Calendar and Gmail. Every option is documented in [`apps/api/.env.example`](apps/api/.env.example).

**Run the tests**

```bash
cd apps/api
pip install -r requirements-dev.txt
pytest tests
```

## 📖 More

- [`DEV_LOG.md`](DEV_LOG.md): how Aiden was built, across 58 phases
- [`docs/`](docs/): architecture, API, database and security notes

<div align="center">
<br>
<sub>Built by <a href="https://github.com/Ayush-1204">Ayush Verma</a></sub>
</div>

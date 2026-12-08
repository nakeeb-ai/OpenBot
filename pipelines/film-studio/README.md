# Autonomous Film Studio (`pipelines/film-studio`)

100% free/open-source multi-agent short film pipeline orchestrated on a shared task board.

## Agents & Stages
1. **Showrunner** (`idea_and_script`) — concept, logline, runtime cap (`<= 60s`).
2. **Screenwriter** (`idea_and_script`) — 5-scene structured script (OpenRouter `:free` LLM when `OPENROUTER_API_KEY` is set, with deterministic offline fallback).
3. **Storyboard / Art Director** (`storyboard_and_assets`) — 1920×1080 cinematic frames.
4. **Voice** (`voice_and_music`) — free Edge TTS narration + procedural royalty-free ambient soundtrack.
5. **Editor** (`edit_and_subtitles`) — FFmpeg 1080p H.264/AAC assembly + aligned `.srt` subtitles.
6. **QC / Distributor** (`qc_review_gate`) — verifies video+audio streams, `>= 1920x1080`, duration `<= 60s`, and subtitles before promoting to `review/<project_id>/`.

## Usage
```bash
python3 pipelines/film-studio/run_studio.py --idea "Your short film concept" --max-seconds 60
```

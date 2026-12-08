---
name: divoom
description: Control the Divoom Timebox Evo 16x16 pixel display and speaker on this Mac. Use when the user asks to show something on the Divoom, Timebox, pixel display or "the screen in the room" — pixel art, animations, multi-scene shows, scrolling text, images or GIFs, a clock, a mood light, effects, a scoreboard — or to change its brightness or volume.
---

# Divoom Timebox Evo

The Timebox Evo is a 16 × 16 RGB LED display with a speaker. The **Divoom Control** macOS app holds the Bluetooth link; the `divoom` MCP server talks to it and starts it when needed.

**Put real craft into what you show.** A single still image or one line of text is the minimum, not the goal. When the user asks for something to be shown, think like a pixel animator: a character that moves, blinks and reacts; a scene that builds up; text that arrives between animated beats; transitions between scenes. Aim for something a person would stop and watch.

**Draw what was asked, as it really looks.** A scene of a forest at dusk is trees, a dusk sky and maybe a deer, in the colors of a real dusk. Do not add neon, synthwave or cyberpunk styling, rainbow or hue-cycling palettes, glowing grids, or floating abstract shapes unless the user asks for that style. Every pixel group stands for something in the scene.

**Make each scene its own.** In a show with several scenes, change the time of day, weather, distance (wide, close-up, detail), viewpoint and palette from one scene to the next, so no two scenes look like recolors of each other.

## Tools

| Goal | Tool |
|------|------|
| Multi-scene show (default for anything with more than one beat) | `show_sequence` |
| Talking mascot toy (listens on the Timebox mic, answers with mood + text) | `start_talk_mode`, `ask_mascot` |
| Built-in Claude mascot show (45 s loop, with live agents and token scenes) | `show_claude_mascot` |
| Looping frame animation | `show_animation` (`frames`, `palette`, `fps` or `durations`, `loop`) |
| One still picture | `show_pixel_art` (`rows`, `palette`) |
| Scrolling message | `show_text` (`text`, `color` hex or `rainbow`, `background`, `speed`, `size`) |
| YouTube video at 16 × 16, repeats until something else is shown | `play_youtube` (`url`, `sound`, `volume` 0–100, `loop`, `fps`) |
| Image or GIF file | `show_image` (absolute `path`) |
| Clock, lamp, built-in effects | `show_clock`, `show_light`, `show_effect`, `show_visualizer` |
| Scoreboard, brightness, volume, off, status | `show_scoreboard`, `set_brightness`, `set_volume`, `turn_off`, `get_status` |

Colors are hex without `#`. If the MCP tools are missing, the app's project folder has a `bin/divoom` CLI: `bin/divoom play show.json` plays the same JSON as `show_sequence`.

## Frames

A frame is exactly 16 strings of exactly 16 characters, top row first. Each character is a key in the palette. `.` is black unless the palette redefines it. The app rejects frames with the wrong size and says which row is wrong.

## Sequences

```json
{
  "palette": {"o": "e8673a", "w": "ffffff"},
  "loop": true,
  "scenes": [
    {"type": "animation", "frames": [...], "durations": [600, 120, 400], "transition": "fade"},
    {"type": "text", "text": "Hi there!", "color": "ff7a45", "speed": 22, "transition": "dissolve"},
    {"type": "pixel_art", "rows": [...], "duration": 2, "transition": "slide_left"}
  ]
}
```

- Scene types: `animation` (`frames`, `fps` or `durations` in ms, `repeat`), `pixel_art` (`rows`, `duration` seconds), `text` (`text`, `color`, `background`, `speed`, `size`, `repeat`).
- `transition` says how a scene enters: `cut`, `fade`, `dissolve`, `wipe`, `slide_left`, `slide_right`, `slide_up`, `slide_down`. Vary them; `fade` suits openings and endings.
- A scene may add or override palette entries with its own `palette`.
- **For anything over about 10 frames, write a small Python script** that builds frames from sprite-drawing functions, writes the JSON to a file, and pass `{"path": "/abs/file.json"}` to `show_sequence`. Hand-typing dozens of 16 × 16 grids is slow and error-prone. Print a few frames as text to check them before sending.

A complete worked example: `examples/claude_says_hi.py` in the Divoom Control project, a 35-second continuous Claude mascot performance (walk in, wave with a speech bubble, type on a laptop, think, idea and jumps, coffee, dance, hearts, doze off, wake up, celebrate, walk off). For a character show, prefer one continuous animation like this over cutting away to text: put words in speech bubbles and let actions flow into each other. Read it for the sprite-function pattern before building a character show.

## Animation craft on 16 × 16

- **Timing beats frame count.** Hold key poses (300–700 ms) and move fast between them (60–120 ms). Use `durations`, not a flat `fps`, for character work.
- **Life:** blink every few seconds (one 100 ms frame), bob the body 1 px while idle, let props wobble or sparkle.
- **Weight:** crouch one frame before a jump, stretch in the air, squash on landing, add dust pixels.
- **Readability:** silhouettes at least 2 px thick, eyes as unlit (black) pixels inside a lit body, a 1 px margin around the subject. Keep the subject in the bottom 10 rows and use the top 6 for props, bubbles, hearts and icons.
- **Color:** take colors from the subject in its light: sky, earth, wood, stone, foliage, skin. Under about 8 colors per scene. Very dark and very pale tones wash out on LEDs, so keep the subject clearly brighter than its background. Use a black background for characters and icons; use a real sky or wall for places.
- **Text:** the default `small` size is a 5 × 7 font with lower case, about 2.5 letters on screen. `large` is double-height capitals; use it only for one or two short words. Default speed is 22 px/s: 14–18 calm, 20–26 normal, 30+ urgent. Slower than 14 feels sluggish. `rainbow` only when the user asks for it. Place text scenes between animated beats rather than on their own.
- Loop shows that tell a story; end with a beat (fade out, wave goodbye) so the loop seam feels intended.

## Saved shows and music

- Every `show_sequence`, `show_animation` and `show_pixel_art` call is saved in the app's **Saved shows** page (`~/Library/Application Support/Divoom Control/Shows`). Sending the same pictures again updates that entry instead of adding a copy.
- Pass `name` to label the saved show. Always give a short, human name.
- Pass `music` (an absolute path to m4a, mp3 or wav) to loop a soundtrack on the Mac's audio output while the show plays. The library keeps its own copy. Make the song length a whole multiple of the animation loop so they stay in step.
- In the app, each saved show can be played, renamed, deleted, and given or stripped of music.
- `react` (default true) makes the show move with its music: a Fourier analysis splits the sound into six bands and finds kicks, snares, hats, build-ups, drops (the bass or the whole mix coming back hard and staying) and sections (where the band balance, loudness or busyness changes). Optional show fields:
  - `react_layers: {bounce: [hex], sway: [hex]}`: colours that lift on beats, and colours that lean on snares. Leave background colours out.
  - `react_layers.glow: {hex: band}`: colours whose brightness follows a band, dim when it is quiet and near white at its peak. Bands: `sub` (20–60 Hz), `bass` (60–150), `lowmid` (150–500), `mid` (500–2k), `highmid` (2–6k), `air` (6–16k), plus `low`, `high`, `loud` and `build`. Good for ground, sky, suns and floors; leave the main character out.
  - `react_layers.particles: [{kind, color, band, density}]`: `rain` falls from the top and splashes on whatever it hits, `rise` floats up from the bottom. Both draw only over black pixels, so they pass behind the subject, and spawn in proportion to their band, three times as many at the top of a build-up.
  - `react_layers.tremble` (default true): bouncing colours shiver during a build-up, before the drop.
  - `react_layers.eq: true`: a 16-bar spectrum (30 Hz to 16 kHz, low notes on the left) over the black background, green to red with white peak markers. A scene of black frames plus `eq` makes a plain equalizer.
  - `director`: `match` (pick scenes whose `energy` fits the music), `random`, or `sequence`.
  - Per scene: `energy` (0 to 1), `on_beat: true` to step one frame per beat (good for dance loops on four-on-the-floor music), `loop_from` (first frame of the loop, so intro frames like a zoom play once).

## Spotify

The app can make a saved show dance to the Spotify desktop app. It listens to Spotify's sound live on this Mac; nothing is recorded.

1. Start the song with the Spotify MCP: `SpotifySearch` for the track, then `SpotifyPlayback` with action `start` and the track URI. Spotify must play on this Mac, not another device.
2. Call `sync_show_to_spotify` with `show` set to a saved show's name.
3. `sync_show_to_spotify` with `stop: true` ends it. Any other display tool also ends it.

The app's Spotify page does the same by hand: now playing, skip and pause, paste a link, pick a show, Dance to Spotify.

## Behavior notes

- Each tool call replaces what is on the display. Animations run until something else is shown.
- The app shows live Claude Code status as the mascot while the display is on the clock: typing while working, a crowd of little Claudes while subagents run, waving when it needs permission, jumping when done, today's token count in the corner. Anything shown with these tools stays up; `show_clock` hands the display back to status.
- `get_status` reports today's Claude Code token count and how many subagents are running.

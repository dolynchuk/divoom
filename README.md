# Divoom Control

A macOS app for the Divoom Timebox Evo, a 16 × 16 LED display with a speaker. It drives the display over Bluetooth, and it lets Claude Code and Codex draw on it through an MCP server.

- **Display:** clock faces, mood light, scrolling text, a pixel editor that also takes images and GIFs, a scoreboard.
- **Animations:** the Timebox's built-in effects and visualizers, its stored animations, and YouTube videos scaled to 16 × 16.
- **Shows:** multi-scene pixel animations with transitions, saved in a library, with an optional soundtrack. A show can dance to whatever the Spotify app plays.
- **Scene channel:** type a place or a story and Claude films it as an endless channel of short animated scenes.
- **Claude:** a talking mascot that listens on the Timebox microphone, and a live view of what Claude Code is doing.

## Requirements

- macOS 26 on Apple silicon
- A Divoom Timebox Evo, paired in the Mac's Bluetooth settings
- Xcode or the Command Line Tools with the macOS 26 SDK, to build
- Optional:
  - [Claude Code](https://claude.com/claude-code), signed in, for the scene channel, the talking mascot and the MCP tools
  - `yt-dlp` and `ffmpeg` for YouTube: `brew install yt-dlp ffmpeg`
  - `jq` for `install.sh`: `brew install jq`
  - The Spotify desktop app for Dance to Spotify

## Install

```sh
./install.sh
```

`install.sh` builds the app into `~/Applications` and connects it to your coding agents:

- Registers the `divoom` MCP server with Claude Code (user scope) and adds it to `~/.codex/config.toml`.
- Copies the `divoom` skill to `~/.claude/skills/divoom` and `~/.codex/skills/divoom`.
- Adds status hooks to `~/.claude/settings.json`, so the display shows when Claude Code is working, waiting or done. It backs the file up to `settings.json.bak-divoom` first.

To build the app without touching any agent settings, run `./build.sh`. To remove everything the installer added, run `./uninstall.sh`.

## Use it from Claude Code

After installing, start a new Claude Code session and ask for something on the display: "show a fox walking through snow on the Divoom", "scroll 'stand-up in 5 minutes'", "make the Timebox a warm lamp". The skill in `skills/divoom/SKILL.md` teaches the agent the frame format and how to animate on 16 × 16.

The MCP tools are `show_sequence`, `show_animation`, `show_pixel_art`, `show_text`, `show_image`, `play_youtube`, `show_clock`, `show_light`, `show_effect`, `show_visualizer`, `show_scoreboard`, `show_claude_mascot`, `start_talk_mode`, `ask_mascot`, `sync_show_to_spotify`, `set_brightness`, `set_volume`, `set_video_volume`, `turn_off` and `get_status`.

## Command line

`bin/divoom` controls the running app through its local API:

```sh
bin/divoom text "hello" ff9500
bin/divoom play examples/rolling-hills.json
bin/divoom brightness 40
bin/divoom
```

The last command prints every option. `examples/` holds complete shows and the Python scripts that generate them; `examples/claude_says_hi.py` is the reference for building a character animation from sprite functions.

## The scene channel

Claude writes each scene in a compact scene language: a sky, a horizon, layers such as mountains, water, roads, sprites and simple 3D objects, and camera moves. The app renders the frames at 4× resolution and scales them down to the display, so a scene costs under a thousand output tokens instead of a full grid of pixels for every frame. The language and its rules are in the system prompt in `Sources/TV.swift`.

Scenes take their colors from the subject. Neon, synthwave, glowing grids and abstract shapes appear only when the topic asks for that style by name.

## Privacy and security

- Speech for the talking mascot is turned into text on the Mac. Only the text goes to Claude, through your own Claude Code sign-in.
- Dance to Spotify analyses the Spotify app's sound as it plays. Nothing is recorded or saved.
- The local API listens on `127.0.0.1:7357` only. It refuses requests that come from a web page (requests with `Origin` or `Sec-Fetch-*` headers, or a `Host` other than localhost).

## How it is built

The app is plain Swift with no package dependencies. `Sources/Divoom.swift` and `Sources/Protocol.swift` speak the Timebox's Bluetooth protocol over RFCOMM. `Sources/Server.swift` is the local HTTP API, and `Sources/MCP.swift` is the MCP server: the same binary started with `--mcp`, which forwards tool calls to the API.

## Disclaimer

This is an independent project. It is not made, endorsed or supported by Divoom or Anthropic. Divoom and Timebox are trademarks of Divoom; Claude and Claude Code are trademarks of Anthropic.

## License

MIT. See `LICENSE`.

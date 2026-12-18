# TikTok live relay

Bridges a TikTok live room to the game: this relay runs a local WebSocket
server and the game (`godot/scripts/live_bridge.gd`) connects to
`ws://127.0.0.1:8765`, draining normalized events (`comment`, `gift`,
`like`, `follow`, `share`, `join` as JSON lines).

## Phone setup (primary: Android runs both relay and game)

1. Install Termux from F-Droid (https://f-droid.org/packages/com.termux/) -
   the Play Store build is outdated and breaks pip.
2. `pkg update && pkg install python`
3. `pip install TikTokLive websockets`
4. Run the relay: `python relay.py --user <tiktok_account>`
   (`--port 8765` default; add `--host 0.0.0.0` only if another device connects)
5. Open the game APK. Relay and game share the phone, so
   `ws://127.0.0.1:8765` just works.
6. Keep Termux alive during the live: run `termux-wake-lock` (or tap
   "Acquire wakelock" in its notification), disable battery optimization for
   Termux, and keep the session open (tmux/screen helps if you switch apps).

## Mock mode (no live, for testing)

`python relay.py --mock --interval 0.5` - random comments/gifts on a timer.

## OBS on PC (optional alternative)

Relay on the PC instead: `pip install TikTokLive websockets`, then
`python relay.py --user <akun> --host 0.0.0.0`; point the game's relay URL at
the PC's LAN IP. Capture the game in OBS (game capture or the web export as a
browser source) for the stream output.

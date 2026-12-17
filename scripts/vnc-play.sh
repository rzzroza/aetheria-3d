#!/usr/bin/env bash
# Starts a VNC-playable desktop with Aetheria 3D running on a virtual display.
# Access from a browser via noVNC (http://<server>:6080/vnc.html).
#
# Usage:  ./scripts/vnc-play.sh          (default: 1280x720, password "aetheria")
#         SCREEN=960x540x24 ./scripts/vnc-play.sh
# Stop:   pkill -f websockify; pkill -f x11vnc; pkill -f "Xvfb :1"; pkill -f aetheria-3d
set -euo pipefail

DISPLAY_NUM=${DISPLAY_NUM:-1}
VNC_PORT=${VNC_PORT:-5900}
WEB_PORT=${WEB_PORT:-6080}
SCREEN=${SCREEN:-1280x720x24}
PASSWORD=${PASSWORD:-aetheria}
GAME_BIN="$(cd "$(dirname "$0")/.." && pwd)/target/release/aetheria-3d"

export DISPLAY=":$DISPLAY_NUM"

# Clean any previous session.
pkill -f "websockify.* $WEB_PORT" 2>/dev/null || true
pkill -f "x11vnc -display :$DISPLAY_NUM" 2>/dev/null || true
pkill -f "Xvfb :$DISPLAY_NUM" 2>/dev/null || true
pkill -f "aetheria-3d" 2>/dev/null || true
sleep 1

nohup Xvfb ":$DISPLAY_NUM" -screen 0 "$SCREEN" >/tmp/aetheria-vnc-xvfb.log 2>&1 &
sleep 1
nohup openbox >/tmp/aetheria-vnc-openbox.log 2>&1 &
sleep 1

mkdir -p "$HOME/.vnc"
x11vnc -storepasswd "$PASSWORD" "$HOME/.vnc/passwd" >/dev/null 2>&1
x11vnc -display ":$DISPLAY_NUM" -rfbauth "$HOME/.vnc/passwd" -localhost \
    -forever -shared -bg -quiet -o /tmp/aetheria-vnc-x11vnc.log

nohup websockify --web /usr/share/novnc "$WEB_PORT" "127.0.0.1:$VNC_PORT" \
    >/tmp/aetheria-vnc-websockify.log 2>&1 &
sleep 1

nohup "$GAME_BIN" >/tmp/aetheria-vnc-game.log 2>&1 &

echo "Aetheria 3D berjalan di display :$DISPLAY_NUM"
echo "Browser : http://<server>:$WEB_PORT/vnc.html   (password: $PASSWORD)"
echo "Tunnel  : ssh -L $WEB_PORT:localhost:$WEB_PORT <server>  lalu buka http://localhost:$WEB_PORT/vnc.html"
echo "Stop    : pkill -f websockify; pkill -f x11vnc; pkill -f 'Xvfb :$DISPLAY_NUM'; pkill -f aetheria-3d"

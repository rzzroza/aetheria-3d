#!/usr/bin/env bash
set -euo pipefail

# Visual regression harness (vision-free: numbers, not looks).
# Copies the Godot project to a temp dir, captures frames under xvfb+lavapipe,
# analyzes them numerically. Keeps temp dir on failure.
#
# Usage:
#   ./run.sh [--frames 10,60,120,240] [--godot /path/to/godot] [--project /path/to/godot/project]
# Env:
#   GODOT_BIN   godot binary (default: /root/.local/bin/godot or godot on PATH)
#   XVFB_RUN    xvfb-run binary (default: xvfb-run)

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_GODOT_DEFAULT="$(cd -- "$SCRIPT_DIR/../.." && pwd)/godot"
PROJECT_SRC="${PROJECT_SRC:-$REPO_GODOT_DEFAULT}"
GODOT_BIN="${GODOT_BIN:-}"
XVFB_RUN="${XVFB_RUN:-xvfb-run}"
FRAMES="10,60,120,240"
TIMEOUT_IMPORT="${TIMEOUT_IMPORT:-180}"
TIMEOUT_CAPTURE="${TIMEOUT_CAPTURE:-300}"

usage() {
  echo "usage: $0 [--frames 10,60,120,240] [--godot BIN] [--project DIR]" >&2
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --frames) FRAMES="$2"; shift 2 ;;
    --godot) GODOT_BIN="$2"; shift 2 ;;
    --project) PROJECT_SRC="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; usage; exit 2 ;;
  esac
done

if [[ -z "$GODOT_BIN" ]]; then
  if [[ -x /root/.local/bin/godot ]]; then
    GODOT_BIN="/root/.local/bin/godot"
  elif command -v godot >/dev/null 2>&1; then
    GODOT_BIN="$(command -v godot)"
  else
    echo "FAIL: godot binary not found (set GODOT_BIN)" >&2
    exit 2
  fi
fi

if [[ ! -d "$PROJECT_SRC" ]]; then
  echo "FAIL: project dir not found: $PROJECT_SRC" >&2
  exit 2
fi

for tool in "$XVFB_RUN" timeout; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "FAIL: required tool not found: $tool" >&2
    exit 2
  fi
done

TMPDIR_BASE="${TMPDIR:-/tmp/opencode}"
mkdir -p "$TMPDIR_BASE"
WORK_DIR="$(mktemp -d "$TMPDIR_BASE/visual-check.XXXXXX")"
OUT_DIR="$WORK_DIR/shots"
mkdir -p "$OUT_DIR"

cleanup() {
  local status=$?
  if [[ $status -eq 0 ]]; then
    rm -rf "$WORK_DIR"
    echo "CLEANUP: removed $WORK_DIR"
  else
    echo "KEEP: $WORK_DIR (inspect logs/shots)" >&2
  fi
}
trap cleanup EXIT

echo "VISUAL_CHECK: godot=$GODOT_BIN"
echo "VISUAL_CHECK: project_src=$PROJECT_SRC"
echo "VISUAL_CHECK: work_dir=$WORK_DIR"
echo "VISUAL_CHECK: frames=$FRAMES"

cp -a "$PROJECT_SRC/." "$WORK_DIR/project/"
cp -f "$SCRIPT_DIR/capture.gd" "$WORK_DIR/project/capture.gd"
cp -f "$SCRIPT_DIR/analyze.gd" "$WORK_DIR/project/analyze.gd"

echo "== import =="
set +e
timeout "$TIMEOUT_IMPORT" "$GODOT_BIN" --headless --path "$WORK_DIR/project" --import >"$WORK_DIR/import.log" 2>&1
IMPORT_RC=$?
set -e
echo "import exit=$IMPORT_RC (log: $WORK_DIR/import.log)"
if [[ $IMPORT_RC -ne 0 ]]; then
  tail -n 40 "$WORK_DIR/import.log" >&2 || true
  echo "FAIL: import failed (exit $IMPORT_RC)" >&2
  exit 1
fi

echo "== capture =="
set +e
timeout "$TIMEOUT_CAPTURE" "$XVFB_RUN" -a -s "-screen 0 1280x720x24" \
  "$GODOT_BIN" --path "$WORK_DIR/project" --rendering-driver vulkan \
  -s "$WORK_DIR/project/capture.gd" -- --out "$OUT_DIR" --frames "$FRAMES" \
  >"$WORK_DIR/capture.log" 2>&1
CAP_RC=$?
set -e
echo "capture exit=$CAP_RC (log: $WORK_DIR/capture.log)"
if [[ $CAP_RC -ne 0 ]]; then
  tail -n 60 "$WORK_DIR/capture.log" >&2 || true
  echo "FAIL: capture failed (exit $CAP_RC)" >&2
  exit 1
fi

echo "== analyze =="
set +e
timeout 120 "$GODOT_BIN" --headless -s "$SCRIPT_DIR/analyze.gd" -- "$OUT_DIR" \
  >"$WORK_DIR/analyze.log" 2>&1
ANA_RC=$?
set -e
cat "$WORK_DIR/analyze.log"
if [[ $ANA_RC -ne 0 ]]; then
  echo "FAIL: visual check failed (analyze exit $ANA_RC)" >&2
  echo "shots: $OUT_DIR" >&2
  exit 1
fi

echo "PASS: visual check ok (frames=$FRAMES shots=$OUT_DIR)"
exit 0

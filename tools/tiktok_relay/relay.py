#!/usr/bin/env python3
"""TikTok live chat -> local WebSocket relay for the Aetheria game.

Runs anywhere Python runs - PC, or the phone itself in Termux - reads a
TikTok live room (or scripted mock events) and rebroadcasts every event as
one JSON line to WebSocket clients (the Godot `LiveBridge`).

    python relay.py --user <tiktok_account>
    python relay.py --mock --interval 0.5

Needs `pip install websockets`; a real room also needs `pip install TikTokLive`
(--mock works without it). Dependency-light on purpose: pure Python, no PC.
"""
import argparse
import asyncio
import json
import random

try:
    from websockets.asyncio.server import serve
    from websockets.exceptions import ConnectionClosed
except ImportError:  # pragma: no cover - Termux/PC setup issue
    raise SystemExit("missing dependency: pip install websockets")

MOCK_USERS = ["budi", "sari", "dimas", "putri", "andi", "rina"]
MOCK_COMMENTS = ["halo bot", "keren!", "bot kuat banget", "semangat", "wkwk", "ayo menang"]
MOCK_GIFTS = ["Rose", "TikTok", "Finger Heart", "Galaxy"]


def make_event(kind, user, text="", gift_count=0):
    """One normalized event - the exact shape live_bridge.gd parses."""
    return {"kind": kind, "user": user, "text": text, "gift_count": gift_count}


def mock_event(rng):
    """Scripted-but-random event for --mock, no TikTok connection needed."""
    kind = rng.choices(
        ["comment", "gift", "like", "follow", "share", "join"],
        weights=[6, 2, 2, 1, 1, 1],
    )[0]
    user = rng.choice(MOCK_USERS)
    if kind == "comment":
        return make_event(kind, user, rng.choice(MOCK_COMMENTS))
    if kind == "gift":
        return make_event(kind, user, rng.choice(MOCK_GIFTS), rng.randint(1, 5))
    return make_event(kind, user)


def _user(event):
    user = getattr(event, "user", None)
    return str(getattr(user, "nickname", "") or getattr(user, "unique_id", "") or "viewer")


async def tiktok_source(broadcast, user):
    """Real room via TikTokLive; imported lazily so --mock needs no package."""
    from TikTokLive import TikTokLiveClient
    from TikTokLive.events import (
        CommentEvent,
        FollowEvent,
        GiftEvent,
        JoinEvent,
        LikeEvent,
        ShareEvent,
    )

    client = TikTokLiveClient(unique_id="@" + user.lstrip("@"))

    @client.on(CommentEvent)
    async def on_comment(event):
        await broadcast(make_event("comment", _user(event), event.comment))

    @client.on(GiftEvent)
    async def on_gift(event):
        gift = getattr(event, "gift", None)
        count = int(getattr(gift, "count", 0) or getattr(gift, "combo_count", 0) or 1)
        await broadcast(make_event("gift", _user(event), str(getattr(gift, "name", "")), count))

    @client.on(LikeEvent)
    async def on_like(event):
        await broadcast(make_event("like", _user(event), "", int(getattr(event, "count", 0) or 0)))

    @client.on(FollowEvent)
    async def on_follow(event):
        await broadcast(make_event("follow", _user(event)))

    @client.on(ShareEvent)
    async def on_share(event):
        await broadcast(make_event("share", _user(event)))

    @client.on(JoinEvent)
    async def on_join(event):
        await broadcast(make_event("join", _user(event)))

    while True:
        try:
            await client.connect()
        except Exception as exc:  # live ended or network drop: keep retrying
            print("tiktok error:", exc, flush=True)
        await asyncio.sleep(5)


async def run(args):
    clients = set()

    async def handler(ws):
        clients.add(ws)
        try:
            await ws.wait_closed()
        finally:
            clients.discard(ws)

    async def broadcast(event):
        line = json.dumps(event)
        for ws in list(clients):
            try:
                await ws.send(line)
            except ConnectionClosed:
                clients.discard(ws)

    async with serve(handler, args.host, args.port):
        print(f"relay listening on ws://{args.host}:{args.port}", flush=True)
        if args.mock:
            rng = random.Random()
            while True:
                await asyncio.sleep(args.interval)
                event = mock_event(rng)
                print(json.dumps(event), flush=True)
                await broadcast(event)
        else:
            await tiktok_source(broadcast, args.user)


def main():
    parser = argparse.ArgumentParser(
        description="TikTok live -> local WebSocket relay",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("--user", help="TikTok username of the live room")
    parser.add_argument("--mock", action="store_true", help="scripted events, no live or TikTokLive needed")
    parser.add_argument("--port", type=int, default=8765, help="WebSocket port (default 8765)")
    parser.add_argument(
        "--host",
        default="127.0.0.1",
        help="bind address (default 127.0.0.1; use 0.0.0.0 so another device can connect)",
    )
    parser.add_argument("--interval", type=float, default=1.0, help="seconds between mock events")
    args = parser.parse_args()
    if not args.mock and not args.user:
        parser.error("--user is required unless --mock is used")
    try:
        asyncio.run(run(args))
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

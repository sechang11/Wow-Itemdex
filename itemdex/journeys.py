"""Who's getting rich: the players who joined in, their characters, and what each was worth over time.

Itemdex Sync sends a player's journey when they turned that on in it, each time the game has saved: for every
character its name, class, level and faction, and points the addon made (My.SaveGold in Itemdex.lua): when, its
gold, what its things count for, and what they'd bring if they all sold. Not its realm.

Nobody gets mixed up, and nobody can write on somebody else's journey:
- A player is known by a secret their own PC made. Its hash is their public id, so only that PC can add to
  their journey or take it off the website (leave).
- A character's id is a hash of its player's and of what their PC sent for it: the id the game gives every
  character, scrambled there already. Two characters with the same name have two ids.

What they send is taken on trust: it's between friends. It's the players' own data, from their own game, not
Blizzard's auction data, so it lives in a file of its own (itemdex.journeys.db, next to the auction house's itemdex.db)
and the 30-day limit on that data isn't about it. Who's silent for SILENT is deleted all the same.
"""
from __future__ import annotations

import hashlib
import math
import re
import sqlite3
import time
from pathlib import Path

DAY = 86400
MAX_PLAYERS = 200
MAX_CHARACTERS = 50        # of one player
MAX_POINTS = 500           # of one character, in one go
MAX_ROWS = 500_000         # points in all: when it's full, only who's in already can add
MAX_COPPER = 99_999_999_999  # the most the game lets a character have: 9,999,999g 99s 99c
MAX_NAME = 24
DENSE = 14 * DAY           # older points are kept one a day
KEEP = 2 * 365 * DAY
SILENT = 90 * DAY          # a player who sends nothing for this long is deleted
AHEAD = 3600               # a PC's clock may be off by this much
CLASSES = {"WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK", "MONK",
           "DRUID", "DEMONHUNTER", "EVOKER"}
FACTIONS = {"Alliance", "Horde", "Neutral"}

SCHEMA = """
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;

CREATE TABLE IF NOT EXISTS players (
  id TEXT PRIMARY KEY,        -- a hash of the secret their Itemdex Sync made
  name TEXT NOT NULL,
  joined INTEGER NOT NULL,
  seen INTEGER NOT NULL       -- when their Itemdex Sync last sent something
);

CREATE TABLE IF NOT EXISTS characters (
  id TEXT PRIMARY KEY,        -- a hash of the player's id and the character's own
  player TEXT NOT NULL,
  name TEXT NOT NULL,
  class TEXT,
  level INTEGER,
  faction TEXT
);
CREATE INDEX IF NOT EXISTS characters_player ON characters(player);

-- What a character was worth at a time, in copper.
CREATE TABLE IF NOT EXISTS worth (
  character TEXT NOT NULL,
  t INTEGER NOT NULL,
  gold INTEGER NOT NULL,      -- on it and in its mailbox
  things INTEGER NOT NULL,    -- what its things count for (what was bought: what it cost, until it sells)
  if_sold INTEGER NOT NULL,   -- what its things would bring if they all sold
  PRIMARY KEY (character, t)
) WITHOUT ROWID;
"""


def beside(db_path) -> Path:
    """Where the journeys are kept: next to the auction house's database."""
    return Path(db_path).with_suffix(".journeys.db")


def connect(path, *, init: bool = False) -> sqlite3.Connection:
    conn = sqlite3.connect(path, timeout=30)
    conn.row_factory = sqlite3.Row
    if init:
        conn.executescript(SCHEMA)
    return conn


# --- what comes in ------------------------------------------------------------------------------

def _hash(*parts: str) -> str:
    return hashlib.sha256("\n".join(("itemdex journey", *parts)).encode()).hexdigest()[:12]


def player_id(body) -> str:
    """The public id of whoever sends this: a hash of their secret."""
    key = body.get("key") if isinstance(body, dict) else None
    if not isinstance(key, str) or not re.fullmatch(r"[0-9A-Za-z_-]{32,128}", key):
        raise ValueError("key must be the secret your Itemdex Sync made")
    return _hash(key)


def clean_name(name) -> str:
    """A name as it may be shown: letters, digits, spaces and . ' - only, MAX_NAME long at most."""
    if not isinstance(name, str):
        return ""
    name = re.sub(r"[^\w .'-]|_", "", name)
    return re.sub(r"\s+", " ", name).strip()[:MAX_NAME].strip()


def _whole(n, what: str, top: int = MAX_COPPER) -> int:
    if isinstance(n, bool) or not isinstance(n, (int, float)) or not math.isfinite(n) or not 0 <= n <= top:
        raise ValueError(f"{what} must be a number from 0 to {top}")
    return int(n)


def _points(points, now: int) -> list[tuple]:
    """A character's points, the oldest first, one per moment; without those from a clock that's ahead or from
    before anything here is kept."""
    if not isinstance(points, list) or len(points) > MAX_POINTS:
        raise ValueError(f"points must be a list of at most {MAX_POINTS}")
    out = {}
    for p in points:
        if not isinstance(p, list) or len(p) != 4:
            raise ValueError("a point is [when, gold, things, things if they all sold]")
        t = _whole(p[0], "when")
        if now - KEEP < t <= now + AHEAD:
            out[t] = (t, *(_whole(n, what) for n, what in zip(p[1:], ("gold", "things", "things if they all sold"))))
    return [out[t] for t in sorted(out)]


def _character(c, player: str, now: int) -> dict:
    if not isinstance(c, dict):
        raise ValueError("a character is an object with its id, name and points")
    own = c.get("id")
    if not isinstance(own, str) or not re.fullmatch(r"[0-9a-f]{16,64}", own):
        raise ValueError("a character's id is 16 to 64 hex digits")
    level, kind, faction = c.get("level"), c.get("class"), c.get("faction")
    return {"id": _hash(player, own), "name": clean_name(c.get("name")) or "Someone",
            "class": kind if isinstance(kind, str) and kind in CLASSES else None,
            "level": level if isinstance(level, int) and not isinstance(level, bool) and 1 <= level <= 100 else None,
            "faction": faction if isinstance(faction, str) and faction in FACTIONS else None, "points": _points(c.get("points"), now)}


def save(conn, body, now: int | None = None) -> dict:
    """What Itemdex Sync sends: {"key", "name", "characters": [{"id", "name", "class", "level", "faction",
    "points": [[t, gold, things, if sold]]}]}. A character's points replace the ones kept from the first of them on:
    the addon sends all it has each time, so a send that got lost, or something it worked out better since, needs
    no care."""
    now = int(time.time()) if now is None else now
    player = player_id(body)
    name, characters = clean_name(body.get("name")) or "Someone", body.get("characters")
    if not isinstance(characters, list) or not 0 < len(characters) <= MAX_CHARACTERS:
        raise ValueError(f"characters must be a list of 1 to {MAX_CHARACTERS}")
    characters = [_character(c, player, now) for c in characters]
    with conn:
        if conn.execute("SELECT 1 FROM players WHERE id = ?", (player,)).fetchone() is None \
                and (conn.execute("SELECT COUNT(*) FROM players").fetchone()[0] >= MAX_PLAYERS
                     or conn.execute("SELECT COUNT(*) FROM worth").fetchone()[0] >= MAX_ROWS):
            raise ValueError("so many players have joined in already that no more fit")
        known = {r[0] for r in conn.execute("SELECT id FROM characters WHERE player = ?", (player,))}
        if len(known | {c["id"] for c in characters}) > MAX_CHARACTERS:
            raise ValueError(f"{MAX_CHARACTERS} characters are the most a player can have here")
        conn.execute("INSERT INTO players (id, name, joined, seen) VALUES (?, ?, ?, ?) "
                     "ON CONFLICT(id) DO UPDATE SET name = excluded.name, seen = excluded.seen", (player, name, now, now))
        for c in characters:
            conn.execute("INSERT INTO characters (id, player, name, class, level, faction) VALUES (?, ?, ?, ?, ?, ?) "
                         "ON CONFLICT(id) DO UPDATE SET name = excluded.name, class = excluded.class, level = excluded.level, "
                         "faction = excluded.faction", (c["id"], player, c["name"], c["class"], c["level"], c["faction"]))
            if c["points"]:
                conn.execute("DELETE FROM worth WHERE character = ? AND t >= ?", (c["id"], c["points"][0][0]))
                conn.executemany("INSERT INTO worth (character, t, gold, things, if_sold) VALUES (?, ?, ?, ?, ?)",
                                 [(c["id"], *p) for p in c["points"]])
                _thin(conn, c["id"], now)
    return {"id": player, "name": name, "characters": len(characters), "points": sum(len(c["points"]) for c in characters)}


def _thin(conn, character: str, now: int) -> None:
    """Older than DENSE, one point a day is enough: its last one (and the very first of all: that's where they started)."""
    conn.execute("DELETE FROM worth WHERE character = ?1 AND t < ?2 AND t > (SELECT MIN(t) FROM worth WHERE character = ?1) "
                 "AND t NOT IN (SELECT MAX(t) FROM worth WHERE character = ?1 AND t < ?2 GROUP BY t / 86400)",
                 (character, now - DENSE))
    conn.execute("DELETE FROM worth WHERE character = ? AND t < ?", (character, now - KEEP))


def leave(conn, body) -> dict:
    """Takes a player off the website: everything they ever sent is deleted."""
    return {"left": _delete(conn, [player_id(body)]) > 0}


def _delete(conn, players: list[str]) -> int:
    with conn:
        for player in players:
            conn.execute("DELETE FROM worth WHERE character IN (SELECT id FROM characters WHERE player = ?)", (player,))
            conn.execute("DELETE FROM characters WHERE player = ?", (player,))
        return sum(conn.execute("DELETE FROM players WHERE id = ?", (player,)).rowcount for player in players)


def prune(conn, now: int | None = None) -> int:
    """Deletes who hasn't sent anything for SILENT. Returns how many players that were."""
    now = int(time.time()) if now is None else now
    gone = [r[0] for r in conn.execute("SELECT id FROM players WHERE seen < ?", (now - SILENT,))]
    return _delete(conn, gone) if gone else 0


# --- what the website shows ---------------------------------------------------------------------

def _together(characters: list[dict]) -> list[list]:
    """What a player's characters were worth together, at each moment one of them had a new point:
    [when, gold, things, things if they all sold, grown]. `grown` counts each character against its own first
    point, so one that joins later doesn't look like something they earned."""
    moments = sorted((p[0], i, p) for i, c in enumerate(characters) for p in c["points"])
    first, last, out = {}, {}, []
    for t, i, p in moments:
        first.setdefault(i, p)
        last[i] = p
        row = [t, *(sum(q[k] for q in last.values()) for k in (1, 2, 3))]
        row.append(row[1] + row[2] - sum(q[1] + q[2] for q in first.values()))
        if out and out[-1][0] == t:
            out[-1] = row
        else:
            out.append(row)
    return out


def _fewer(points: list, most: int) -> list:
    """At most so many of them, evenly over time: the last one of each stretch, and the first of all."""
    if len(points) <= most:
        return points
    start, wide = points[0][0], (points[-1][0] - points[0][0] + 1) / (most - 1)
    kept = {int((p[0] - start) / wide): p for p in points}
    out = [kept[k] for k in sorted(kept)]
    return out if out[0] is points[0] else [points[0], *out]


def _grown(together: list, now: int) -> dict:
    """How much richer in a day, in a week and since the start. A day or a week they weren't here for yet: None."""
    def since(seconds):
        before = [p for p in together if p[0] <= now - seconds]
        return together[-1][4] - before[-1][4] if before else None
    return {"day": since(DAY), "week": since(7 * DAY), "all": together[-1][4]}


def _characters(conn, player: str) -> list[dict]:
    out = []
    for c in conn.execute("SELECT id, name, class, level, faction FROM characters WHERE player = ?", (player,)).fetchall():
        points = [list(p) for p in conn.execute(
            "SELECT t, gold, things, if_sold FROM worth WHERE character = ? ORDER BY t", (c["id"],))]
        if points:
            out.append({**dict(c), "points": points})
    return out


def _player(p, characters: list[dict], now: int, most: int) -> dict:
    together = _together(characters)
    last = together[-1]
    return {"id": p["id"], "name": p["name"], "joined": p["joined"], "seen": p["seen"], "since": together[0][0], "gold": last[1],
            "things": last[2], "if_sold": last[3], "grown": _grown(together, now), "points": _fewer(together, most)}


def _shown(characters: list[dict], now: int, most: int | None) -> list[dict]:
    """The characters as the website gets them, the richest first; with `most` of their points, or none."""
    out = []
    for c in characters:
        last = c["points"][-1]
        got = {k: c[k] for k in ("id", "name", "class", "level", "faction")}
        got.update(gold=last[1], things=last[2], if_sold=last[3], since=c["points"][0][0], at=last[0], grown=_grown(_together([c]), now))
        if most:
            got["points"] = _fewer(c["points"], most)
        out.append(got)
    return sorted(out, key=lambda c: (-(c["gold"] + c["things"]), c["name"], c["id"]))


def everyone(conn, now: int | None = None, hide=()) -> dict:
    """Everybody who joined in, the richest first, in the order they joined (`nr`: it picks their color)."""
    now = int(time.time()) if now is None else now
    players = []
    for nr, p in enumerate(conn.execute("SELECT id, name, joined, seen FROM players ORDER BY joined, id").fetchall()):
        characters = _characters(conn, p["id"])
        if characters and p["id"] not in hide:
            players.append({**_player(p, characters, now, 60), "nr": nr, "characters": _shown(characters, now, None)})
    players.sort(key=lambda p: (-(p["gold"] + p["things"]), p["joined"]))
    return {"now": now, "players": players}


def one(conn, player: str, now: int | None = None, hide=()) -> dict | None:
    """One player's journey, with each character's own. None: nobody by that id."""
    now = int(time.time()) if now is None else now
    p = conn.execute("SELECT id, name, joined, seen FROM players WHERE id = ?", (player,)).fetchone()
    characters = _characters(conn, p["id"]) if p and p["id"] not in hide else []
    if not characters:
        return None
    return {"now": now, **_player(p, characters, now, 400), "characters": _shown(characters, now, 200)}

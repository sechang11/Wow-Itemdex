"""WoW: Forever auction houses.

Forever has no realms. Players are grouped by ruleset (PvP, Normal, RP, RP-PvP,
Hardcore), and each ruleset has an Alliance, a Horde and a Blackwater (neutral) house.
Blizzard hasn't documented these endpoints; developers mapped them in Nov 2026:

  GET /data/wow/ruleset/index                                     rulesets
  GET /data/wow/ruleset/{id}/auctions/                            house index (trailing slash required)
  GET /data/wow/ruleset/{id}/auctions/{house}                     item auctions (buyout/bid per auction)
  GET /data/wow/ruleset/{id}/auctions/{house}/commodities         commodities (unit_price)
  namespace dynamic-forever-{region}; items in static-forever-{region}

Every ruleset lists the same 15 houses and returns the same data for each, and the API
doesn't say which house belongs to which ruleset. The table below is the community
mapping. Override it with explicit house ids in WOW_HOUSES if Blizzard changes it.
"""
from __future__ import annotations

import json
import time

from . import db, items
from .api import ApiError, NotFound

RULESET_IDS = {"pvp": 1, "normal": 2, "rp": 3, "hardcore": 4, "rp-pvp": 15}
RULESET_LABELS = {"pvp": "PvP", "normal": "Normal", "rp": "RP", "hardcore": "Hardcore", "rp-pvp": "RP-PvP"}
FACTIONS = ("alliance", "horde", "blackwater")
HOUSES = {  # ruleset -> (Alliance, Horde, Blackwater) house ids
    "pvp": (110, 113, 116),
    "normal": (111, 114, 117),
    "hardcore": (112, 115, 118),
    "rp": (119, 120, 121),
    "rp-pvp": (123, 124, 125),
}
ALIASES = {
    "pve": "normal", "roleplay": "rp", "role-play": "rp", "rppvp": "rp-pvp", "rp pvp": "rp-pvp",
    "rp_pvp": "rp-pvp", "roleplay pvp": "rp-pvp", "roleplay-pvp": "rp-pvp", "hc": "hardcore",
}
AH_CUT = {"alliance": 0.05, "horde": 0.05, "blackwater": 0.15}  # Blackwater houses take 15%


def normalize_ruleset(name: str) -> str:
    key = name.strip().lower()
    return ALIASES.get(key, key)


def house_info(house_id: int) -> tuple[str, str] | None:
    """(ruleset key, faction) for a house id, from the community mapping."""
    for ruleset, ids in HOUSES.items():
        if house_id in ids:
            return ruleset, FACTIONS[ids.index(house_id)]
    return None


def faction_from_name(name: str | None) -> str | None:
    lowered = (name or "").lower()
    return next((f for f in FACTIONS if f in lowered), None)


def _cached(conn, key: str, max_age: int, fetch):
    raw = db.meta_get(conn, key)
    if raw:
        entry = json.loads(raw)
        if time.time() - entry["at"] < max_age:
            return entry["value"]
    value = fetch()
    db.meta_set(conn, key, json.dumps({"at": int(time.time()), "value": value}))
    return value


def ruleset_ids(conn, api, settings) -> dict[str, int]:
    """Ruleset key -> id, from the API when it answers, else the known ids."""
    def fetch():
        found = dict(RULESET_IDS)
        try:
            data = api.dynamic("/data/wow/ruleset/index").data or {}
        except ApiError:
            return found
        for value in data.values():
            if not isinstance(value, list):
                continue
            for entry in value:
                if isinstance(entry, dict) and "id" in entry:
                    key = normalize_ruleset(items.localized(entry.get("name"), settings.locale) or "")
                    if key in RULESET_IDS:
                        found[key] = int(entry["id"])
        return found
    return _cached(conn, f"forever:rulesets:{settings.region}", 86400, fetch)


def house_index(conn, api, settings, ruleset_id: int) -> dict[str, str]:
    """House id (as str) -> name, as the API lists it. Empty if the index can't be read."""
    def fetch():
        for path in (f"/data/wow/ruleset/{ruleset_id}/auctions/", f"/data/wow/ruleset/{ruleset_id}/auctions"):
            try:
                data = api.dynamic(path).data or {}
            except NotFound:
                continue
            except ApiError:
                break
            return {str(h["id"]): items.localized(h.get("name"), settings.locale) or f"House {h['id']}"
                    for h in data.get("auctions") or [] if "id" in h}
        return {}
    return _cached(conn, f"forever:houses:{settings.region}:{ruleset_id}", 86400, fetch)


def resolve_sources(conn, api, settings, spec_type) -> list:
    """One source per house: the rulesets in WOW_RULESET, narrowed by WOW_HOUSES."""
    wanted = [normalize_ruleset(r) for r in settings.rulesets] or ["normal"]
    if "all" in wanted:
        wanted = list(HOUSES)
    unknown = [r for r in wanted if r not in HOUSES]
    if unknown:
        raise SystemExit(f"Unknown WOW_RULESET {', '.join(unknown)}. Use: {', '.join(HOUSES)} or all.")
    ids = ruleset_ids(conn, api, settings)
    explicit = [int(h) for h in settings.houses if h.strip().isdigit()]
    factions = [h.strip().lower() for h in settings.houses if not h.strip().isdigit()]

    picked: list[tuple[int, str | None, str | None]] = []
    if explicit:
        for house_id in explicit:
            info = house_info(house_id)
            picked.append((house_id, info[0] if info else None, info[1] if info else None))
    else:
        for ruleset in wanted:
            for faction, house_id in zip(FACTIONS, HOUSES[ruleset]):
                if not factions or any(f in faction for f in factions):
                    picked.append((house_id, ruleset, faction))

    listing_ruleset = ids.get(wanted[0], RULESET_IDS["normal"])
    listed = house_index(conn, api, settings, listing_ruleset)
    specs = []
    for house_id, ruleset, faction in picked:
        api_name = listed.get(str(house_id))
        faction = faction or faction_from_name(api_name)
        ruleset_id = ids.get(ruleset, listing_ruleset) if ruleset else listing_ruleset
        label = (f"{RULESET_LABELS[ruleset]} · {faction.title()}" if ruleset and faction
                 else api_name or f"House {house_id}")
        base = f"/data/wow/ruleset/{ruleset_id}/auctions/{house_id}"
        specs.append(spec_type(
            key=f"forever:{house_id}", name=label, kind="house", path=base,
            commodities_path=f"{base}/commodities", house_id=house_id, ruleset=ruleset, faction=faction))
    return specs

"""Settings, read from environment variables and an optional .env file next to dex.py."""
from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = PROJECT_ROOT / "data"
DEFAULT_DB = DATA_DIR / "itemdex.db"
DEMO_DB = DATA_DIR / "demo.db"

# Blizzard namespaces look like dynamic-forever-us (WoW: Forever), dynamic-us (retail),
# dynamic-classic-us (progression Classic) and dynamic-classic1x-us (Classic Era).
# The "tag" is the middle part.
FLAVOR_TAGS = {
    "forever": "forever",
    "retail": "",
    "classic": "classic",
    "progression": "classic",
    "classic-era": "classic1x",
    "era": "classic1x",
}
DEFAULT_LOCALE = {"us": "en_US", "eu": "en_GB", "kr": "ko_KR", "tw": "zh_TW", "cn": "zh_CN"}

# Blizzard's API terms, section 2(r): data from the API may be kept for at most 30 days.
# retention.py deletes anything older; item and pet details are re-fetched before then.
DATA_MAX_AGE_DAYS = 30
REFRESH_AFTER_DAYS = 25


def load_dotenv(path: Path) -> None:
    """Minimal .env reader (KEY=VALUE per line). Real environment variables win."""
    if not path.is_file():
        return
    for raw in path.read_text(encoding="utf-8-sig").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        if key.startswith("export "):
            key = key[len("export "):].strip()
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        elif " #" in value:
            value = value.split(" #", 1)[0].rstrip()
        os.environ.setdefault(key, value)


def _flag(value: str | None, default: bool) -> bool:
    if value is None or not value.strip():
        return default
    return value.strip().lower() in ("1", "true", "yes", "on")


def _csv(value: str | None) -> list[str]:
    return [part.strip() for part in (value or "").split(",") if part.strip()]


def _number(name: str, default, cast=float):
    raw = os.environ.get(name, "").strip()
    if not raw:
        return default
    try:
        return cast(raw)
    except ValueError:
        raise SystemExit(f"{name} must be a number, got {raw!r}") from None


@dataclass
class Settings:
    client_id: str = ""
    client_secret: str = ""
    region: str = "us"
    locale: str = "en_US"
    flavor: str = "forever"
    namespace_tag: str = "forever"
    rulesets: list[str] = field(default_factory=lambda: ["normal"])  # Forever: pvp/normal/rp/rp-pvp/hardcore/all
    realms: list[str] = field(default_factory=list)   # retail/Classic: connected-realm ids or realm slugs
    houses: list[str] = field(default_factory=list)   # alliance / horde / blackwater, or house ids
    commodities: bool = True                          # retail: region-wide commodity auction house
    db_path: Path = DEFAULT_DB

    # History and deal detection
    baseline_days: int = 14          # how far back "regular price" looks
    min_samples: int = 12            # hourly snapshots needed before an item gets a regular price
    hourly_retention_days: int = 21  # hourly rows older than this are rolled up into daily rows (max 29)
    deal_sigma: float = 3.0          # deviations below regular price to count as a deal
    deal_discount: float = 0.25      # ...and at least this much cheaper (0.25 = 25%)
    gap_discount: float = 0.5        # gap signal: cheapest listing this far below the other listings
    min_value: int = 10_000          # ignore items whose regular price is under this (copper; 10000 = 1g)
    longterm_half_life: float = 60   # long-term average: a day counts half as much after this many days (0 = off)

    @property
    def is_retail(self) -> bool:
        return self.namespace_tag == ""

    @property
    def is_forever(self) -> bool:
        return self.namespace_tag == "forever"

    def static_namespaces(self) -> list[str]:
        """Where to look up items, in order. Forever's own item data still misses many
        Classic items, so those fall back to the Classic Era namespace."""
        first = self.namespace("static")
        if self.is_forever:
            return [first, f"static-classic1x-{self.region}"]
        return [first]

    def namespace(self, kind: str) -> str:
        middle = f"{self.namespace_tag}-" if self.namespace_tag else ""
        return f"{kind}-{middle}{self.region}"


def _db_path(env) -> Path:
    """ITEMDEX_DB if set; on a Railway service with a volume, a file on that volume."""
    if env.get("ITEMDEX_DB"):
        return Path(env["ITEMDEX_DB"]).expanduser()
    if env.get("RAILWAY_VOLUME_MOUNT_PATH"):
        return Path(env["RAILWAY_VOLUME_MOUNT_PATH"]) / "itemdex.db"
    return DEFAULT_DB


def load_settings() -> Settings:
    load_dotenv(PROJECT_ROOT / ".env")
    env = os.environ
    region = (env.get("WOW_REGION") or "us").strip().lower()
    flavor = (env.get("WOW_FLAVOR") or "forever").strip().lower()
    tag = (env.get("WOW_NAMESPACE_TAG") or "").strip()
    if not tag:
        if flavor not in FLAVOR_TAGS:
            raise SystemExit(
                f"WOW_FLAVOR must be one of {', '.join(FLAVOR_TAGS)} "
                f"(or set WOW_NAMESPACE_TAG directly), got {flavor!r}"
            )
        tag = FLAVOR_TAGS[flavor]
    settings = Settings(
        client_id=(env.get("BLIZZARD_CLIENT_ID") or "").strip(),
        client_secret=(env.get("BLIZZARD_CLIENT_SECRET") or "").strip(),
        region=region,
        locale=(env.get("WOW_LOCALE") or "").strip() or DEFAULT_LOCALE.get(region, "en_US"),
        flavor=flavor,
        namespace_tag=tag,
        rulesets=[r.lower() for r in _csv(env.get("WOW_RULESET"))] or ["normal"],
        realms=_csv(env.get("WOW_REALMS")),
        houses=_csv(env.get("WOW_HOUSES")),
        commodities=_flag(env.get("WOW_COMMODITIES"), True),
        db_path=_db_path(env),
        baseline_days=_number("DEX_BASELINE_DAYS", 14, int),
        min_samples=_number("DEX_MIN_SAMPLES", 12, int),
        hourly_retention_days=_number("DEX_HOURLY_RETENTION_DAYS", 21, int),
        deal_sigma=_number("DEX_DEAL_SIGMA", 3.0),
        deal_discount=_number("DEX_DEAL_DISCOUNT_PCT", 25.0) / 100,
        gap_discount=_number("DEX_GAP_DISCOUNT_PCT", 50.0) / 100,
        min_value=_number("DEX_MIN_VALUE_COPPER", 10_000, int),
        longterm_half_life=max(0.0, _number("DEX_LONGTERM_HALF_LIFE_DAYS", 60.0)),
    )
    # Both windows have to fit inside the 30-day limit on stored data.
    settings.baseline_days = max(1, min(settings.baseline_days, DATA_MAX_AGE_DAYS - 2))
    settings.hourly_retention_days = min(max(settings.hourly_retention_days, settings.baseline_days + 1),
                                         DATA_MAX_AGE_DAYS - 1)
    return settings

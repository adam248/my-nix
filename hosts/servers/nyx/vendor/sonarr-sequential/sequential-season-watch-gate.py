#!/usr/bin/env python3
"""Sequential Sonarr seasons gated by download-complete + Plex watch %.

Keeps the existing rule that season N+1 cannot start until earlier seasons are
download-complete (aired episodes have files). Adds: season N+1 is only allowed
to be monitored when *every* prior season is also ≥ threshold watched among
*aired so far* episodes (any Plex account with view_count > 0 on this server).

Dry-run by default. Use --apply to PUT season monitored flags via the Sonarr API.

Watch source: Plex SQLite (com.plexapp.plugins.library.db) or a compact JSON
export produced by sequential-season-watch-gate.sh.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sqlite3
import sys
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def _load_monitor():
    """Load sequential-season-monitor.py (hyphenated filename) for shared helpers."""
    import importlib.util

    path = Path(__file__).resolve().parent / "sequential-season-monitor.py"
    spec = importlib.util.spec_from_file_location("seq_mon", path)
    if spec is None or spec.loader is None:
        print(f"error: cannot load {path}", file=sys.stderr)
        raise SystemExit(1)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["seq_mon"] = mod
    spec.loader.exec_module(mod)
    return mod


_mon = _load_monitor()
SonarrClient = _mon.SonarrClient
api_key_from_config_xml = _mon.api_key_from_config_xml
die = _mon.die
parse_air_date = _mon.parse_air_date
season_is_complete = _mon.season_is_complete


DEFAULT_PLEX_DB = (
    "/metadata/plex/Plex Media Server/Plug-in Support/Databases/"
    "com.plexapp.plugins.library.db"
)


@dataclass
class SeasonWatch:
    aired: int
    watched: int
    unknown: bool = False  # no plex match / no data

    @property
    def fraction(self) -> float | None:
        if self.unknown:
            return None
        if self.aired <= 0:
            return 1.0  # vacuous: no aired eps to watch
        return self.watched / self.aired

    def ok(self, threshold: float) -> bool | None:
        if self.unknown:
            return None
        frac = self.fraction
        if frac is None:
            return None
        return frac >= threshold


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description=(
            "Sequential season monitor with Plex watch gate "
            "(download-complete + ≥threshold watched on prior season). "
            "Dry-run by default; --apply writes Sonarr."
        )
    )
    p.add_argument(
        "--url",
        default=os.environ.get("SONARR_URL", "https://sonarr.nyx.home"),
        help="Sonarr base URL (default: SONARR_URL or https://sonarr.nyx.home)",
    )
    p.add_argument(
        "--api-key",
        default=os.environ.get("SONARR_API_KEY", ""),
        help="Sonarr API key (or set SONARR_API_KEY)",
    )
    p.add_argument(
        "--config-xml",
        default=os.environ.get("SONARR_CONFIG_XML", ""),
        help="Read ApiKey from Sonarr config.xml (on-host)",
    )
    p.add_argument(
        "--series-id",
        type=int,
        action="append",
        default=[],
        help="Only process this series id (repeatable)",
    )
    p.add_argument(
        "--include-unmonitored-series",
        action="store_true",
        help="Also process series with monitored=false (default: skip)",
    )
    p.add_argument(
        "--threshold",
        type=float,
        default=float(os.environ.get("WATCH_GATE_THRESHOLD", "0.5")),
        help="Watch fraction required on prior season (default 0.5)",
    )
    p.add_argument(
        "--plex-db",
        default=os.environ.get("PLEX_LIBRARY_DB", ""),
        help=f"Path to Plex library DB (default on nyx: {DEFAULT_PLEX_DB})",
    )
    p.add_argument(
        "--plex-watch-json",
        default=os.environ.get("PLEX_WATCH_JSON", ""),
        help="Compact JSON export of Plex watch state (alternative to --plex-db)",
    )
    p.add_argument(
        "--insecure",
        action="store_true",
        help="Skip TLS certificate verification",
    )
    p.add_argument(
        "--json",
        action="store_true",
        help="Print machine-readable report as JSON",
    )
    p.add_argument(
        "--apply",
        action="store_true",
        help="Write season monitored flags to Sonarr (default: dry-run)",
    )
    return p.parse_args()


def aired_sonarr_episodes(
    episodes: list[dict], season_number: int, now: datetime
) -> list[dict]:
    """Aired (or no-air-date) episodes in a season — same rules as download-complete."""
    eps = [e for e in episodes if e.get("seasonNumber") == season_number]
    aired: list[dict] = []
    for e in eps:
        air = parse_air_date(e)
        if air is None or air <= now:
            aired.append(e)
    return aired


def _table_cols(conn: sqlite3.Connection, table: str) -> set[str]:
    try:
        rows = conn.execute(f"PRAGMA table_info({table})").fetchall()
    except sqlite3.Error:
        return set()
    return {r[1] for r in rows}


def _parse_agent_guid(guid: str) -> tuple[str | None, str | None, int | None, int | None]:
    """Parse classic agent guids into (tvdb, tmdb, season, episode)."""
    if not guid:
        return None, None, None, None
    # com.plexapp.agents.thetvdb://12345/1/5?lang=en
    m = re.search(
        r"agents\.thetvdb://(\d+)(?:/(\d+)(?:/(\d+))?)?",
        guid,
        re.I,
    )
    if m:
        return (
            m.group(1),
            None,
            int(m.group(2)) if m.group(2) else None,
            int(m.group(3)) if m.group(3) else None,
        )
    m = re.search(
        r"agents\.themoviedb://(\d+)(?:/(\d+)(?:/(\d+))?)?",
        guid,
        re.I,
    )
    if m:
        return (
            None,
            m.group(1),
            int(m.group(2)) if m.group(2) else None,
            int(m.group(3)) if m.group(3) else None,
        )
    m = re.match(r"tvdb://(\d+)", guid, re.I)
    if m:
        return m.group(1), None, None, None
    m = re.match(r"tmdb://(\d+)", guid, re.I)
    if m:
        return None, m.group(1), None, None
    return None, None, None, None


def norm_title_year(title: str, year: Any = None) -> str:
    """Normalize for Sonarr↔Plex matching when only plex:// guids exist (no tvdb table)."""
    s = f"{title or ''} {year or ''}".lower()
    s = re.sub(r"[^\w\s]", " ", s)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def folder_key_from_path(path: str) -> str:
    """Basename of a series folder, normalized (e.g. /media/series/Foo (2014) → foo 2014)."""
    if not path:
        return ""
    base = Path(path.rstrip("/")).name
    # Strip trailing (YYYY) then re-add year via norm
    m = re.match(r"^(.*?)(?:\s*\((\d{4})\))?$", base)
    if m:
        return norm_title_year(m.group(1), m.group(2))
    return norm_title_year(base)


class PlexWatchIndex:
    """Map show identity → season → episode → watched_by_anyone.

    Keys (first match wins on lookup): tvdb id, tmdb id, normalized title+year,
    normalized on-disk series folder name. Modern Plex DBs often only have
    plex:// guids (no guids table) — title/folder matching covers that.
    """

    def __init__(self) -> None:
        self.by_key: dict[tuple[str, str], dict[int, dict[int, bool]]] = {}
        self.show_titles: dict[tuple[str, str], str] = {}

    def _add_to_key(
        self, key: tuple[str, str], season: int, episode: int, watched: bool, title: str
    ) -> None:
        seasons = self.by_key.setdefault(key, {})
        eps = seasons.setdefault(season, {})
        eps[episode] = bool(eps.get(episode)) or watched
        if title:
            self.show_titles[key] = title

    def add_episode(
        self,
        *,
        tvdb: str | None = None,
        tmdb: str | None = None,
        title: str = "",
        year: Any = None,
        folder: str = "",
        season: int,
        episode: int,
        watched: bool,
    ) -> None:
        if season < 1 or episode < 1:
            return
        keys: list[tuple[str, str]] = []
        if tvdb:
            keys.append(("tvdb", str(tvdb)))
        if tmdb:
            keys.append(("tmdb", str(tmdb)))
        ty = norm_title_year(title, year)
        if ty:
            keys.append(("titleyear", ty))
        fk = folder_key_from_path(folder) if folder else ""
        if not fk and folder:
            fk = norm_title_year(folder)
        if fk:
            keys.append(("folder", fk))
        for key in keys:
            self._add_to_key(key, season, episode, watched, title)

    def lookup(
        self,
        tvdb_id: Any = None,
        tmdb_id: Any = None,
        title: str = "",
        year: Any = None,
        path: str = "",
    ) -> tuple[dict[int, dict[int, bool]] | None, str]:
        if tvdb_id and int(tvdb_id) > 0:
            key = ("tvdb", str(int(tvdb_id)))
            if key in self.by_key:
                return self.by_key[key], "tvdb"
        if tmdb_id and int(tmdb_id) > 0:
            key = ("tmdb", str(int(tmdb_id)))
            if key in self.by_key:
                return self.by_key[key], "tmdb"
        fk = folder_key_from_path(path) if path else ""
        if fk and ("folder", fk) in self.by_key:
            return self.by_key[("folder", fk)], "folder"
        ty = norm_title_year(title, year)
        if ty and ("titleyear", ty) in self.by_key:
            return self.by_key[("titleyear", ty)], "titleyear"
        # title-only fallback (no year) if unique enough — try title+year without year
        if title:
            ty2 = norm_title_year(title, None)
            # Prefer exact titleyear keys that start with same title words + any year
            matches = [
                (k, v)
                for k, v in self.by_key.items()
                if k[0] == "titleyear" and (k[1] == ty2 or k[1].startswith(ty2 + " "))
            ]
            if len(matches) == 1:
                return matches[0][1], "title"
        return None, "missing"


def load_plex_watch_json(path: str) -> PlexWatchIndex:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    idx = PlexWatchIndex()
    shows = data.get("shows") if isinstance(data, dict) else data
    if not isinstance(shows, list):
        die(f"bad plex watch json: expected shows list in {path}")
    for show in shows:
        if not isinstance(show, dict):
            continue
        tvdb = show.get("tvdb")
        tmdb = show.get("tmdb")
        title = str(show.get("title") or "")
        year = show.get("year")
        folder = str(show.get("folder") or "")
        for ep in show.get("episodes") or []:
            if not isinstance(ep, dict):
                continue
            try:
                sn = int(ep["season"])
                en = int(ep["episode"])
            except (KeyError, TypeError, ValueError):
                continue
            idx.add_episode(
                tvdb=str(tvdb) if tvdb else None,
                tmdb=str(tmdb) if tmdb else None,
                title=title,
                year=year,
                folder=folder,
                season=sn,
                episode=en,
                watched=bool(ep.get("watched")),
            )
    return idx


def load_plex_watch_db(path: str) -> PlexWatchIndex:
    """Read Plex library DB; episode watched if any account has view_count > 0."""
    db = Path(path)
    if not db.is_file():
        die(f"plex db not found: {path}")

    # Open normally so a copied -wal companion is applied (mode=ro URI can miss it).
    try:
        conn = sqlite3.connect(str(db), timeout=60)
    except sqlite3.Error as e:
        die(f"cannot open plex db {path}: {e}")

    conn.row_factory = sqlite3.Row
    idx = PlexWatchIndex()
    try:
        mi_cols = _table_cols(conn, "metadata_items")
        if not mi_cols:
            die("plex db has no metadata_items table")
        if "parent_id" not in mi_cols or "index" not in mi_cols:
            die("plex metadata_items missing parent_id/index")

        # --- watched (any account): modern Plex keys settings by plex:// guid only ---
        watched_ids: set[int] = set()
        watched_guids: set[str] = set()
        set_cols = _table_cols(conn, "metadata_item_settings")
        if set_cols:
            if "metadata_item_id" in set_cols and "view_count" in set_cols:
                for (mid,) in conn.execute(
                    "SELECT DISTINCT metadata_item_id FROM metadata_item_settings "
                    "WHERE view_count > 0 AND metadata_item_id IS NOT NULL"
                ):
                    if mid is not None:
                        watched_ids.add(int(mid))
            if "guid" in set_cols and "view_count" in set_cols:
                for (g,) in conn.execute(
                    "SELECT DISTINCT guid FROM metadata_item_settings "
                    "WHERE view_count > 0 AND guid IS NOT NULL AND guid != ''"
                ):
                    watched_guids.add(str(g))

        # --- show id → tvdb/tmdb/title/year (guids table optional; new agent often absent) ---
        show_meta: dict[int, dict[str, Any]] = {}

        for row in conn.execute(
            "SELECT id, title, year, guid FROM metadata_items WHERE metadata_type = 2"
        ):
            sid = int(row["id"])
            title = str(row["title"] or "")
            year = row["year"]
            tvdb, tmdb, _, _ = _parse_agent_guid(str(row["guid"] or ""))
            show_meta[sid] = {
                "title": title,
                "year": year,
                "tvdb": tvdb,
                "tmdb": tmdb,
                "folder": "",
            }

        guid_cols = _table_cols(conn, "guids")
        if guid_cols and {"metadata_item_id", "guid"} <= guid_cols:
            for row in conn.execute(
                "SELECT metadata_item_id, guid FROM guids "
                "WHERE guid LIKE 'tvdb://%' OR guid LIKE 'tmdb://%' "
                "OR guid LIKE 'thetvdb://%' OR guid LIKE 'themoviedb://%' "
                "OR guid LIKE '%agents.thetvdb://%' OR guid LIKE '%agents.themoviedb://%'"
            ):
                sid = int(row["metadata_item_id"])
                if sid not in show_meta:
                    continue
                g = str(row["guid"] or "")
                tvdb, tmdb, _, _ = _parse_agent_guid(g)
                if g.lower().startswith("tvdb://") or g.lower().startswith("thetvdb://"):
                    tvdb = g.split("://", 1)[1].split("?", 1)[0].split("/", 1)[0]
                elif g.lower().startswith("tmdb://") or g.lower().startswith("themoviedb://"):
                    tmdb = g.split("://", 1)[1].split("?", 1)[0].split("/", 1)[0]
                if tvdb:
                    show_meta[sid]["tvdb"] = tvdb
                if tmdb:
                    show_meta[sid]["tmdb"] = tmdb

        if not show_meta:
            die("no TV shows (metadata_type=2) found in plex db")

        # Series folder from a media file path (best Sonarr path match on this library)
        tables = {
            r[0]
            for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")
        }
        if "media_parts" in tables and "media_items" in tables:
            for row in conn.execute(
                """
                SELECT show.id AS show_id, mp.file AS file
                FROM metadata_items ep
                JOIN metadata_items season
                  ON ep.parent_id = season.id AND season.metadata_type = 3
                JOIN metadata_items show
                  ON season.parent_id = show.id AND show.metadata_type = 2
                JOIN media_items mi ON mi.metadata_item_id = ep.id
                JOIN media_parts mp ON mp.media_item_id = mi.id
                WHERE ep.metadata_type = 4 AND mp.file IS NOT NULL AND mp.file != ''
                """
            ):
                sid = int(row["show_id"])
                if sid not in show_meta or show_meta[sid]["folder"]:
                    continue
                f = str(row["file"])
                # /media/series/Show Name (2014)/Season 01/file.mkv → Show Name (2014)
                parts = Path(f).parts
                if "series" in parts:
                    i = parts.index("series")
                    if i + 1 < len(parts):
                        show_meta[sid]["folder"] = parts[i + 1]
                        continue
                # fallback: parent of file, or parent of parent if looks like season folder
                parent = Path(f).parent.name
                if re.match(r"(?i)^season\b", parent) or re.match(r"(?i)^s\d+$", parent):
                    show_meta[sid]["folder"] = Path(f).parent.parent.name
                else:
                    show_meta[sid]["folder"] = parent

        ep_q = """
            SELECT
              show.id AS show_id,
              season.`index` AS season_num,
              ep.`index` AS episode_num,
              ep.id AS episode_id,
              ep.guid AS episode_guid
            FROM metadata_items ep
            JOIN metadata_items season ON ep.parent_id = season.id AND season.metadata_type = 3
            JOIN metadata_items show ON season.parent_id = show.id AND show.metadata_type = 2
            WHERE ep.metadata_type = 4
        """
        n_eps = 0
        for row in conn.execute(ep_q):
            show_id = int(row["show_id"])
            meta = show_meta.get(show_id)
            if not meta:
                continue
            try:
                sn = int(row["season_num"])
                en = int(row["episode_num"])
            except (TypeError, ValueError):
                continue
            eid = int(row["episode_id"])
            eguid = str(row["episode_guid"] or "")
            watched = eid in watched_ids or (eguid in watched_guids if eguid else False)
            idx.add_episode(
                tvdb=meta.get("tvdb"),
                tmdb=meta.get("tmdb"),
                title=meta.get("title") or "",
                year=meta.get("year"),
                folder=meta.get("folder") or "",
                season=sn,
                episode=en,
                watched=watched,
            )
            n_eps += 1

        if n_eps == 0:
            die("no episodes linked under TV shows in plex db")
    finally:
        conn.close()
    return idx


def season_watch_for_sonarr(
    aired_eps: list[dict],
    plex_season: dict[int, bool] | None,
    plex_match: str,
) -> SeasonWatch:
    if plex_match == "missing" or plex_season is None:
        return SeasonWatch(aired=len(aired_eps), watched=0, unknown=True)
    if not aired_eps:
        return SeasonWatch(aired=0, watched=0, unknown=False)
    watched = 0
    for e in aired_eps:
        en = e.get("episodeNumber")
        if not isinstance(en, int):
            continue
        if plex_season.get(en):
            watched += 1
    return SeasonWatch(aired=len(aired_eps), watched=watched, unknown=False)


def desired_with_watch_gate(
    seasons: list[dict],
    episodes: list[dict],
    now: datetime,
    plex_seasons: dict[int, dict[int, bool]] | None,
    plex_match: str,
    threshold: float,
) -> tuple[dict[int, bool], dict[int, str], dict[int, SeasonWatch], int | None, str | None]:
    """Return desired monitored map, download notes, watch stats, first incomplete, block reason."""
    nums = sorted(
        s["seasonNumber"]
        for s in seasons
        if isinstance(s.get("seasonNumber"), int) and s["seasonNumber"] >= 1
    )
    complete: dict[int, bool] = {}
    dl_notes: dict[int, str] = {}
    watches: dict[int, SeasonWatch] = {}

    for n in nums:
        ok, note = season_is_complete(episodes, n, now)
        complete[n] = ok
        dl_notes[n] = note
        aired = aired_sonarr_episodes(episodes, n, now)
        plex_s = plex_seasons.get(n) if plex_seasons else None
        watches[n] = season_watch_for_sonarr(aired, plex_s, plex_match)

    first_incomplete: int | None = None
    for n in nums:
        if not complete[n]:
            first_incomplete = n
            break

    desired: dict[int, bool] = {}
    block_reason: str | None = None

    if first_incomplete is None:
        for n in nums:
            desired[n] = True
        return desired, dl_notes, watches, None, None

    f = first_incomplete
    priors = [k for k in nums if k < f]
    priors_watch_ok = True
    for k in priors:
        w = watches[k]
        ok = w.ok(threshold)
        if ok is True:
            continue
        priors_watch_ok = False
        if ok is None:
            block_reason = (
                f"S{f} blocked: prior S{k} watch unknown "
                f"(plex_match={plex_match})"
            )
        else:
            frac = w.fraction
            pct = f"{frac * 100:.0f}%" if frac is not None else "?"
            block_reason = (
                f"S{f} blocked: prior S{k} watched {w.watched}/{w.aired} "
                f"({pct} < {threshold * 100:.0f}%)"
            )
        break

    for n in nums:
        if n < f:
            desired[n] = True
        elif n == f:
            desired[n] = priors_watch_ok
        else:
            desired[n] = False

    return desired, dl_notes, watches, first_incomplete, block_reason


def main() -> None:
    args = parse_args()
    if args.threshold < 0 or args.threshold > 1:
        die("--threshold must be between 0 and 1")

    api_key = args.api_key
    if not api_key and args.config_xml:
        api_key = api_key_from_config_xml(args.config_xml)
    if not api_key:
        die("missing API key: set SONARR_API_KEY, pass --api-key, or --config-xml")

    url = args.url
    if args.config_xml and url.rstrip("/") == "https://sonarr.nyx.home":
        url = os.environ.get("SONARR_URL", "http://127.0.0.1:8989")

    plex_json = args.plex_watch_json.strip()
    plex_db = args.plex_db.strip() or (
        DEFAULT_PLEX_DB if Path(DEFAULT_PLEX_DB).is_file() else ""
    )
    if plex_json:
        plex_idx = load_plex_watch_json(plex_json)
        plex_src = f"json:{plex_json}"
    elif plex_db:
        plex_idx = load_plex_watch_db(plex_db)
        plex_src = f"db:{plex_db}"
    else:
        die(
            "need Plex watch data: pass --plex-watch-json, --plex-db, "
            "or run on nyx with the default library DB present"
        )

    client = SonarrClient(url, api_key, insecure=args.insecure)
    now = datetime.now(timezone.utc)

    series_list = client.get("/api/v3/series")
    if not isinstance(series_list, list):
        die("unexpected /api/v3/series response")
    if args.series_id:
        want = set(args.series_id)
        series_list = [s for s in series_list if s.get("id") in want]

    reports: list[dict[str, Any]] = []
    skipped = 0
    applied = 0

    for series in sorted(series_list, key=lambda s: (s.get("title") or "").lower()):
        if not args.include_unmonitored_series and not series.get("monitored"):
            skipped += 1
            continue

        sid = series["id"]
        title = series.get("title") or f"id={sid}"
        seasons = series.get("seasons") or []
        episodes = client.get(f"/api/v3/episode?seriesId={sid}")
        if not isinstance(episodes, list):
            print(f"warn: skip {title}: bad episode list", file=sys.stderr)
            continue

        plex_seasons, plex_match = plex_idx.lookup(
            tvdb_id=series.get("tvdbId"),
            tmdb_id=series.get("tmdbId"),
            title=str(series.get("title") or ""),
            year=series.get("year"),
            path=str(series.get("path") or ""),
        )
        desired, dl_notes, watches, first_inc, block_reason = desired_with_watch_gate(
            seasons,
            episodes,
            now,
            plex_seasons,
            plex_match,
            args.threshold,
        )

        season_changes: list[dict[str, Any]] = []
        season_rows: list[dict[str, Any]] = []
        new_seasons: list[dict] = []
        for s in seasons:
            sn = s.get("seasonNumber")
            if not isinstance(sn, int):
                new_seasons.append(s)
                continue
            if sn < 1:
                new_seasons.append(s)
                continue
            cur = bool(s.get("monitored"))
            want_m = desired.get(sn, cur)
            entry = dict(s)
            entry["monitored"] = want_m
            new_seasons.append(entry)
            w = watches.get(sn) or SeasonWatch(0, 0, unknown=True)
            frac = w.fraction
            row = {
                "season": sn,
                "monitored_now": cur,
                "monitored_desired": want_m,
                "download": dl_notes.get(sn, ""),
                "watch_aired": w.aired,
                "watch_watched": w.watched,
                "watch_pct": None if frac is None else round(frac * 100, 1),
                "watch_unknown": w.unknown,
            }
            season_rows.append(row)
            if cur != want_m:
                season_changes.append(
                    {
                        "season": sn,
                        "from": cur,
                        "to": want_m,
                        "download": row["download"],
                        "watch": (
                            "unknown"
                            if w.unknown
                            else f"{w.watched}/{w.aired} ({row['watch_pct']}%)"
                        ),
                    }
                )

        report = {
            "id": sid,
            "title": title,
            "tvdbId": series.get("tvdbId"),
            "tmdbId": series.get("tmdbId"),
            "plex_match": plex_match,
            "firstIncompleteSeason": first_inc,
            "block_reason": block_reason,
            "seasons": season_rows,
            "changes": season_changes,
            "applied": False,
        }
        # Report series that change, are blocked on watch, or still have a download gap.
        if season_changes or block_reason or first_inc is not None:
            reports.append(report)
            if not args.json:
                print(f"\n{title} (id={sid}) plex={plex_match} first_incomplete=S{first_inc}")
                if block_reason:
                    print(f"  !! {block_reason}")
                for row in season_rows:
                    flag = ""
                    if row["monitored_now"] != row["monitored_desired"]:
                        verb = "MONITOR" if row["monitored_desired"] else "UNMONITOR"
                        flag = f"  => {'will' if args.apply else 'would'} {verb}"
                    watch_s = (
                        "watch=unknown"
                        if row["watch_unknown"]
                        else f"watch={row['watch_watched']}/{row['watch_aired']} ({row['watch_pct']}%)"
                    )
                    print(
                        f"  S{row['season']}: mon {row['monitored_now']}->{row['monitored_desired']}"
                        f"  [{row['download']}]  {watch_s}{flag}"
                    )

        if args.apply and season_changes:
            body = dict(series)
            body["seasons"] = new_seasons
            client.put(f"/api/v3/series/{sid}", body)
            applied += 1
            report["applied"] = True
            if not args.json:
                print("  applied.")

    if args.json:
        print(
            json.dumps(
                {
                    "mode": "apply" if args.apply else "dry-run",
                    "threshold": args.threshold,
                    "plex_source": plex_src,
                    "seriesReported": len(reports),
                    "seriesSkippedUnmonitored": skipped,
                    "seriesApplied": applied,
                    "reports": reports,
                },
                indent=2,
            )
        )
    else:
        mode = "APPLY" if args.apply else "DRY-RUN"
        print(
            f"\n==> {mode} watch-gate (threshold={args.threshold:.0%}, plex={plex_src}): "
            f"{len(reports)} series reported "
            f"({skipped} unmonitored series skipped)"
        )
        changed = sum(1 for r in reports if r["changes"])
        blocked = sum(1 for r in reports if r.get("block_reason"))
        print(f"    monitor flag changes: {changed}; blocked on watch: {blocked}")
        if args.apply:
            print(f"    Sonarr series updated: {applied}")
        else:
            print("    Re-run with --apply to write these to Sonarr.")


if __name__ == "__main__":
    main()

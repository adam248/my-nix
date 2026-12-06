#!/usr/bin/env python3
"""Enforce sequential season monitoring in Sonarr.

For each monitored series: find the first season (seasonNumber >= 1) that is not
yet 100% complete for *aired* episodes. That season stays monitored. All later
seasons are unmonitored (even if already complete) so downloads do not jump ahead.
Earlier seasons that are already complete stay monitored so quality upgrades can
still run. When every season is complete, all stay monitored for upgrades.

Dry-run by default. Use --apply to PUT changes via the Sonarr API.

Auth: SONARR_API_KEY or --api-key. URL: SONARR_URL or --url
  (default https://sonarr.nyx.home).
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from typing import Any


def die(msg: str, code: int = 1) -> None:
    print(f"error: {msg}", file=sys.stderr)
    raise SystemExit(code)


def api_key_from_config_xml(path: str) -> str:
    import re

    try:
        text = open(path, encoding="utf-8").read()
    except OSError as e:
        die(f"cannot read config.xml {path}: {e}")
    m = re.search(r"<ApiKey>([^<]+)</ApiKey>", text, re.I)
    if not m:
        die(f"no <ApiKey> in {path}")
    return m.group(1).strip()


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="Unmonitor later Sonarr seasons until earlier seasons are complete (aired eps)."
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
        help="Read ApiKey from Sonarr config.xml (on-host; e.g. /metadata/sonarr/config.xml)",
    )
    p.add_argument(
        "--apply",
        action="store_true",
        help="Write changes to Sonarr (default: dry-run)",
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
        "--insecure",
        action="store_true",
        help="Skip TLS certificate verification",
    )
    p.add_argument(
        "--json",
        action="store_true",
        help="Print machine-readable change list as JSON",
    )
    return p.parse_args()


class SonarrClient:
    def __init__(self, base: str, api_key: str, insecure: bool = False) -> None:
        self.base = base.rstrip("/")
        self.api_key = api_key
        self.insecure = insecure

    def _request(self, method: str, path: str, body: dict | None = None) -> Any:
        url = f"{self.base}{path}"
        data = None if body is None else json.dumps(body).encode("utf-8")
        req = urllib.request.Request(
            url,
            data=data,
            method=method,
            headers={
                "X-Api-Key": self.api_key,
                "Accept": "application/json",
                "Content-Type": "application/json",
            },
        )
        ctx = None
        if self.insecure and url.startswith("https:"):
            import ssl

            ctx = ssl._create_unverified_context()
        try:
            with urllib.request.urlopen(req, context=ctx, timeout=60) as resp:
                raw = resp.read()
                if not raw:
                    return None
                return json.loads(raw.decode("utf-8"))
        except urllib.error.HTTPError as e:
            detail = e.read().decode("utf-8", errors="replace")[:500]
            die(f"HTTP {e.code} {method} {path}: {detail}")
        except urllib.error.URLError as e:
            die(f"URL error {method} {path}: {e}")

    def get(self, path: str) -> Any:
        return self._request("GET", path)

    def put(self, path: str, body: dict) -> Any:
        return self._request("PUT", path, body)


def parse_air_date(ep: dict) -> datetime | None:
    raw = ep.get("airDateUtc") or ep.get("airDate")
    if not raw or not isinstance(raw, str):
        return None
    # Sonarr: 2024-01-15T08:00:00Z or 2024-01-15
    try:
        if raw.endswith("Z"):
            return datetime.fromisoformat(raw.replace("Z", "+00:00"))
        if "T" in raw:
            dt = datetime.fromisoformat(raw)
            return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
        return datetime.fromisoformat(raw).replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def episode_has_file(ep: dict) -> bool:
    if ep.get("hasFile") is True:
        return True
    efid = ep.get("episodeFileId")
    return isinstance(efid, int) and efid > 0


def season_is_complete(episodes: list[dict], season_number: int, now: datetime) -> tuple[bool, str]:
    """Complete = every aired episode in the season has a file. Specials ignored."""
    eps = [e for e in episodes if e.get("seasonNumber") == season_number]
    if not eps:
        return True, "no episodes"

    aired: list[dict] = []
    future = 0
    unknown_air = 0
    for e in eps:
        air = parse_air_date(e)
        if air is None:
            # No air date: treat as required (older/TBA catalogued eps)
            unknown_air += 1
            aired.append(e)
            continue
        if air <= now:
            aired.append(e)
        else:
            future += 1

    if not aired:
        return False, f"nothing aired yet ({future} future)"

    missing = [e for e in aired if not episode_has_file(e)]
    if missing:
        titles = []
        for e in missing[:5]:
            titles.append(f"E{e.get('episodeNumber')}")
        more = "" if len(missing) <= 5 else f" +{len(missing) - 5} more"
        return False, f"{len(missing)}/{len(aired)} aired missing file ({', '.join(titles)}{more})"

    extra = []
    if future:
        extra.append(f"{future} future")
    if unknown_air:
        extra.append(f"{unknown_air} no-air-date")
    detail = "all aired have files"
    if extra:
        detail += f" ({', '.join(extra)})"
    return True, detail


def desired_season_monitored(
    seasons: list[dict],
    episodes: list[dict],
    now: datetime,
) -> tuple[dict[int, bool], dict[int, str], int | None]:
    """Return map seasonNumber -> desired monitored, notes, and first incomplete season."""
    nums = sorted(
        s["seasonNumber"]
        for s in seasons
        if isinstance(s.get("seasonNumber"), int) and s["seasonNumber"] >= 1
    )
    complete: dict[int, bool] = {}
    notes: dict[int, str] = {}
    for n in nums:
        ok, note = season_is_complete(episodes, n, now)
        complete[n] = ok
        notes[n] = note

    first_incomplete: int | None = None
    for n in nums:
        if not complete[n]:
            first_incomplete = n
            break

    desired: dict[int, bool] = {}
    for n in nums:
        if first_incomplete is None:
            # All complete — keep monitored so cutoff/upgrades can still run
            desired[n] = True
        elif n < first_incomplete:
            # Earlier seasons are complete by definition; keep monitored for upgrades
            desired[n] = True
        elif n == first_incomplete:
            desired[n] = True
        else:
            # Later than the first gap — unmonitor (blocks out-of-order grabs)
            desired[n] = False
    return desired, notes, first_incomplete


def main() -> None:
    args = parse_args()
    api_key = args.api_key
    if not api_key and args.config_xml:
        api_key = api_key_from_config_xml(args.config_xml)
    if not api_key:
        die("missing API key: set SONARR_API_KEY, pass --api-key, or --config-xml")

    # On-host timer default: talk to local Sonarr when using config.xml and default URL
    url = args.url
    if args.config_xml and url.rstrip("/") == "https://sonarr.nyx.home":
        url = os.environ.get("SONARR_URL", "http://127.0.0.1:8989")

    client = SonarrClient(url, api_key, insecure=args.insecure)
    now = datetime.now(timezone.utc)

    series_list = client.get("/api/v3/series")
    if not isinstance(series_list, list):
        die("unexpected /api/v3/series response")

    if args.series_id:
        want = set(args.series_id)
        series_list = [s for s in series_list if s.get("id") in want]

    changes: list[dict[str, Any]] = []
    skipped = 0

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

        desired, notes, first_inc = desired_season_monitored(seasons, episodes, now)

        season_changes: list[dict[str, Any]] = []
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
            if cur != want_m:
                season_changes.append(
                    {
                        "season": sn,
                        "from": cur,
                        "to": want_m,
                        "note": notes.get(sn, ""),
                    }
                )

        if not season_changes:
            continue

        change = {
            "id": sid,
            "title": title,
            "firstIncompleteSeason": first_inc,
            "seasonNotes": {str(k): v for k, v in notes.items()},
            "changes": season_changes,
        }
        changes.append(change)

        if not args.json:
            print(f"\n{title} (id={sid}) first_incomplete=S{first_inc}")
            for c in season_changes:
                arrow = "monitor" if c["to"] else "UNMONITOR"
                print(
                    f"  S{c['season']}: {c['from']} -> {c['to']} ({arrow})  [{c['note']}]"
                )

        if args.apply:
            body = dict(series)
            body["seasons"] = new_seasons
            client.put(f"/api/v3/series/{sid}", body)
            if not args.json:
                print("  applied.")

    if args.json:
        print(
            json.dumps(
                {
                    "mode": "apply" if args.apply else "dry-run",
                    "seriesChanged": len(changes),
                    "seriesSkippedUnmonitored": skipped,
                    "changes": changes,
                },
                indent=2,
            )
        )
    else:
        mode = "APPLY" if args.apply else "DRY-RUN"
        print(
            f"\n==> {mode}: {len(changes)} series with season monitor changes"
            f" ({skipped} unmonitored series skipped)"
        )
        if not args.apply and changes:
            print("Re-run with --apply to write these to Sonarr.")


if __name__ == "__main__":
    main()

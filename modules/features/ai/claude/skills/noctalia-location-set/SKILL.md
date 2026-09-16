---
name: noctalia-location-set
description: Move this machine to a new place in one pass - Noctalia's weather location and coordinates, the system time zone behind every clock, the weather units that follow from the country, and the weather app's own copy of the city. Declarative, and without ever asking a service where this machine is. Use when the user states a new location or asks to change it. Trigger phrases: 'set my location to X', 'we are in X now', 'we moved to X', 'change the location', 'update my location and clock', '/noctalia-location-set'.
user-invocable: true
---

# Set this machine's location

The user names a place; you change every declared thing that follows from it, in the repo,
and apply it in the one order that does not trigger a location lookup.

Everything is declared, in two files:

| What | Where | Effect |
|---|---|---|
| City, latitude, longitude, units | `modules/hosts/nixos-scepter.nix` (`my.desktop.location`) | Noctalia's weather card, its forecast coordinates and its temperature unit, plus Mousam's city and unit system |
| Time zone | `modules/features/base/locale.nix` (`time.timeZone`) | every clock: bar, lock screen, calendar, shell |

The option is declared in `modules/features/desktop/location.nix`; its two consumers are
`desktop/niri/noctalia-location.nix` and `weather/mousam.nix`. Read the first consumer's header
before changing how any of this works; the ordering rules below come from it.

## The rule that shapes everything: nothing may ask where we are

Noctalia can resolve a city by calling `api.noctalia.dev/geocode`, and can derive one from the
source IP via `api.noctalia.dev/geolocate`. Both are deliberately dead here: the coordinates
are declared, auto-locate is pinned off, and the location cache is seeded before the shell
reads it. Do not undo that to make a step easier.

You will make **one** geocoding request, from the terminal, to turn the user's city into
coordinates and a time zone (step 1). That is a deliberate, one-off config-time lookup of a
*place*, not of *this machine*. Say so, and offer the alternative: if the user gives
coordinates and a time zone directly, skip step 1 and make no request at all.

## Step 1 - resolve the place

One call returns coordinates, the IANA time zone, and the country:

```bash
curl -s "https://geocoding-api.open-meteo.com/v1/search?name=Boulder%2C%20Colorado&count=5&language=en&format=json" \
  | jq -r '.results[] | "\(.name), \(.admin1), \(.country_code)  \(.latitude),\(.longitude)  \(.timezone)  pop=\(.population)"'
```

Pass the region in `name=` when the user gave one, URL-encoded; the search is fuzzy and the
region disambiguates (Springfield alone is a coin toss, "Springfield, Illinois" is not). Fall
back to the bare city with `count=5` if that returns nothing. Ambiguity is still the norm
(Boulder is in Colorado, Montana and Wyoming), so **confirm the match with the user** whenever
more than one result is plausible, presenting them by region and population. Never silently
take the first row.

Round the coordinates to 3 decimals (about 100 m). The forecast service snaps them to its own
grid, so more precision only sharpens what each request discloses about where the user lives.
Prefer the city center the geocoder returns over a home address.

## Step 2 - edit the two files

In `modules/hosts/nixos-scepter.nix`, the whole attribute set:

```nix
my.desktop.location = {
  city      = "Boulder, Colorado";   # the label both weather surfaces carry
  latitude  = "40.015";
  longitude = "-105.271";
  units     = "imperial";            # or "metric"; ask only when the country changes
};
```

Strings, not floats, and no trailing zero on a coordinate: Mousam matches its selected city
against Python's repr of the parsed number, so `-105.2710` silently fails that match and the
app falls back to UTC for the city's local time. `city` is free text and only ever a label, so
write it the way the user says it. In `modules/features/base/locale.nix`, set `time.timeZone`
to the IANA name from step 1, verified against `timedatectl list-timezones`.

Leave `i18n.*` alone. Those are language and formatting, not location, and a move inside one
country never touches them. Crossing into a different language region is a separate decision:
raise it, do not fold it in.

Update the comment above each edit in the same pass if it names the old place. A comment that
still says Boulder under Denver coordinates is a bug.

## Step 3 - apply it in the order that avoids a lookup

A running shell holds the old location cache in memory and never re-reads it, so writing a new
city into its settings while it runs is read as a location change and geocoded. The shell has
to be down while the change lands:

```bash
systemctl --user stop noctalia-shell      # bar disappears; niri and every window are untouched
sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter
systemctl --user start noctalia-shell     # seeds cache + settings BEFORE the shell reads them
```

Do not shortcut this to a plain `switch`. The stop is the whole point of the sequence.

## Step 4 - verify, and prove no lookup happened

```bash
# no geocode since the restart: this must print nothing
journalctl --user -u noctalia-shell --since "5 minutes ago" | grep -i geocod
# what the shell actually believes
noctalia-shell ipc call location get
jq -c '{name,latitude,longitude}' ~/.cache/noctalia/location.json
jq -c '.location | {name, autoLocate, useFahrenheit}' ~/.config/noctalia/settings.json
# the weather app
dconf read /io/github/amit9838/mousam/added-cities
dconf read /io/github/amit9838/mousam/selected-city
dconf read /io/github/amit9838/mousam/unit
# the clock
timedatectl | grep "Time zone"
```

Expected: no `Geocoded` line, one `Coordinates ready`, the cache carrying the declared
coordinates (or the grid point the forecast service served, which is also correct),
`autoLocate: false`, and the dconf keys naming the new city. A `Geocoded` line means the order
in step 3 was not followed. `selected-city` must equal the two coordinates joined by a comma,
or Mousam shows the city's local time in UTC.

The weather card refreshes on its own within 30 minutes of the restart; open the calendar
panel to confirm it names the new city. Do not add a lookup to hurry it.

## Step 5 - the one thing location does not set

**12 vs 24 hour** in Noctalia (`location.use12hourFormat`, lock screen and calendar only) is
app-managed and stays that way: it is a preference, not a fact about where the machine is, and
moving house is no reason to change it. The *bar* clock is separate again and declared in
`desktop/niri/noctalia-clock.nix`; change that one there, in the repo, never in the UI.

Mousam needs nothing by hand. Its city list and unit system are dconf settings written from
the same option (`weather/mousam.nix`), reasserted at every activation, so a city typed into
its settings panel is reverted on the next switch. If the app still shows the old place after
step 3, the `dconf` write did not happen - check the value directly (step 4) rather than
fixing it in the GUI.

## Gotchas

- **The city string is a label, nothing more.** Coordinates do the work. A typo in the city
  costs a wrong caption, never a wrong forecast.
- **Auto-locate must stay off.** It is the IP path. The module pins it; if you find it true,
  something overwrote the pin, and that is the finding to report.
- **Never re-add a geocode to "resolve" a name.** If coordinates are missing, ask.
- **`stateVersion` is not a location setting.** Do not touch it.
- A time zone change moves timestamps in every log you read afterward. Expect the jump rather
  than reading it as a fault.

## Commit

Stage the exact paths, never `git add -A`: parallel sessions share this index. Follow the
commit rules in `~/.claude/CLAUDE.md` (Conventional Commits, no trailer naming an agent,
model, or session).

```bash
git -C ~/nixos add modules/hosts/nixos-scepter.nix modules/features/base/locale.nix
git -C ~/nixos diff --cached --stat     # must show only these two
git -C ~/nixos commit -m "feat(location): move this machine to <place>"
git -C ~/nixos push
```

One commit for the move, since the location and the time zone are one change. Use
`fix(location):` when correcting coordinates or a zone that was wrong.

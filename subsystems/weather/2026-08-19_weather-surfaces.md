# 2026-08-19_weather-surfaces.md: what this machine knows about the sky

_Snapshot: 2026-08-19. Status: **LIVE, all of it** (amended 2026-09-04: the bar card was live
at the snapshot; Mousam and the shared location option were committed, not switched, and
have since been switched: `mousam` is on PATH, `mousam.nix` applies the dconf settings, the
host declares `my.desktop.location`). Subjects: `modules/features/desktop/location.nix`,
`modules/features/desktop/niri/noctalia-location.nix`,
`modules/features/weather/mousam.nix`, and the `noctalia-location-set` skill under
`modules/features/ai/claude/skills/`. The coordinates themselves are host facts and live in
`modules/hosts/nixos-scepter.nix`._

## What this subsystem owns

Every place a forecast appears on this desktop, and the single question those places all
have to answer without help: *where is this machine?*

Weather is a small feature with a disproportionate privacy surface, because a forecast is
useless without a location and the easy way to get a location is to ask a server to derive
one from the source IP. This subsystem exists to hold the two rules that keep that from
happening quietly, and to record which surfaces are bound by them.

## Rule 1: nothing asks where this machine is

Noctalia ships two lookups. `api.noctalia.dev/geocode` turns a city name into coordinates,
and `api.noctalia.dev/geolocate` derives the city from the source IP. Both are dead here:

- the coordinates are declared in the host and seeded into Noctalia's location cache before
  the shell starts,
- auto-locate is pinned off by a jq merge into the app-managed `settings.json`, because no
  IPC verb reaches it,
- the seeded cache name has to agree with the declared city, since a disagreement is itself
  a reason for the shell to geocode.

The full mechanism, including why the seeding service must be ordered before
`noctalia-shell`, is in the header of `desktop/niri/noctalia-location.nix`. Read it before
changing any of this; it is written to be read.

**A lookup of a *place* is not a lookup of *this machine*.** Turning "Boulder, Colorado"
into coordinates at config time is a deliberate, one-off question about a place on the map,
and it is allowed — the `noctalia-location-set` skill makes exactly one such request and
says so. Asking a service to tell us where we are is the thing that never happens.

What still leaves the machine with weather on: a forecast request to `api.open-meteo.com`
every 30 minutes, carrying the coordinates. That is disclosure, and it is the accepted cost
of the feature. Turning weather off in Noctalia stops it.

## Rule 2: one forecast provider, everywhere

Every weather surface reads **Open-Meteo**. This is not a preference, it is what keeps the
surfaces from contradicting each other: two forecast models over one coordinate disagree by
a degree or two more or less constantly, so a bar card on Open-Meteo beside an app on Met.no
produces two numbers that are both defensible and visibly different, and the reasonable
response to that is to stop trusting both.

This is the whole reason `mousam` is installed rather than `gnome-weather`, which is the
better-maintained program by a wide margin — GNOME platform, libgweather, a local city
database that makes even the config-time geocode unnecessary. It reads Met.no. That single
fact outweighed everything else in its favour.

The rule binds the next surface too. A weather widget, a CLI, a notification: Open-Meteo, or
it does not go in.

## The surfaces

| Surface | Where it is configured | Declarative? |
|---|---|---|
| Noctalia bar / calendar weather card | `my.desktop.location` in `modules/hosts/nixos-scepter.nix` | yes |
| Mousam's city and unit system | the same option, applied as dconf settings | yes |
| Temperature unit, both surfaces | `my.desktop.location.units` | yes |
| 12/24h clock in Noctalia | Noctalia Settings > Region | no, not a location fact |

Moving the machine touches every row plus the system time zone. That procedure is the
`noctalia-location-set` skill, which carries the ordering rule that keeps the apply step from
triggering a geocode.

## Why the location moved out of the niri namespace

The coordinates were first declared at `my.desktop.niri.location`, on the stated grounds that
only the Noctalia session consumed them. Mousam is the second consumer, which made that
statement false, so the option moved to `my.desktop.location` (`desktop/location.nix`),
desktop-neutral beside `my.desktop.wallpaper` and read by both. The migration is the cost this
document predicted; it was paid on request rather than waiting for a third surface.

`units` came with it. The enum is the shared vocabulary (`metric` / `imperial`); each consumer
translates it into its own key, because Noctalia stores a `useFahrenheit` boolean and Mousam
stores the string plus a separate switch for precipitation. One value, so the bar and the app
cannot report one place in two systems.

The time zone deliberately did NOT move. It is `time.timeZone` in `base/locale.nix`, canonical
for the whole system, and consumers that need a zone string read it from there. Mousam's city
record carries one, and it is filled from that option rather than from a second copy.

## Open

- ~~**Not switched.** Committed but no rebuild has run, so the app is not on PATH and the dconf
  settings are not applied.~~ Switched since; read live 2026-09-04
  (`/etc/profiles/per-user/simmeringc/bin/mousam`).
- **No radar anywhere.** No native Linux application does precipitation radar well;
  `xygrib` is GRIB/marine forecasting and not this. Browser for now.

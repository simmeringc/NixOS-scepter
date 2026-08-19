# 2026-08-19_weather-surfaces.md: what this machine knows about the sky

_Snapshot: 2026-08-19. Status: **the bar card is LIVE; Mousam is COMMITTED, NOT SWITCHED**
(`49ebc7d`). Subjects: `modules/features/desktop/niri/noctalia-location.nix`,
`modules/features/weather/mousam.nix`, and the `noctalia-location-set` skill under
`modules/features/ai/claude/skills/`. The coordinates themselves are host facts and live in
`modules/hosts/nixos.nix`._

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
| Noctalia bar / calendar weather card | `my.desktop.niri.location` in `modules/hosts/nixos.nix` | yes |
| Mousam's city and units | Mousam's own settings | no, deliberately |
| Temperature unit, 12/24h in Noctalia | Noctalia Settings > Region | no, not yet |

Moving the machine touches all three plus the system time zone. That procedure is the
`noctalia-location-set` skill, which carries the ordering rule that keeps step 3 from
triggering a geocode; it lists Mousam as the surface a move will silently leave behind.

## Why Mousam's location is not declared

It is the obvious next step and it is deliberately not taken.

The coordinates live at `my.desktop.niri.location`, declared inside the niri namespace
because — as that module's header states — only the Noctalia session consumes them. Wiring a
second app to the same option makes that statement false and forces the option out to a
desktop-neutral home, so that a value typed once into a settings panel can be declared. The
cost is a namespace migration and a second write target in the location skill; the benefit is
not retyping one city on the day the machine moves.

Left manual, and the skill says so out loud rather than letting it rot silently. Revisit if a
third surface ever needs the same coordinates — at three consumers the option genuinely is
desktop-neutral and should move.

## Open

- **Not switched.** `mousam` is committed but no rebuild has run, so the app is not on PATH.
- **Units are undeclared.** `location.useFahrenheit` and `location.use12hourFormat` are
  app-managed toggles. Pinning them is a small addition to the same jq merge in
  `noctalia-location.nix`; nobody has asked for it.
- **No radar anywhere.** No native Linux application does precipitation radar well;
  `xygrib` is GRIB/marine forecasting and not this. Browser for now.

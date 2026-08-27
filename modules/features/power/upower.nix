# UPower, and it is here for one reason: without it Brave aborts at random.
#
# Nothing on this machine wants a battery daemon. UPower is present because Chromium asks
# the system bus for org.freedesktop.UPower whether or not the box has a battery, and
# because the path it takes when that name is missing is broken.
#
# What the crash looks like, diagnosed 2026-08-27 against brave 1.93.129:
#
#   length_error was thrown in -fno-exceptions mode with message "basic_string"
#
# SIGABRT on the browser process, on the main thread, under ChromeMain. Intermittent --
# observed survival ranged from 3.5 seconds to over 400 -- so it reads as random death
# rather than as anything you did. It is not the profile (a brand-new user-data-dir dies
# the same way), not extensions (dies under --disable-extensions), not session restore,
# not memory, and not the GPU.
#
# Where it actually aborts, read out of the coredump and the stripped binary: a function
# that copies a std::string member, takes libc++'s long-string branch, reads that string's
# size field, and grows the destination to match -- which throws because the size is
# garbage. The same function then calls D-Bus with "org.freedesktop.UPower" and length
# 0x16, which is exactly that name's length, so there is no ambiguity about which client
# this is. A garbage size on the long branch means the source object is being read after
# it died, which is why the timing wanders and why running under --enable-logging --v=1
# hides it: different allocation timing, different garbage.
#
# The runtime half of the evidence is in every crash log, as the first line:
#
#   Failed to call method: org.freedesktop.DBus.Properties.GetAll:
#   object_path= /org/freedesktop/UPower/devices/DisplayDevice:
#   org.freedesktop.DBus.Error.ServiceUnknown: The name is not activatable
#
# So the fix is to stop Brave taking that path at all, rather than to work around a
# lifetime bug in someone else's tree. Owning the name is enough; the daemon reporting no
# battery is a perfectly good answer, and the one it would have given all along.
#
# Why this was never noticed as a regression: NOTHING IN THIS REPO EVER SET IT. UPower
# arrived transitively with GNOME and Plasma, both of which set services.upower.enable,
# and it left with them -- so it has been absent since the niri switch, which is before
# Brave was installed on 2026-08-23. Brave has therefore been crashing since the day it
# arrived. It looked like a same-day regression only because systemd-coredump vacuums
# oldest-first and the surviving dumps all happened to be from that morning; the journal
# still held a Brave SIGABRT from 02:05 that morning, hours before anything suspected.
#
# Gated on the graphical role rather than on a desktop, because the browser is what needs
# it and the browser is what the role installs. Picked up with no registration: hosts
# consume every name under flake.modules.<class> (flake/dendritic.nix).
{
  flake.modules.nixos.upower =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        services.upower.enable = true;
      };
    };
}

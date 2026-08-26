# Which of the 5080's HDMI/DP pins gets a PipeWire sink: the TV, not the desk monitor.
#
# The card (PCI 01:00.1, the audio function beside 01:00.0 render) carries four
# HDMI/DP audio pins, and ALSA's card-profile layer exposes exactly ONE stereo sink
# at a time - the profiles are mutually exclusive, so the choice of profile IS the
# choice of which screen can make sound. `output:hdmi-stereo` is the first pin,
# `output:hdmi-stereo-extra1` the second, and so on.
#
# The first pin is the LG on DP-3, which has no speakers anyone uses. The TV is the
# second, so without this the only HDMI sink on the machine plays to a silent
# monitor.
#
# It was not always wrong, which is why nothing caught it. Before rendering moved to
# the 5080 the TV was the only audio-capable sink on this card and `hdmi-stereo`
# really was the TV; the LG arriving on the same card took the first pin and pushed
# the TV to `extra1`. The sink kept its node name across that, so device-manager's
# `audioLanes` went on labelling `...hdmi-stereo` "TV speakers (HDMI)" while it had
# quietly become the monitor - a lane that selects cleanly, reports no error, and
# plays to nothing.
#
# `device.profile` rather than the purpose-named `device.profile.priority.rules`,
# and the difference is failure behavior with the TV switched off.
# find-preferred-profile.lua matches its priority list by NAME and never looks at
# availability, so it would keep selecting a dead `extra1` and leave the machine
# with no HDMI sink at all. find-best-profile.lua reads this property instead and
# requires `available ~= "no"`, falling through to its normal best-available search
# when the pin is dark - so unplugging the TV hands the sink back to the LG on its
# own, and plugging it in takes it back.
#
# `extraN` numbers the card's PCM devices, not the pins that happen to be live:
# `extra2` and `extra3` are enumerated as profiles too, permanently unavailable
# behind empty ports. So this names one fixed physical connector and does not
# renumber when the LG is unplugged. Moving the TV to a different port on this card
# is what would invalidate it, and the symptom would be audio arriving at whatever
# else is plugged into the second pin.
#
# `device.restore-profile` stays true (pipewire.nix), so a profile picked by hand in
# a mixer outranks this one and is remembered across boots. That is the intended
# override and needs no rebuild; `rm ~/.local/state/wireplumber/default-profile`
# returns the decision here.
{
  flake.modules.nixos.audio =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        services.pipewire.wireplumber.extraConfig."51-hdmi-tv-sink" = {
          "monitor.alsa.rules" = [
            {
              matches = [ { "device.name" = "alsa_card.pci-0000_01_00.1"; } ];
              actions = {
                update-props = {
                  "device.profile" = "output:hdmi-stereo-extra1";
                };
              };
            }
          ];
        };
      };
    };
}

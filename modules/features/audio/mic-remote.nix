# A microphone that arrives over the network. The machine running the Moonlight client sends
# its own mic here as RTP over the tailnet, and this publishes it as an ordinary PipeWire
# source ("remote_mic") that any application can select from a device list.
#
# It is a stream of its own rather than part of the remote-desktop session because the
# Sunshine/Moonlight protocol carries audio one direction only, host to client. There is no
# client-mic channel in it to configure, and the forks that add one drive a Windows-only
# virtual audio driver, so none of them can serve a Linux host. The finding, the sender the
# client runs, and the verification are in subsystems/remote-desktop/.
#
# The port is deliberately NOT opened in networking.firewall. Only tailscale0 is a trusted
# interface (network/tailscale.nix), so this socket answers tailnet peers and nothing else;
# reaching it from the LAN or the internet would take a firewall change that does not exist.
# That is the whole access control, so do not add an allowedUDPPorts entry for it.
{
  flake.modules.nixos.audio =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        services.pipewire.extraConfig.pipewire."99-mic-remote" = {
          "context.modules" = [
            {
              name = "libpipewire-module-rtp-source";
              # A module in context.modules is mandatory: if it fails to initialise it takes
              # pipewire.service down and the machine loses ALL audio, which is how the
              # rnnoise plugin failed before its rpath was fixed (mic-denoise.nix). This one
              # binds a socket, so it can fail for reasons outside the config. nofail keeps
              # a failure local: no remote mic, everything else still works.
              flags = [ "nofail" ];
              args = {
                # 0.0.0.0 is the SOURCE filter, not the bind address: accept from any sender.
                # Narrowing it to the client's tailnet address would harden nothing the
                # firewall does not already cover, and would break the moment that machine
                # is replaced.
                "source.ip" = "0.0.0.0";
                "source.port" = 46998;

                # Clear of Sunshine's range (47984-48010), so a Moonlight session and this
                # never contend for a port.

                # Buffer held before playout. Under this is dropouts, over it is audible lag
                # on top of the ~1 ms the tailnet costs when both machines sit on one LAN.
                "sess.latency.msec" = 60;

                # Uncompressed 16-bit big-endian mono, which is what RTP means by L16 and
                # what ffmpeg's pcm_s16be emits. Opus would cost a twentieth of the
                # bandwidth and was not taken: neither end ever sees the other's SDP, so the
                # payload type would have to agree by hand, and 768 kbit/s over a link that
                # already carries a 100 Mbit/s video stream buys nothing worth that risk.
                "audio.format" = "S16BE";
                "audio.rate" = 48000;
                "audio.channels" = 1;
                "audio.position" = [ "MONO" ];

                "stream.props" = {
                  "node.name" = "remote_mic";
                  "node.description" = "Remote Mic (Moonlight client)";
                  "media.class" = "Audio/Source";
                  # Below the on-board ALSA source's 2009 and well below rnnoise_source's
                  # 3000 (mic-denoise.nix), so appearing in the graph never makes this the
                  # default microphone. A network source that is silent whenever the client
                  # is not sending must be chosen deliberately, never inherited.
                  "priority.session" = 1000;
                };
              };
            }
          ];
        };
      };
    };
}

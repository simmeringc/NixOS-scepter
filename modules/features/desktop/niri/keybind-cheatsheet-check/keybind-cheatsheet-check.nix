# Make a comment that eats a cheatsheet section fail the build instead of the sheet.
#
# The keybind cheatsheet (desktop/niri/noctalia-keybind-cheatsheet.nix) parses this repo's
# `binds{}` and groups every bind under the last section header it saw. A comment whose
# quote lands first on its line IS a section header to that parser, so an ordinary sentence
# can silently move a run of binds under a heading nobody wrote. Twice now: a quoted CLI
# message made a section called `Function not found.`, and a wrapped line in the Brave
# migration made one called `__` that took seven binds with it.
#
# NOTHING CAUGHT EITHER, and nothing could have. The panel does not error -- it renders,
# just wrongly grouped -- and its parse cache lives in `pluginApi.pluginSettings`, which
# noctalia-shell keeps in memory and writes only at shutdown, so there is nothing on disk to
# check afterwards. The panel also declines to be screenshotted: it never appears in a
# `grim` capture or in `niri msg --json layers` however it is opened. Every route to
# verifying the rendered sheet is closed, which is what makes reimplementing its parser the
# only check available rather than merely the convenient one.
#
# TWO SURFACES, because the config has two lives.
#
#   - `cheatsheet-check`, a CLI, defaulting to the LIVE config. `~/.config/niri/config.kdl`
#     is an out-of-store symlink to the working tree, so niri applies a bind edit on save
#     with no rebuild -- and no build-time check can see it. Run this after editing binds
#     and before `noctalia-shell ipc call plugin:keybind-cheatsheet refresh`; that pair is
#     the whole post-edit ritual.
#   - A BUILD-TIME derivation over the repo's own copy. It installs its report to
#     share/keybind-cheatsheet/sections.txt, which is what puts it in the profile's closure:
#     a failing parse fails `nixos-rebuild`, not just someone's shell. The report is worth
#     keeping in its own right -- it is a dated snapshot of what the sheet renders, which is
#     otherwise unrecoverable.
#
# The rule enforced needs no list of section names and so cannot go stale: a real header
# carries a hash (`// #"Windows"`), and every phantom this repo has produced came from a
# quote with no hash in front of it. Add a section and nothing here needs touching.
#
# Role-gated like the rest of the niri features. There is no option: a check with an off
# switch is a check that gets switched off the first time it is inconvenient, and the thing
# it guards is a rule this repo already committed to in writing at the top of `binds{}`.
{
  flake.modules.homeManager.keybind-cheatsheet-check =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      parser = pkgs.writers.writePython3Bin "cheatsheet-parse" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./cheatsheet-parse.py);

      # The user-facing path, not the repo file: an out-of-store symlink to the working
      # tree, so checking it always sees the edit niri is already running.
      liveConfig = "${config.home.homeDirectory}/.config/niri/config.kdl";

      checkCli = pkgs.writeShellApplication {
        name = "cheatsheet-check";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          exec ${parser}/bin/cheatsheet-parse "''${1:-${liveConfig}}" "''${@:2}"
        '';
      };

      # The build-time half. Its output is installed, so the closure carries it and a
      # non-zero exit here fails the rebuild.
      report = pkgs.runCommand "keybind-cheatsheet-sections" { } ''
        mkdir -p "$out/share/keybind-cheatsheet"
        ${parser}/bin/cheatsheet-parse ${../config.kdl} \
          | tee "$out/share/keybind-cheatsheet/sections.txt"
      '';
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && onNiri) {
        home.packages = [
          checkCli
          report
        ];
      };
    };
}

# Primary user + the passwordless nixos-rebuild rule the agent workflow depends on.
# Do not remove the sudo rule without updating nixos_readme.md.
{
  flake.modules.nixos.base = {
    users.users.simmeringc = {
      isNormalUser = true;
      description = "Conner Simmering";
      extraGroups = [
        "networkmanager"
        "wheel"
      ];
    };

    # Passwordless `nixos-rebuild` for simmeringc (lets the agent rebuild on its own).
    security.sudo.extraRules = [
      {
        users = [ "simmeringc" ];
        commands = [
          {
            command = "/run/current-system/sw/bin/nixos-rebuild";
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];
  };
}

# Primary user. my.user names the one person this machine is for; every module reads the
# login name and home directory from it instead of writing them out. The host file sets it.
# Also the passwordless nixos-rebuild rule the agent workflow depends on.
# Do not remove the sudo rule without updating README.md.
{
  flake.modules.nixos.base =
    { config, lib, ... }:
    let
      cfg = config.my.user;
    in
    {
      options.my.user = {
        name = lib.mkOption {
          type = lib.types.str;
          example = "alice";
          description = "Login name of the primary user. Set it in the host file.";
        };
        fullName = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Full name: the account description and the git author name.";
        };
        email = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Email address: the git author email.";
        };
        home = lib.mkOption {
          type = lib.types.str;
          default = "/home/${cfg.name}";
          defaultText = lib.literalExpression ''"/home/''${config.my.user.name}"'';
          description = "Home directory of the primary user.";
        };
      };

      config = {
        users.users.${cfg.name} = {
          isNormalUser = true;
          description = cfg.fullName;
          home = cfg.home;
          extraGroups = [
            "networkmanager"
            "wheel"
          ];
        };

        # Passwordless `nixos-rebuild` for the primary user (lets the agent rebuild on its own).
        security.sudo.extraRules = [
          {
            users = [ cfg.name ];
            commands = [
              {
                command = "/run/current-system/sw/bin/nixos-rebuild";
                options = [ "NOPASSWD" ];
              }
            ];
          }
        ];
      };
    };
}

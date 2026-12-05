{
  flake.modules.nixos.laptop =
    { lib, ... }:
    let
      all = map toString (lib.range 1 9);
    in
    {
      me.desktop.profiles = {
        dual = {
          primary = "DVI-I-1";
          monitors = {
            DVI-I-1 = {
              tags = lib.remove "5" all;
              position = {
                x = 0;
                y = 0;
              };
            };
            eDP-1 = {
              scaling = 1.8;
              tags = [ "5" ];
              position = {
                # vertically centered to external monitor
                x = 249;
                y = 1080;
              };
            };
          };
        };
        laptop = {
          primary = "eDP-1";
          monitors.eDP-1 = {
            tags = all;
            scaling = 1.8;
          };
        };
      };
    };
}

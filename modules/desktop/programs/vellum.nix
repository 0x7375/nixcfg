{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      ...
    }:
    {
      services.vellum = {
        enable = true;
        settings.annotations_visible = false;
      };

      me.desktop.bindings."Mod+o" = "${lib.getExe config.services.vellum.package} toggle";
    };
}

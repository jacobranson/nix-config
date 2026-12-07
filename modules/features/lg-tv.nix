{
  # Switching the LG B4's input from the Mac. The TV takes commands over the
  # network through webOS's own API; the HDMI cable is no help, because Macs
  # don't speak HDMI-CEC.
  #
  # alga is the client: a small, maintained CLI for exactly this. It is not in
  # nixpkgs, nor are two of its dependencies, so all three are built here from
  # PyPI's wheels — pinned, rather than `uvx alga` fetching whatever is newest
  # at run time. Drop these derivations once nixpkgs carries alga.
  #
  # Pair once with `alga tv add <name> <tv-ip>` (the TV asks to accept it). `tv hdmi2` is then
  # the short form; anything else passes straight through to alga, so
  # `tv power on` wakes the TV if "Turn on via Wi-Fi" is enabled on it.
  features.lg-tv = {
    homeManager = { pkgs, ... }:
      let
        py = pkgs.python3Packages;

        wheel = { pname, version, dist ? "py3", hash, dependencies ? [ ] }:
          py.buildPythonPackage {
            inherit pname version dependencies;
            format = "wheel";
            src = py.fetchPypi {
              inherit pname version dist hash;
              format = "wheel";
              python = dist;
            };
          };

        cfgs = wheel {
          pname = "cfgs";
          version = "0.14.0";
          hash = "sha256-GESp7RTK7naMSXw9rs9s1CDRqwvLytuA4/Yesnyr/QA=";
        };

        pzp = wheel {
          pname = "pzp";
          version = "0.0.28";
          dist = "py2.py3";
          hash = "sha256-6Q3uqQU42ZGZ+bEp9G0JoLMwirS1lRLY6GKbukmDTaU=";
        };

        alga = py.toPythonApplication (wheel {
          pname = "alga";
          version = "2.3.0";
          hash = "sha256-kHaIdeJPEpFE27OUFpL/Nb1Jkuz5GTugD4SbdtGcX40=";
          dependencies = [
            cfgs
            pzp
            py.getmac
            py.rich
            py.typer
            py.wakeonlan
            py.websocket-client
          ];
        });

        tv = pkgs.writeShellScriptBin "tv" ''
          case "''${1:-}" in
            hdmi[1-4]) exec ${alga}/bin/alga input set "HDMI_''${1#hdmi}" ;;
            *) exec ${alga}/bin/alga "$@" ;;
          esac
        '';
      in
      {
        home.packages = [ alga tv ];
      };
  };
}

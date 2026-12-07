{
  features.wakeonlan = {
    # The Windows PC in the living room sleeps between uses, and waking it
    # otherwise means walking over to wiggle its mouse. A magic packet from
    # here does the same job: `wakeonlan <MAC>`. It only reaches the PC on
    # the home LAN, and only over its wired adapter.
    homeManager = { pkgs, ... }: {
      home.packages = [ pkgs.wakeonlan ];
    };
  };
}

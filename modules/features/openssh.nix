{
  # Apple's bundled OpenSSH can *use* FIDO-backed keys but is not built with the
  # helper that talks to the authenticator, so both enrolling an ed25519-sk key
  # and authenticating with one fail with "No FIDO SecurityKeyProvider
  # specified".
  #
  # nixpkgs builds OpenSSH with `--with-security-key-builtin`, which ships
  # libexec/ssh-sk-helper linked against libfido2. `ssh-keygen` itself shows no
  # libfido2 linkage — it forks the helper, which is the sandboxing design and
  # makes `otool -L ssh-keygen` a misleading way to check for support.
  #
  # In the user profile this shadows /usr/bin/ssh on PATH, so `ssh` and
  # `ssh-keygen` are the FIDO-capable builds with no SecurityKeyProvider
  # configuration to maintain.
  features.openssh = {
    homeManager = { pkgs, ... }: {
      home.packages = [ pkgs.openssh ];
    };
  };
}

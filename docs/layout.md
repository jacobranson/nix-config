# Layout

Everything is a [Den](https://github.com/denful/den) *aspect*: a named bundle
of configuration that does nothing until something includes it. Hosts and
users are the roots of that graph; features are the leaves.

## The files

| Path | Role |
| --- | --- |
| `flake.nix` | **Generated** by `nix run .#write-flake` from the `flake-file.inputs` declared across modules. |
| `modules/defaults.nix` | Required inputs and the defaults applied to every host, user and home. |
| `modules/namespaces.nix` | Declares the `features` namespace, which is what makes `features.<name>` and `<features/name>` work. |
| `modules/hosts.nix` | The registry: which hosts exist, on which system, with which users. |
| `modules/hosts/<host>.nix` | One host's aspect — mostly a list of includes. |
| `modules/users/<user>.nix` | One user's aspect — per-user settings plus includes. |
| `modules/features/*.nix` | One concern each, named `features.<name>`. |

## Classes

An aspect routes its content by class, and the class decides where the
configuration lands:

- `os` — forwarded to whichever of `nixos`/`darwin` the host actually is. Use
  it for anything genuinely shared.
- `darwin`, `nixos` — platform-specific system configuration.
- `homeManager` — the user's home-manager configuration.
- `user` — forwarded to `users.users.<name>` on the host.

`modules/features/passwordless-rebuild.nix` is the example of a single `os`
module branching internally on `pkgs.stdenv.hostPlatform.isDarwin` for the
handful of places the platforms genuinely differ.

## Includes

`includes` composes aspects. The angle-bracket form is Den's `__findFile`
sugar for a namespaced aspect:

```nix
{ __findFile, ... }: {
  den.aspects.mac-studio.includes = [ <features/homebrew> ];
}
```

Whether a feature is included from the host or from the user matters. A
feature with `homeManager` content needs a user in scope, and a feature that
grants a privilege should be scoped to the account it grants it to — which is
why `passwordless-rebuild` and `claude-code` are included from
`modules/users/jacobranson.nix` rather than from the host.

## Context-dependent aspects

An aspect can be a function of its context instead of a fixed attribute set:

```nix
features.example = { user, host, ... }: {
  name = "example(${user.userName}@${host.name})";
  os = { ... };
};
```

That is how `passwordless-rebuild` writes sudoers rules for the right username
without reaching for `config.system.primaryUser`, which does not exist on
NixOS. Den's own batteries (`<den/primary-user>`, and the `hostname` and
`define-user` defaults) are written the same way.

## Gotcha worth knowing

A module's *attribute key set* must not depend on `pkgs`, because resolving
`pkgs` needs `config`, and the module system will loop forever. Use a constant
key with a conditional value (`assertions = lib.optionals cond [ … ]`), never
`// lib.optionalAttrs cond { assertions = [ … ]; }`.

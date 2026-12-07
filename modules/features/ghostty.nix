{
  features.ghostty = {
    darwin = {
      homebrew.casks = [ "ghostty" ];

      # Right-click a folder in Finder → "New Ghostty Window Here", the
      # equivalent of Windows' "Open in Terminal". Ghostty registers the
      # service itself; it is just not in the context menu until enabled.
      #
      # nix-darwin writes NSServicesStatus as a whole, so a service toggled
      # in System Settings → Keyboard Shortcuts → Services is reset to this on
      # the next activation. Declare any others here instead.
      system.defaults.CustomUserPreferences.pbs.NSServicesStatus = {
        "com.mitchellh.ghostty - New Ghostty Window Here - openWindow" = {
          enabled_context_menu = true;
          enabled_services_menu = true;
          presentation_modes = {
            ContextMenu = true;
            ServicesMenu = true;
          };
        };
      };
    };
  };
}

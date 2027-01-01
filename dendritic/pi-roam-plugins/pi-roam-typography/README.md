# NixConfig typography

This plugin sets Pi Roam's regular text to Iosevka Charon and monospace text to IosevkaTerm Nerd Font.

NixConfig installs both fonts in `dendritic/nixos-modules/style/style.nix`.

The `pi-roam` module installs this plugin in the main and alt profiles during activation. The source is tracked in `dendritic/pi-roam-plugins/pi-roam-typography`, so deploys restore it.

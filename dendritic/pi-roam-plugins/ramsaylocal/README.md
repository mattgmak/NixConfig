# Ramsay local model

Adds one Pi Roam model provider, **Ramsay local**, seeded in Pi when this plugin loads. It offers **NemoChonk** through the keyless OpenAI-compatible endpoint `http://127.0.0.1:9292/v1` on Ramsay.

No sign-in or `models.json` entry is needed. The provider has one fixed model definition and refuses sign-in and catalog refresh. Prompt-cache settings remain available.

Files are installed under `/home/agent/.config/pi/plugins/matt.ramsaylocal/` by Home Manager. Rebuild the Ramsay configuration to update them.

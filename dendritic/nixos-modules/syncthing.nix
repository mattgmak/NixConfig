{ self, ... }:
{
  flake.nixosModules.syncthing =
    {
      username,
      hostname,
      lib,
      ...
    }:
    {
      services.syncthing = {
        enable = true;
        openDefaultPorts = true;
        # On Ramsay the module's username is root, but Hermes runs as agent and
        # needs rw on the synced Music tree, so run syncthing as agent there.
        user = if hostname == self.constants.ramsayName then "agent" else username;
        group = "users";
        configDir =
          if hostname == self.constants.ramsayName then
            "/home/agent/.config/syncthing"
          else
            "/home/${username}/.config/syncthing";
        overrideDevices = true;
        settings =
          let
            phoneName = "phone";
            newPhoneName = "nothing";
          in
          {
            devices = {
              "${phoneName}" = {
                id = "LRGIDSH-W6NIW7U-SV62HMC-EMHYALK-RSK7Y5K-OOZK7WI-IEQR6ZU-CGWRWQT";
                addresses = [ "tcp://goofypixiepro:22000" ];
                autoAcceptFolders = true;
              };
              "${newPhoneName}" = {
                id = "M2AD4LO-2NGIORW-VNCEI7E-JL422PI-3UUQIIG-YQBKEV7-LF7SWBQ-ELMI6Q7";
                addresses = [ "tcp://nothingoofy:22000" ];
                autoAcceptFolders = true;
              };
            }
            // (
              with self.constants;
              removeAttrs {
                "${laptopName}" = {
                  id = "DD7OGGM-7JBLUOS-IKEJPZC-FU53EP7-SYGKUOC-5MFNMTI-MESKECM-N4HSVQB";
                  addresses = [ "tcp://goofyenvy:22000" ];
                  autoAcceptFolders = true;
                };
                "${desktopName}" = {
                  id = "WV4SN2U-47SFFUI-SCDA7UK-MKYM6LO-63S5Y6B-SSXQNXB-PCM427Z-ICFFHAH";
                  addresses = [ "tcp://goofydesky:22000" ];
                  autoAcceptFolders = true;
                };
                "${serverName}" = {
                  id = "KRZBZS4-FQ3LM4O-JCVDEE7-E7S2QM2-3HWIQYM-NXEH2FK-V5YGJ3H-FOSHOQV";
                  addresses = [ "tcp://goofeus:22000" ];
                  autoAcceptFolders = true;
                };
                # Placeholder ID: generated on Ramsay's first syncthing run and
                # corrected before the Goofeus deploy. Both hosts must carry the
                # same ID for the shared Music folder to validate.
                "${ramsayName}" = {
                  id = "REPLACE-WITH-RAMSAYS-SYNCTHING-DEVICE-ID";
                  addresses = [ "tcp://ramsay.dab-octatonic.ts.net:22000" ];
                  autoAcceptFolders = true;
                };
              } [ hostname ]
            );
            folders =
              let
                basePath =
                  if hostname == self.constants.ramsayName then
                    "/home/agent"
                  else if hostname != self.constants.serverName then
                    "/home/${username}"
                  else
                    "/mnt/2TBSeagateHDD/syncthing";
                devices =
                  with self.constants;
                  # Ramsay mirrors Music only; every other host shares all folders
                  # with every peer.
                  if hostname == ramsayName then [ serverName ] else
                  builtins.filter (d: d != hostname) [
                    phoneName
                    laptopName
                    desktopName
                    serverName
                  ];
                # Ramsay is a peer only for Music, so it never joins the other
                # folders' device lists.
                musicDevices =
                  with self.constants;
                  if hostname == ramsayName then devices else devices ++ [ ramsayName ];
                versioning = {
                  type = "trashcan";
                  params.cleanoutDays = "30";
                };
              in
              {
                Music = {
                  path = "${basePath}/Music";
                  devices = musicDevices;
                  inherit versioning;
                };
                Obsidian = {
                  path = "${basePath}/GoofyObsidian";
                  inherit devices versioning;
                };
                OfflineMedia = {
                  path = "${basePath}/OfflineMedia";
                  inherit devices versioning;
                };
                # Phone excluded so the Electron cache never lands on it.
                LearnHarness = {
                  path = "${basePath}/LearnHarness";
                  devices =
                    with self.constants;
                    builtins.filter (d: d != hostname && d != phoneName) [
                      laptopName
                      desktopName
                      serverName
                    ];
                  inherit versioning;
                };
              };
          };
      }
      // lib.optionalAttrs (hostname == self.constants.serverName) {
        dataDir = "/mnt/2TBSeagateHDD/syncthing/default";
        configDir = "/root/.config/syncthing";
      }
      // lib.optionalAttrs (hostname == self.constants.ramsayName) {
        dataDir = "/home/agent/.local/share/syncthing";
      };

    };
}

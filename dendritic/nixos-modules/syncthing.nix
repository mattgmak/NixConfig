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
            autoAccept = hostname != self.constants.ramsayName;
          in
          {
            devices = {
              "${phoneName}" = {
                id = "LRGIDSH-W6NIW7U-SV62HMC-EMHYALK-RSK7Y5K-OOZK7WI-IEQR6ZU-CGWRWQT";
                addresses = [ "tcp://goofypixiepro:22000" ];
                autoAcceptFolders = autoAccept;
              };
              "${newPhoneName}" = {
                id = "M2AD4LO-2NGIORW-VNCEI7E-JL422PI-3UUQIIG-YQBKEV7-LF7SWBQ-ELMI6Q7";
                addresses = [ "tcp://nothinggoofy:22000" ];
                autoAcceptFolders = autoAccept;
              };
            }
            // (
              with self.constants;
              removeAttrs {
                "${laptopName}" = {
                  id = "DD7OGGM-7JBLUOS-IKEJPZC-FU53EP7-SYGKUOC-5MFNMTI-MESKECM-N4HSVQB";
                  addresses = [ "tcp://goofyenvy:22000" ];
                  autoAcceptFolders = autoAccept;
                };
                "${desktopName}" = {
                  id = "WV4SN2U-47SFFUI-SCDA7UK-MKYM6LO-63S5Y6B-SSXQNXB-PCM427Z-ICFFHAH";
                  addresses = [ "tcp://goofydesky:22000" ];
                  autoAcceptFolders = autoAccept;
                };
                "${serverName}" = {
                  id = "KRZBZS4-FQ3LM4O-JCVDEE7-E7S2QM2-3HWIQYM-NXEH2FK-V5YGJ3H-FOSHOQV";
                  addresses = [ "tcp://goofeus:22000" ];
                  autoAcceptFolders = autoAccept;
                };
                "${ramsayName}" = {
                  id = "VABUHY5-J7HQDPI-HRXWSFA-PSR33FM-UQLYGFU-27HPWKD-PRITW7B-7KHMBQU";
                  addresses = [ "tcp://ramsay.dab-octatonic.ts.net:22000" ];
                  autoAcceptFolders = autoAccept;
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
                  if hostname == ramsayName then
                    [ serverName ]
                  else
                    builtins.filter (d: d != hostname) [
                      phoneName
                      newPhoneName
                      laptopName
                      desktopName
                      serverName
                    ];
                # Ramsay is a peer only for Music, so it never joins the other
                # folders' device lists.
                # ignorePerms: the sandboxed unit cannot chmod/chown synced
                # files (EPERM storm), so perms stay as-is. ignorePatterns:
                # trashcan archives must stay per-node local; syncing them
                # collides across peers ("destination exists but is not a
                # directory").
                musicDevices =
                  with self.constants;
                  if hostname == ramsayName then
                    devices
                    ++ [
                      desktopName
                      newPhoneName
                    ]
                  else
                    devices ++ [ ramsayName ];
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
                  ignorePerms = true;
                  ignorePatterns = [ ".stversions/**" ];
                };
                Obsidian = {
                  path = "${basePath}/GoofyObsidian";
                  inherit devices versioning;
                  ignorePerms = true;
                  ignorePatterns = [ ".stversions/**" ];
                };
                OfflineMedia = {
                  path = "${basePath}/OfflineMedia";
                  inherit devices versioning;
                  ignorePerms = true;
                  ignorePatterns = [ ".stversions/**" ];
                };
                # Phone excluded so the Electron cache never lands on it.
                LearnHarness = {
                  path = "${basePath}/LearnHarness";
                  devices =
                    with self.constants;
                    builtins.filter (d: d != hostname && d != phoneName && d != newPhoneName) [
                      laptopName
                      desktopName
                      serverName
                    ];
                  inherit versioning;
                  ignorePerms = true;
                  ignorePatterns = [ ".stversions/**" ];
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
      # Goofeus root needs host ownership for synced folders.
      systemd.services.syncthing.serviceConfig.PrivateUsers = lib.mkIf (
        hostname == self.constants.serverName
      ) (lib.mkForce false);

    };
}

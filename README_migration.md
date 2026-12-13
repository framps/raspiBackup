# Migration of an installation without apt

raspiBackup installed with the previous installer `raspiBackupInstallUI.sh` or with `install.sh` doesn't get updates any more. It reports a new version, and after `sudo raspiBackup -U` it reports at the start of every run that it should be migrated (`RBK0367W`). This page describes the migration to the Debian package `raspibackup`, what changes and how the migration is reverted.

## Migrate

Any of these commands migrates raspiBackup to the Debian package:

```
curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash   # reports the installation found and migrates it

sudo raspiBackupInstallUI.sh          # update the installer in the update menu, then accept the migration
sudo raspiBackupInstallUI.sh -U       # updates the installer, call it a second time to migrate
```

The configuration, the extensions and the backup timer (systemd or cron) are kept, new options are added to the configuration. Afterwards raspiBackup is updated with `sudo raspiBackupConfig -U` or its menu M3.

## Old and new locations

The table lists what moves, what is renamed and what is added.

| Content | Installed without apt (`raspiBackupInstallUI.sh`, `install.sh`) | Debian package `raspibackup` |
|---------|------|------|
| raspiBackup | `/usr/local/bin/raspiBackup.sh`, link `raspiBackup` to it | `/usr/local/bin/raspiBackup`, link `raspiBackup.sh` to it |
| installer, configuration | `/usr/local/bin/raspiBackupInstallUI.sh`, link `raspiBackupInstallUI` to it | `/usr/local/bin/raspiBackupConfig`, links `raspiBackupInstallUI` and `raspiBackupInstallUI.sh` to it |
| backup of the configuration on an update | `/usr/local/etc/raspiBackup.conf.bak`, written by `raspiBackup -U` when it updated the configuration. Kept after the migration, no longer written and can be deleted | `/usr/local/etc/raspiBackup.conf~`: the configuration before every installation of a version, also by `apt-get upgrade`, only the last one is kept. `/usr/local/etc/raspiBackup.conf.v<config version>`, e.g. `raspiBackup.conf.v7`: the configuration before new options of a newer template are merged, one per config version. Both may contain passwords, `apt-get purge` and `raspiBackupConfig -u` delete them |
| configuration templates | downloaded on installation, not kept | `/usr/local/share/raspibackup/raspiBackup_{en,de}.conf` |
| update notices | `/var/lib/raspiBackup/update.reminder`: last reported version and number of reports. Kept after the migration, no longer used and can be deleted | `/var/lib/raspiBackup/package.reminder` instead, new: `prerelease.reminder` for betas, `package.index` for the daily refresh of the repository index |
| sample extensions | `/usr/local/bin/raspiBackup_*.sh` | `/usr/local/share/raspibackup/extensions/`, the selected ones are linked into `/usr/local/bin` |
| backup of the code on an update | `/usr/local/bin/raspiBackup.<version>.sh`, kept after the migration, no longer needed and can be deleted | none: `raspiBackupConfig -R` or `-V <version>` (menu M3, P2 or P6) installs an older version from the repository again. apt usually keeps the downloaded package in `/var/cache/apt/archives/raspibackup_<version>_all.deb` until `apt-get clean` |
| systemd units | `/etc/systemd/system/raspiBackup.{service,timer}`, written by the installer | unchanged, written by `raspiBackupConfig`. The package only adds default copies in `/usr/local/lib/systemd/system`, the units in `/etc/systemd/system` take precedence |
| manual pages | - | `/usr/local/share/man/man1/raspiBackup.1.gz`, `raspiBackupConfig.1.gz`, `man5/raspiBackup.conf.5.gz` |
| bash completion | - | `/usr/local/share/bash-completion/completions/` |
| license, changelog | - | `/usr/local/share/doc/raspibackup/` |
| apt repository | - | `/etc/apt/sources.list.d/raspibackup.sources`, `/usr/share/keyrings/raspibackup-archive-keyring.gpg` |
| former installation | - | `/var/backups/raspiBackup-legacy/` with `revertMigration.sh`, created by the migration |
| log of the installer | `raspiBackupInstallUI.log` in the current directory | `raspiBackupConfig.log` in the current directory |

All files not listed in the table are not changed, e.g. the configuration `/usr/local/etc/raspiBackup.conf`, own extensions, the systemd units in `/etc/systemd/system`, the cron file `/etc/cron.d/raspiBackup` and the other files in `/var/lib/raspiBackup`.

The commands `raspiBackup.sh` and `raspiBackupInstallUI.sh` keep working as links, so scripts, cron files and systemd units which call them don't have to be changed.

## Revert the migration

The former installation is saved in `/var/backups/raspiBackup-legacy` before the migration. If something goes wrong, revert the migration with

```
sudo raspiBackupConfig -M             # or menu M3, P5, which is shown only after a migration
```

| Step | What is done |
|------|------|
| 1 | the package is removed with `apt-get remove` (not purge) together with its apt repository and `raspiBackupConfig` |
| 2 | `raspiBackup.sh`, `raspiBackupInstallUI.sh` and their links `raspiBackup` and `raspiBackupInstallUI` are restored |
| 3 | the extensions and the configuration are restored; the configuration of the package is kept as `raspiBackup.conf.package` |
| 4 | the systemd units or the cron file are restored and the timer is enabled again if it was enabled |

After the revert, raspiBackup is again an installation without apt and runs the version saved before the migration, `raspiBackupInstallUI.sh` configures it again. It reports at the start of every run that it should be migrated to the package (`RBK0367W`) only if the saved version already contains this message. An older version only reports a new version, `sudo raspiBackup -U` installs one with the message. Migrate it again with the commands above. A migrated installation never gets this message.

If `raspiBackupConfig` isn't available any more, the saved script does the same, it needs neither the package nor network access:

```
sudo /var/backups/raspiBackup-legacy/revertMigration.sh        # asks before it starts, -y doesn't ask
```

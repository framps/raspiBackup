<p align="center">
  <img src="./images/Icon_rot_blau_final_128.png" />
</p>

# Create and keep multiple backup versions of your running Raspberries 
![](https://img.shields.io/github/release/framps/raspiBackup.svg?style=flat) 
![](https://img.shields.io/github/last-commit/framps/raspiBackup.svg?style=flat) 
![](https://img.shields.io/github/stars/framps/raspiBackup?style=flat) 

## Quick links

[One pager](https://raspibackup.linux-tips-and-tricks.de/en/home/)

[Comprehensive Documentation](https://framps.github.io/raspiBackupDoc)

## Features

* Primary features
  * Unattended full or incremental system backup with no shutdown of the system.
  * Backup types 
    * rsync
    * tar/tgz, compression bzip2, gzip, lzip, lzma, lzop, xz and zstd can also be used 
    * dd/ddz
  * No manual intervention required. Backups are created via systemd timer over night.
  * Important services can be stopped before starting the backup and will be restarted when the backup finished.
  * Any device mountable on Linux can be used as backup space (local USB disk, remote nfs drive, remote samba share, remote ssh server using sshfs, remote ftp server using curlftpfs, webdav drive using davfs, ...).
  * A local clone device can be synced with latest backup
  * Supported storage devices
    * SD card
    * eMMC
    * USB device (HDD, SSD, flash drive, USB SD adapter)
    * NVMe
  * Supported boot modes
    * SD card only
    * USB disk or SSD only (USB boot mode)
    * SD card for boot and USB disk or SSD for root system (for older Raspberries which don't support USB boot)
  * Messages and completion status of backup sent via eMail, Telegram. Pushover or Slack
  * Any additional logic can be added at various steps in the backup and restore process via extensionpoints.
  * Restored backup will boot immediately.
* Backup strategies
  * Number of backup versions to keep configurable either for sum of backups or on individual backup types
  * Smart recycle backup strategy available (e.g. save backups of last 7 days, last 4 weeks, last 12 months and last n years) - also known as grandfather, father and son backup rotation principle. The smart recycle strategy algorithm was inspired by Manuel Dewalds great article [Automating backups on a Raspberry Pi NAS](https://opensource.com/article/18/8/automate-backups-raspberry-pi)
  * Manual backups allow to create a kind of snapshot (so called raspiBackup snapshots) of the system just before major updates are done on
* Backup created can be synced with a local connected clone device
  * In case it's important to get the system up and running again immediately without any manual backup restore, raspiBackup can synchronize at the end of the backup run the just created backup with any local attached device, for example an SD card. The device then can be used immediately in the event of an unexpected system failure to boot up the system again.
* Linux backup tools used
  * Standard Linux backup tools dd, tar and rsync can be used to create a backup.
  * dd and tar are full backups. rsync uses hardlinks for incremental backups.
  * dd backups can be restored with Windows tools.
* Installation 
  * Menu driven installer installs and configures raspiBackup with all major options to get raspiBackup up and running in 5 minutes. Much more options can be configured in a configuration file.
* Usability
  * National language support:
    * English (Default)
    * German
    * Finnish ([teemue](https://github.com/teemue))
    * Chinese ([GoogleBeEvil](https://github.com/GoogleBeEvil))
    * French ([mgrafr](https://github.com/mgrafr))
    * Italien (Messages translated by Claude)
    * Spanish (Messages translated by Claude)
    * Many thanks to the folks above who translated raspiBackup messages into their native language 👍 
      * Any translation help to add other languages to raspiBackup is greatly appreciated. Please read [this page](https://framps.github.io/raspiBackupDoc/de/local-language-support-for-languages-other-than-de-and-en-l10n.html)
  * More than 270 messages inform about
    *  Backup progress 
    *  Configuration mismatches
    *  Environment mismatches
    *  Runtime errors
* Reliability 
  * Automated regressiontests make sure a new release will still backup and restore successfully. 
* Serviceability
  * Extensive logging helps to locate and fix any issues 
* Much more features available (see below).

## Support

raspiBackup is supported **only** for RaspberryOS and Ubuntu as operating system and **only** for Raspberry hardware. raspiBackup runs successfully also on other Raspberry compatible hardware and other Linux distros but any support request on these unsupported environments will be rejected. Just give it a try and be happy if it works but don't ask for any support. For details see [here](https://framps.github.io/raspiBackupDoc/supported-hardware-and-software.html).

Support is also given **only** for raspiBackup specific issues. For general Linux related questions please use other information sources. 

* [Create issues](https://github.com/framps/raspiBackup/issues/new/choose)
* [Ask questions](https://github.com/framps/raspiBackup/discussions)

## Documentation

### English
* [Comprehensive raspiBackup Documentation](https://framps.github.io/raspiBackupDoc/)
* [Installation](https://framps.github.io/raspiBackupDoc/installation-in-5-minutes.html)
* [FAQ](https://framps.github.io/raspiBackupDoc/faq.html)
* [Error messages, root causes and suggested actions](https://framps.github.io/raspiBackupDoc/error-messages.html)
* [Smart recycle backup strategy](https://framps.github.io/raspiBackupDoc/smart-recycle.html)
* [Use synology as backup space](https://framps.github.io/raspiBackupDoc/nfs-as-backuptarget.html)

### German
* [Vollständige raspiBackup Documentation](https://framps.github.io/raspiBackupDoc/)
* [Installation](https://framps.github.io/raspiBackupDoc/installation-in-5-minutes.html)
* [FAQ](https://framps.github.io/raspiBackupDoc/faq.html)
* [Fehlermeldungen, Ursachen und Behebung](https://framps.github.io/raspiBackupDoc/error-messages.html)
* [Intelligente Rotationstrategie](https://framps.github.io/raspiBackupDoc/smart-recycle.html)
* [Nutzung von einer Synology/NFS Server als Backuspace](https://framps.github.io/raspiBackupDoc/nfs-as-backuptarget.html)

### French

This README was translated into [French](README_fr). Credits to [mgrafr](https://github.com/mgrafr) for his translation work.

## Installer

The installer uses menus, checklists and radiolists similar to raspi-config and helps to install and configure major options of raspiBackup and in 5 minutes the first backup can be created.

![Screenshot1](images/raspiBackupInstallUI-1.png)
![Screenshot2](images/raspiBackupInstallUI-2.png)
![Screenshot3](images/raspiBackupInstallUI-3.png)

### Installer demo

![Demo](https://www.linux-tips-and-tricks.de/images/raspiBackupInstall_en.gif)

### Installation

raspiBackup is installed with following command:

```
curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash
```

Nothing is left in the current directory, the log is written to `/tmp`. Options are passed with `bash -s --`, e.g. `curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash -s -- --prerelease` installs the most current pre-release (beta, release candidate or alpha), `... | bash -s -- -y` installs raspiBackup without any question, `... | bash -s -- -d <url>` installs it from a mirror of the repository at `<url>` instead of GitHub and `... | bash -s -- --help` lists all options. Afterwards raspiBackup is configured with

```
sudo raspiBackupConfig
```

#### Updates and other versions

raspiBackup reports a new release after the backup. `raspiBackupConfig` installs it and every other version, either with an option or in its menu M3 "Manage versions". Every update adds new options to the configuration and keeps the existing values.

| Option of `sudo raspiBackupConfig` | Menu | Action |
|---------|------|--------|
| `-U` | M3, P1 | update to the current release |
| `-R` | M3, P2 | revert to the previous release, if an upgraded release doesn't work. It's held until it's updated with `-U` or P1. The configuration isn't reverted |
| `-p` | M3, P3 | install the most current pre-release (release candidate, beta or alpha). Updates then install newer pre-releases and finally the next release |
| `-S` | M3, P4 | revert a pre-release to the current release |
| `-V <version>` | M3, P5 | install another version, e.g. `-V 0.7.4`. It's held unless it's the current release or the most current pre-release |
| `-M` | M3, P6 | revert the migration of an installation without apt, see below. P6 is shown only after a migration |
| `-u` | M4 | uninstall raspiBackup: the package, its configuration, the backup timer and the repository. Backups are never deleted |

`-y` answers the questions of the options with yes, e.g. in scripts.

#### Files

| File | Content |
|------|---------|
| `/usr/local/bin/raspiBackup`, `/usr/local/bin/raspiBackupConfig` | commands, `raspiBackup.sh`, `raspiBackupInstallUI` and `raspiBackupInstallUI.sh` are links to them |
| `/usr/local/etc/raspiBackup.conf` | configuration |
| `/usr/local/share/raspibackup` | configuration templates |
| `/usr/local/share/raspibackup/extensions` | sample extensions, `raspiBackupConfig` links the selected ones into `/usr/local/bin` |
| `/etc/systemd/system/raspiBackup.{service,timer}` | backup timer created by `raspiBackupConfig` |
| `man raspiBackup`, `man raspiBackupConfig`, `man raspiBackup.conf` | manual pages |

### Migration of an installation without apt

raspiBackup installed with the previous installer `raspiBackupInstallUI.sh` or with `install.sh` doesn't get updates any more. It reports this after every backup. Migrate it to the Debian package with the installation command above. Alternatively update the installer with `sudo raspiBackupInstallUI.sh` (menu update) and accept the migration when it's offered, or use `sudo raspiBackupInstallUI.sh -U` twice (the first call updates the installer, the second migrates).

The configuration `/usr/local/etc/raspiBackup.conf` is kept and new options are added. The extensions and the backup timer (systemd or cron) are kept too, `/usr/local/bin/raspiBackup.sh` is still available as link. Afterwards raspiBackup is updated with `raspiBackupConfig`.

The former installation is saved in `/var/backups/raspiBackup-legacy` before the migration. If something goes wrong, `sudo raspiBackupConfig -M` or its menu M3, P6 removes the package and its apt repository and restores the former code, installer, configuration, extensions and backup timer.

### apt commands for experienced Linux users

raspiBackup is a regular Debian package `raspibackup` in a signed apt repository with the suites `stable` and `prerelease`. `raspiBackupConfig` only calls apt, so everything can be done with apt directly as well.

#### Manual installation

Instead of `raspiBackupInstall.sh` the repository can be added manually. Accept the key only if its fingerprint is `23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24`:

```
curl -fsSLO https://framps.github.io/raspiBackup/raspibackup-archive-keyring.gpg
gpg --show-keys raspibackup-archive-keyring.gpg
sudo install -m 644 raspibackup-archive-keyring.gpg /usr/share/keyrings/raspibackup-archive-keyring.gpg
sudo tee /etc/apt/sources.list.d/raspibackup.sources > /dev/null <<EOF
Types: deb
URIs: https://framps.github.io/raspiBackup
Suites: stable prerelease
Components: main
Signed-By: /usr/share/keyrings/raspibackup-archive-keyring.gpg
EOF
sudo apt-get update
sudo apt-get install raspibackup
```

#### Options of raspiBackupConfig with apt

Run `sudo apt-get update` first. The configuration is merged by the package on every update, just like with `raspiBackupConfig`.

| Option | apt commands |
|--------|--------------|
| `-U` | `sudo apt-get upgrade`. A held package isn't upgraded, release the hold with `sudo apt-mark unhold raspibackup` first |
| `-R`, `-V <version>` | `apt list -a raspibackup` lists the versions, `sudo apt-get install --allow-downgrades raspibackup=<version>` installs one and `sudo apt-mark hold raspibackup` keeps `apt-get upgrade` from replacing it |
| `-p` | `sudo apt-get install -t prerelease raspibackup` |
| `-S` | `sudo apt-get install raspibackup/stable` |
| `-u` | see the table below |
| `-M` | `sudo /var/backups/raspiBackup-legacy/revertMigration.sh`, which works without `raspiBackupConfig` too |

| Command | Removes |
|---------|---------|
| `sudo apt-get remove raspibackup` | code, backup timer and links of the extensions. The configuration is kept |
| `sudo apt-get purge raspibackup` | additionally the configuration, `/var/lib/raspiBackup` and `/var/log/raspiBackup` |

The repository is removed with `sudo rm /etc/apt/sources.list.d/raspibackup.sources /usr/share/keyrings/raspibackup-archive-keyring.gpg && sudo apt-get update`. Backups are never deleted.

## Donation

raspiBackup is maintained just by me - framp. If you find raspiBackup useful please donate to support future development and acknowledge support. For details how to donate see [here](https://framps.github.io/raspiBackupDoc/introduction.html#donation)

## Social media

 * [Youtube](https://www.youtube.com/channel/UCnFHtfMXVpWy6mzMazqyINg) - Videos in English and German
 * [Twitter](https://twitter.com/search?q=%23raspiBackup&src=typed_query) - News and announcements in English only
 * [Facebook](https://www.facebook.com/raspiBackup) - News, discussions, announcements and misc background information in English and German
 * [Reddit](https://www.reddit.com/r/raspiBackup/) - News, announcements in English only

## Miscellaneous sample scripts [(Code)](https://github.com/framps/raspiBackup/tree/master/helper)

* Convenient helper script to backup and restore a backup. [(Code)](https://github.com/framps/raspiBackup/blob/master/helper/raspiBackupDialog.sh)

* Sample wrapper scripts to add any activities before and after backup [(Code)](https://github.com/framps/raspiBackup/blob/master/helper/raspiBackupWrapper.sh)

* Sample wrapper script which checks whether a nfsserver is online, mounts one exported directory and invokes raspiBackup. If the nfsserver is not online no backup is started. [(Code)](https://github.com/framps/raspiBackup/blob/master/helper/raspiBackupNfsWrapper.sh)

* Sample script which restores an existing tar or rsync backup created by raspiBackup into an image file and then shrinks the image with [pishrink](https://github.com/Drewsif/PiShrink). Result is the smallest possible dd image backup. When this image is restored via dd or windisk32imager it's expanding the root partition to the maximum possible size. [(Code)](https://github.com/framps/raspiBackup/blob/master/helper/raspiBackupRestore2Image.sh)

## Sample extensions

There exist [sample extensions](./extensions) for raspiBackup which report for example memory usage, CPU temperature, disk usage and more. There exist also [user provided extensions](./extensions_userprovided). 

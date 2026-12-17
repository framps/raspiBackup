# raspiBackup Debian package and apt repository

raspiBackup is distributed as Debian package `raspibackup` in a signed apt repository
hosted on GitHub Pages:

```
https://framps.github.io/raspiBackup        <- branch gh-pages, created by release.sh publish
```

Contents of this file:

1. [Users](#1-users): install, update, pre-releases, revert, migration, apt only, files, verification, test a fix, reported versions
2. [Maintainer](#2-maintainer): releases, pre-releases, fixes, deprecated versions, test, files of `build/`

---

## 1. Users

### 1.1 Install

```
curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash
```

The script adds the repository and installs `raspibackup`. It isn't stored and isn't part of the package,
its log is written to `/tmp/raspiBackupInstall.XXXXXX.log`. Options are passed with `bash -s -- <options>`. `-d <url>` installs
from a mirror of the repository at `<url>` instead of GitHub and uses it as apt source, the key is accepted only with
the fingerprint built into the script. Then configure raspiBackup
(backup path, backup type, timer, ...) with

```
sudo raspiBackupConfig
```

`raspiBackupConfig` detects the package installation. It offers the configuration.
Users not familiar with apt can update and uninstall raspiBackup
with `sudo raspiBackupConfig -U` and `sudo raspiBackupConfig -u` (asks before, `-y` answers yes). `-i` isn't available,
the package is already installed. Every action of `raspiBackupConfig` and the apt commands
with the same result are listed in
[What raspiBackupConfig does, and the same with apt](#110-what-raspibackupconfig-does-and-the-same-with-apt).

### 1.2 Install without any question

```
curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash -s -- -y          # latest release
curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash -s -- -y -p       # most current pre-release
./raspiBackupInstall.sh -y raspibackup_1.0.deb                                                 # a local package and its .sig
```

`-y` answers all questions of the installer with yes: the installation itself, missing `curl` or
`gnupg`, and the release of a hold. An installation without apt is migrated without a question, too
(it's saved before, see [Migrate an installation without apt](#16-migrate-an-installation-without-apt)).
`raspiBackupConfig` isn't started afterwards: there is a default configuration but no backup timer
is enabled.

Questions are read from the terminal and not from stdin, which is the script itself. So
`yes | ...` doesn't work. `sudo` may still ask for a password, run the script as root then
(`... | sudo bash -s -- -y`).

`sudo raspiBackupConfig -u -y` uninstalls raspiBackup without a question. It also deletes the
configuration and own extensions.

### 1.3 The update menu

The menu `M3 Manage versions` of `raspiBackupConfig` runs `apt-get update` and offers
the apt commands described below:

| Option | apt command | Available if |
|--------|-------------|--------------|
| `P1` Update current release | `apt-get install raspibackup=<candidate>` | apt's candidate is newer: the latest release, or for an installed beta the latest beta or the release which follows it |
| `P2` Revert to previous release | `apt-get install --allow-downgrades raspibackup=<previous>` and `apt-mark hold` | a release is installed and an older one exists |
| `P3` Install or update pre-release | `apt-get install raspibackup=<most current pre-release>` | a pre-release newer than the installed version and the latest release exists. The most current one is offered, of the same version a release candidate before a beta |
| `P4` Revert from pre-release to current release | `apt-get install --allow-downgrades raspibackup=<latest stable>` | a pre-release is installed |
| `P5` Revert the migration to the installation without apt | `revertMigration.sh -y`: `apt-get remove raspibackup`, restores the saved installation | shown only after a migration |
| `P6` Install any other version | `apt-get install --allow-downgrades raspibackup=<version>`, `apt-mark hold` unless it's the latest release or a newer latest beta | another version without a severe bug exists, the menu lists them |

Every option removes a hold first. Afterwards `raspiBackupConfig` restarts with the installed version.

Without the menu:

- `sudo raspiBackupConfig -U` updates the installed release, or an installed beta to the latest
  beta or the release which follows it, like `P1`.
- `sudo raspiBackupConfig -R` reverts to the previous release and holds it, like `P2`.
- `sudo raspiBackupConfig -p` installs or updates the most current pre-release, like `P3`. Any other
  pre-release is installed with `P6` or `-V`, e.g. `sudo raspiBackupConfig -V 0.7.6-beta2`.
- `sudo raspiBackupConfig -S` reverts a pre-release to the current release, like `P4`.

If the installed version is held, the options and the menu ask the same question before they
change it. Without a terminal (e.g. cron) the options answer no. If the menu shows an item as
not available, the option ends with an error (`-U` reports that the latest version is installed).

The menu and the options update the package index of the raspiBackup repository on every call,
so a new version is offered right after it was published (GitHub Pages may deliver the old index
for a few minutes). The other repositories are only updated for an installation. `-f` is ignored.

Updates afterwards:

```
sudo apt-get update && sudo apt-get upgrade
```

To test pre-releases see [Pre-releases](#14-pre-releases).

### 1.4 Pre-releases

Pre-releases (betas and release candidates) are installed only on request. There are no alphas, a
beta is the first pre-release of a new version. An installed
pre-release is updated to newer pre-releases and finally to the release which follows them. How the suites work is described in
[Pre-releases](#25-pre-releases) of the maintainer chapter.

#### Install a pre-release

New installation, with the most current pre-release (the highest one newer than the latest release,
of the same version a release candidate before a beta):

```
curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash -s -- --prerelease
```

Existing installation:

```
sudo apt-get update
sudo apt-get install -t prerelease raspibackup
```

apt installs the highest version of the suite `prerelease`, `raspiBackupConfig -p` the most current
pre-release. If there is no pre-release in the repository, apt installs the current release instead.

Installations made before the pre-release suite existed have only `Suites: stable` in
`/etc/apt/sources.list.d/raspibackup.sources`. Change it to `Suites: stable prerelease`
or run `raspiBackupInstall.sh` again. Otherwise apt doesn't know any pre-release.

Check which version is installed and which ones are available:

```
apt-cache policy raspibackup
```

#### Upgrade a pre-release

```
sudo apt-get update && sudo apt-get upgrade
```

A tester gets every newer pre-release and finally the release, e.g.
`0.7.5~beta1 -> 0.7.5~beta2 -> 0.7.5~rc1 -> 0.7.5`. After the release apt stays on `stable` again.
To test the next pre-release install it again with `apt-get install -t prerelease raspibackup`.

#### Revert a pre-release to the current release

```
sudo apt-get update
sudo apt-get install raspibackup/stable
```

apt asks to confirm the downgrade. Afterwards `apt-get upgrade` doesn't install pre-releases any
more until one is installed again with `-t prerelease`.

The configuration `/usr/local/etc/raspiBackup.conf` isn't reverted. If the pre-release updated
it (`raspiBackupConfig` merges new options), the newer configuration is used by the release:
new options are ignored and deleted options get their built-in default. Only a changed
value of an option deleted by the beta is lost, the release uses its default then.
The configuration before the last installation is saved as `raspiBackup.conf~`.

### 1.5 Revert to a previous release

#### Available versions

Every published version stays in the repository until it is removed with
`build/release.sh remove <version>`, so any older release can be installed again.
Stable versions are listed in the suite `stable`, pre-releases in the suite `prerelease`.

```
# on a system with the repository (after sudo apt-get update)
apt list -a raspibackup                 # all versions, the installed one is marked
apt-cache madison raspibackup           # one line per version and suite

# without apt, directly from the published indices
curl -s https://framps.github.io/raspiBackup/dists/stable/main/binary-amd64/Packages | grep ^Version
curl -s https://framps.github.io/raspiBackup/dists/prerelease/main/binary-amd64/Packages   | grep ^Version
```

#### Revert

```
# 1. List the available versions
apt list -a raspibackup

# 2. Install the previous version, e.g. 0.7.4
sudo apt-get install --allow-downgrades raspibackup=0.7.4

# 3. Keep apt from upgrading again to the faulty version
sudo apt-mark hold raspibackup
```

As soon as a fixed version is available:

```
sudo apt-mark unhold raspibackup
sudo apt-get update && sudo apt-get upgrade
```

The configuration `/usr/local/etc/raspiBackup.conf` isn't changed by a downgrade.
Before every installation the previous configuration is saved as `raspiBackup.conf~` in
the same directory.

raspiBackup doesn't update itself or its configuration any more. The options `-U`, `-S`, `-V`
and `--updateConfig` only print a message pointing to `raspiBackupConfig`, which updates, downgrades
and reverts the package with apt and merges the configuration.

### 1.6 Migrate an installation without apt

raspiBackup installed with `raspiBackupInstallUI.sh` or `install.sh` doesn't get updates any more.
Any of these commands replaces it by the package:

```
curl -fsSL https://framps.github.io/raspiBackup/raspiBackupInstall.sh | bash   # reports the installation found and migrates it

sudo raspiBackupInstallUI.sh                # update the installer in the update menu, then accept the migration
sudo raspiBackupInstallUI.sh -U             # updates the installer, call it a second time to migrate
```

The migration adds the repository and installs the package. dpkg replaces `raspiBackup.sh` and
`raspiBackupInstallUI.sh` in `/usr/local/bin` by links to `raspiBackup` and `raspiBackupConfig`
because they aren't owned by any package. The table below lists what moves, what is renamed and what is added.

#### Old and new locations

| Content | Installed without apt (`raspiBackupInstallUI.sh`, `install.sh`) | Debian package `raspibackup` |
|---------|------|------|
| raspiBackup | `/usr/local/bin/raspiBackup.sh`, link `raspiBackup` to it | `/usr/local/bin/raspiBackup`, link `raspiBackup.sh` to it |
| installer, configuration | `/usr/local/bin/raspiBackupInstallUI.sh`, link `raspiBackupInstallUI` to it | `/usr/local/bin/raspiBackupConfig`, links `raspiBackupInstallUI` and `raspiBackupInstallUI.sh` to it |
| backup of the configuration on an update | `/usr/local/etc/raspiBackup.conf.bak`, written by `raspiBackup -U` when it updated the configuration. Kept after the migration, no longer written and can be deleted | `/usr/local/etc/raspiBackup.conf~`: the configuration before every installation of a version, also by `apt-get upgrade`, only the last one is kept. `/usr/local/etc/raspiBackup.conf.v<config version>`, e.g. `raspiBackup.conf.v7`: the configuration before new options of a newer template are merged, one per config version. Both may contain passwords, `apt-get purge` and `raspiBackupConfig -u` delete them |
| configuration templates | downloaded on installation, not kept | `/usr/local/share/raspibackup/raspiBackup_{en,de}.conf` |
| update notices | `/var/lib/raspiBackup/update.reminder`: last reported version and number of reports. Kept after the migration, no longer used and can be deleted | `/var/lib/raspiBackup/package.reminder` instead, new: `prerelease.reminder` for betas, `package.index` for the daily refresh of the repository index |
| sample extensions | `/usr/local/bin/raspiBackup_*.sh` | `/usr/local/share/raspibackup/extensions/`, the selected ones are linked into `/usr/local/bin` |
| backup of the code on an update | `/usr/local/bin/raspiBackup.<version>.sh`, kept after the migration, no longer needed and can be deleted | none: `raspiBackupConfig -R` or `-V <version>` (menu M3, P2 or P6) installs an older version from the repository again. apt usually keeps the downloaded package in `/var/cache/apt/archives/raspibackup_<version>_all.deb` until `apt-get clean`, a fix installed with `-F` isn't kept |
| systemd units | `/etc/systemd/system/raspiBackup.{service,timer}`, written by the installer | unchanged, written by `raspiBackupConfig`. The package only adds default copies in `/usr/local/lib/systemd/system`, the units in `/etc/systemd/system` take precedence |
| manual pages | - | `/usr/local/share/man/man1/raspiBackup.1.gz`, `raspiBackupConfig.1.gz`, `man5/raspiBackup.conf.5.gz` |
| bash completion | - | `/usr/local/share/bash-completion/completions/` |
| license, changelog | - | `/usr/local/share/doc/raspibackup/` |
| apt repository | - | `/etc/apt/sources.list.d/raspibackup.sources`, `/usr/share/keyrings/raspibackup-archive-keyring.gpg` |
| former installation | - | `/var/backups/raspiBackup-legacy/` with `revertMigration.sh`, created by the migration |
| log of the installer | `raspiBackupInstallUI.log` in the current directory | `raspiBackupConfig.log` in the current directory |

All files not listed in the table are not changed, e.g. the configuration `/usr/local/etc/raspiBackup.conf`, own extensions, the systemd units in `/etc/systemd/system`, the cron file `/etc/cron.d/raspiBackup` and the other files in `/var/lib/raspiBackup`.

The commands `raspiBackup.sh` and `raspiBackupInstallUI.sh` keep working as links, so scripts, cron
files and systemd units which call them don't have to be changed.

#### Revert the migration

Before dpkg unpacks the package, `preinst` saves the former installation in
`/var/backups/raspiBackup-legacy/files` (`raspiBackup.sh`, `raspiBackupInstallUI.sh`, extensions,
configuration, systemd units or cron file, whether the timer was enabled) together with
`revertMigration.sh`. The directory isn't deleted by `apt-get purge`. A later migration replaces it.

```
sudo /var/backups/raspiBackup-legacy/revertMigration.sh        # asks before it starts, -y doesn't ask
```

It needs neither the package nor network access:

| Step | What `revertMigration.sh` does |
|------|------|
| 1 | removes the package with `apt-get remove` (not purge) and its apt repository |
| 2 | restores `raspiBackup.sh`, `raspiBackupInstallUI.sh` and their links `raspiBackup` and `raspiBackupInstallUI` |
| 3 | restores the extensions and the configuration; the configuration of the package is kept as `raspiBackup.conf.package` |
| 4 | restores the systemd units or the cron file and enables the timer again if it was enabled |

After the revert, raspiBackup is again an installation without apt and runs the version saved before the
migration. It reports at the start of every run that it should be migrated (`RBK0367W`) only if the saved
version already contains this message. An older version only reports the new version of its properties file
(see [Installations without apt](#29-installations-without-apt)), `sudo raspiBackup -U` installs one with the
message. A migrated installation never gets this message.

Uninstall:

```
sudo apt-get remove raspibackup        # keeps the configuration, deletes the timer
sudo apt-get purge raspibackup         # also deletes configuration and its saved copies, state and logs
sudo rm /etc/apt/sources.list.d/raspibackup.sources /usr/share/keyrings/raspibackup-archive-keyring.gpg
```

`sudo raspiBackupConfig -u` deletes more files, see
[Uninstall](#uninstall-raspibackupconfig--u-or-menu-uninstall) below.

### 1.7 Files installed

| File | |
|------|-|
| `/usr/local/bin/raspiBackup`, `raspiBackup.sh` | raspiBackup, `raspiBackup.sh` is a link for former installations |
| `/usr/local/bin/raspiBackupConfig` | configuration |
| `/usr/local/bin/raspiBackupInstallUI`, `raspiBackupInstallUI.sh` | links to `raspiBackupConfig`, the former installer |
| `/usr/local/etc/raspiBackup.conf` | configuration, created on first installation from a template |
| `/usr/local/share/raspibackup/` | configuration templates |
| `/usr/local/share/raspibackup/extensions/` | sample extensions and their README |
| `/usr/local/lib/systemd/system/raspiBackup.{service,timer}` | default systemd units |
| `/etc/systemd/system/raspiBackup.{service,timer}` | units configured by `raspiBackupConfig`, take precedence |

The configuration isn't managed by dpkg (no conffile), so dpkg never replaces it and there are
no questions about it during `apt-get upgrade`. A configuration of a former installation with the
curl script is used as it is. Before every update or version change the configuration is saved as `raspiBackup.conf~`.

After every installation, update or version change, also a plain `apt-get upgrade`, `postinst`
calls `raspiBackupConfig -m`. It adds new options of the template
`/usr/local/share/raspibackup/raspiBackup_{en,de}.conf` to the configuration and comments out options
which no longer exist, but only if the template has a newer config version than the configuration.
Existing values aren't changed. The configuration before the merge is saved as
`raspiBackup.conf.v<config version>`, `apt-get purge` deletes these copies like the configuration
because they may contain passwords. A downgrade doesn't change it. If the merge fails, the package
is installed anyway and `raspiBackupConfig` offers the merge when it's started.

### 1.8 Files raspiBackup writes

Besides the backups, raspiBackup keeps information in these files.

#### State between runs: `/var/lib/raspiBackup/`

Created when it's needed first, deleted by `apt-get purge` and `raspiBackupConfig -u`.

| File | Content | Used for |
|------|---------|----------|
| `restore.reminder` | `<yyyymm> <count>`: month the reminder period started, number of reminders so far | reminder to test a restore every `RESTORE_REMINDER_INTERVAL` months (default 6), `RESTORE_REMINDER_REPEAT` times (default 3). Only if `RESTORE_REMINDER_INTERVAL` > 0 |
| `report.counter` | number of reminders left | reminder about backups with the names used before release 0.7, `OLD_REMINDER_REPEAT` times (default 5) |
| `package.reminder` | `<version> <count>`: last reported update, number of reports | an update is reported at most 3 times, every time while the installed version is deprecated (removed from the repository). A newer version restarts the count. Package only |
| `prerelease.reminder` | `<version> <count>`: last beta reported to users of a release, number of reports | a beta is reported at most 3 times. A newer beta restarts the count. Package only |
| `package.index` | only its time stamp | `apt-get update` of the raspiBackup repository at most once a day. Package only |
| `raspiBackupConfig.navigation` | empty, written by `raspiBackupConfig` | the keys of the menus are displayed on the first invocation of `raspiBackupConfig` only. The package creates the configuration on installation, so a missing configuration doesn't show the first invocation |

#### Configuration

| File | Written by |
|------|------------|
| `/usr/local/etc/raspiBackup.conf` | `postinst` from the template, `raspiBackupConfig` (menu, `-m` merge) |
| `/usr/local/etc/raspiBackup.conf~` | `postinst`, copy of the existing configuration at every installation, update or version change |
| `/usr/local/etc/raspiBackup.conf.v<config version>` | `raspiBackupConfig -m`, copy before a merge |
| `~/.raspiBackup.conf`, `./.raspiBackup.conf`, option `-f <file>` | the user. Read after the one in `/usr/local/etc` and override its options. `~` is the home of the user who called `sudo` |

raspiBackup itself only reads the configuration.

#### Log and messages of a run

raspiBackup writes the log (`.log`) and the messages (`.msg`) to `/tmp` while it runs and copies
them at the end to the log target (`DEFAULT_LOG_OUTPUT`, option `-L`). A restore uses `.logr` and `.msgr`.

| Log target | Files |
|------------|-------|
| `Backup` (default) | `<backup directory>/raspiBackup.log`, `raspiBackup.msg` |
| `Varlog` | `/var/log/raspiBackup/<hostname>.log`, `.msg`, appended. Deleted by `apt-get purge` |
| `Current` | `~/raspiBackup.log`, `~/raspiBackup.msg` of the calling user. Also used if the backup failed with target `Backup`, the backup directory was deleted or `-F` (fake) is used |
| `-L <file>` | `<file>.log`, `<file>.msg` |

#### In the backup directory

Every backup contains, besides the data, the partition layout needed for a restore:
`<hostname>-backup.sfdisk` and `.mbr`, for tar and rsync backups also the boot partition as
`.img` (dd) or `.tmg` (tar). Partition oriented backups have `.blkid`, `.parted` and `.fdisk` in
addition. In rsync backups unchanged files are hard links to the ones of the previous backup.

#### Until the next reboot: `/tmp`

| File | Content |
|------|---------|
| `/tmp/raspiBackup.vars` | after every run as root: `BACKUP_TARGETDIR`, `BACKUP_TARGETFILE`, `MSG_FILE` and `LOG_FILE` of the last run, e.g. for own scripts |
| `/tmp/raspiBackup.properties` | properties file downloaded from `master`. Installations without apt only, the package gets new and deprecated versions from the repository |
| `/tmp/raspiBackup.log`, `.msg`, `.logf`, `/tmp/<pid>.sfdisk`, `/tmp/raspiBackup_mnt*` | log, messages, mount points and partition table while raspiBackup runs, removed or moved at the end |

#### Written by raspiBackupConfig and the package

| File | Content |
|------|---------|
| `/etc/apt/sources.list.d/raspibackup.sources`, `/usr/share/keyrings/raspibackup-archive-keyring.gpg` | the apt repository and its key, `raspiBackupInstall.sh` and `raspiBackupConfig` (install, migration). Deleted by `raspiBackupConfig -u` |
| `/etc/systemd/system/raspiBackup.{service,timer}`, `/etc/cron.d/raspiBackup` | the backup timer configured with `raspiBackupConfig` |
| `/var/backups/raspiBackup-legacy/` | the installation without apt, saved by `preinst` during the migration, with `revertMigration.sh` |

### 1.9 Use apt only (experienced users)

raspiBackup can be installed, configured, updated and removed with apt and an editor,
without `raspiBackupInstall.sh` and `raspiBackupConfig`. Commands need root, e.g. `sudo -i`.

#### Add the repository

```
curl -fsSL -o /tmp/raspibackup-archive-keyring.gpg https://framps.github.io/raspiBackup/raspibackup-archive-keyring.gpg
# has to print exactly one line: 23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24
gpg --show-keys --with-colons /tmp/raspibackup-archive-keyring.gpg \
    | awk -F: '$1 == "pub" { keys++ } $1 == "fpr" && primary { print $10 } { primary = ($1 == "pub") } END { if (keys != 1) print "??? " keys " keys, do not use it" }'
install -m 644 /tmp/raspibackup-archive-keyring.gpg /usr/share/keyrings/raspibackup-archive-keyring.gpg
cat > /etc/apt/sources.list.d/raspibackup.sources <<EOF
Types: deb
URIs: https://framps.github.io/raspiBackup
Suites: stable prerelease
Components: main
Signed-By: /usr/share/keyrings/raspibackup-archive-keyring.gpg
EOF
apt update
```

Compare the fingerprint with a second source, see [How the package is verified](#111-how-the-package-is-verified).
`Signed-By` trusts the key for this repository only. Pre-releases are installed only on request,
although `prerelease` is in `Suites:`, see [Pre-releases](#14-pre-releases).

#### Install and configure

```
apt install raspibackup
```

The package creates `/usr/local/etc/raspiBackup.conf` from the German template if `LANG` starts
with `de`, otherwise from the English one. Edit it, at least `DEFAULT_BACKUPPATH`. All options
are described in `man raspiBackup.conf` and in the comments of the file. Then enable the timer
of the package, it starts a backup on Sundays at 05:00:

```
systemctl enable --now raspiBackup.timer
systemctl edit raspiBackup.timer          # other time: [Timer] OnCalendar= and OnCalendar=<new time>
```

Sample extensions are linked by hand, see [Sample extensions](#sample-extensions).

#### Update

```
apt update && apt upgrade
```

The package adds new options of the configuration template to the configuration, existing values
are kept. The previous configuration is saved as `raspiBackup.conf~` and `raspiBackup.conf.v<version>`.
When raspiBackup reports a new version at the start of a run, update it with `apt upgrade`. A held package isn't updated, release it first with `apt-mark unhold raspibackup`.

If raspiBackup reports that the installed version has a severe bug, it was removed from the
repository. Install any version the repository lists, `apt upgrade` never installs a removed one:

```
apt-cache madison raspibackup              # versions in the repository
apt install raspibackup=<version>
```

#### Pre-releases and other versions

```
apt install -t prerelease raspibackup                     # latest pre-release, apt upgrade updates it to newer pre-releases and the release
apt install raspibackup/stable                      # back from a pre-release to the current release
apt list -a raspibackup                             # all versions in the repository
apt install --allow-downgrades raspibackup=0.7.4    # an older version
apt-mark hold raspibackup                           # keep it, apt upgrade doesn't replace it any more
```

Details in [Pre-releases](#14-pre-releases) and [Revert to a previous release](#15-revert-to-a-previous-release).

#### Uninstall

```
apt purge raspibackup       # also configuration, timers, state and logs. apt remove keeps the configuration
rm -f /etc/apt/sources.list.d/raspibackup.sources /usr/share/keyrings/raspibackup-archive-keyring.gpg
```

### 1.10 What raspiBackupConfig does, and the same with apt

`raspiBackupConfig` only runs apt and a few file operations. Everything can be done manually
with the same result. Commands need root, e.g. `sudo -i`.

#### Add the repository (`-i`, menu install, migration)

Same as `raspiBackupInstall.sh`. `raspiBackupConfig` accepts the key only if it has the fingerprint
`23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24`, is valid, and keeps only this key in the keyring.

```
curl -fsSL -o /tmp/raspibackup-archive-keyring.gpg https://framps.github.io/raspiBackup/raspibackup-archive-keyring.gpg
# has to print exactly one line: 23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24
gpg --show-keys --with-colons /tmp/raspibackup-archive-keyring.gpg \
    | awk -F: '$1 == "pub" { keys++ } $1 == "fpr" && primary { print $10 } { primary = ($1 == "pub") } END { if (keys != 1) print "??? " keys " keys, do not use it" }'
install -m 644 /tmp/raspibackup-archive-keyring.gpg /usr/share/keyrings/raspibackup-archive-keyring.gpg
cat > /etc/apt/sources.list.d/raspibackup.sources <<EOF
Types: deb
URIs: https://framps.github.io/raspiBackup
Suites: stable prerelease
Components: main
Signed-By: /usr/share/keyrings/raspibackup-archive-keyring.gpg
EOF
```

An existing repository isn't changed. Only if `Suites:` misses `prerelease`, `raspiBackupConfig` adds it
before every `apt-get update` (installations made before the pre-release suite existed).

#### Install (`-i`, menu install)

```
apt-get update
apt-get install raspibackup
```

`postinst` creates `/usr/local/etc/raspiBackup.conf` from the German template if `LANG` starts with `de`,
otherwise from the English one. `raspiBackupConfig` uses the language selected in its menu instead.
To change the language of a new configuration manually:

```
install -m 600 /usr/local/share/raspibackup/raspiBackup_de.conf /usr/local/etc/raspiBackup.conf   # replaces the configuration!
```

`raspiBackupConfig` also writes the selected settings into the configuration and creates a disabled timer:
`/etc/systemd/system/raspiBackup.{service,timer}`, or `/etc/cron.d/raspiBackup` without systemd.
Without `raspiBackupConfig` the default units of the package (Sundays at 05:00) are used:

```
systemctl enable --now raspiBackup.timer
systemctl edit raspiBackup.timer          # other time: [Timer] OnCalendar= and OnCalendar=<new time>
```

#### Migrate an installation without apt (`-i`, `-U`, menu install)

Add the repository and install the package, see above. `postinst` merges the new options into
the existing configuration. Configuration, extensions and timers are kept, see
[Migrate an installation without apt](#16-migrate-an-installation-without-apt).

#### Update (`-U`, menu `P1`)

```
apt-mark unhold raspibackup               # only if held, raspiBackupConfig asks before
apt-get update
apt-get install --only-upgrade raspibackup   # or: apt-get upgrade
```

The menu `P1` installs `raspibackup=<candidate>` instead, which is the same version.
`postinst` merges the configuration. `raspiBackupConfig` runs `apt-get update` of the raspiBackup
repository only (`-o Dir::Etc::sourcelist=/etc/apt/sources.list.d/raspibackup.sources`) once per call,
for an installation of all repositories.

#### Other versions (`-R`, `-p`, `-S`, `-V`, menu `P2`-`P4`, `P6`)

See the table above, [Pre-releases](#14-pre-releases) and [Revert to a previous release](#15-revert-to-a-previous-release).
Every option removes a hold first (`apt-mark unhold raspibackup`), `-R` and `P2` set it again
(`apt-mark hold raspibackup`). `-V <version>` and `P6` install any version of the repository, e.g.
`raspiBackupConfig -V 0.7.4` or `-V 0.7.5-beta1`, and hold it unless it's the latest release or the
latest beta and newer than the release. A version which isn't in the repository, e.g. one removed because of a severe bug, is refused.

#### Tester fix (`-F m_972`)

See [Fix of a branch for one tester](#26-fix-of-a-branch-for-one-tester). The repository URL is the
one in `/etc/apt/sources.list.d/raspibackup.sources`.

```
url=https://framps.github.io/raspiBackup/fixes/m_972
fix="$(curl -fsSL "$url/latest")"                 # file name of the newest try
curl -fsSLO "$url/$fix" && curl -fsSLO "$url/$fix.sig"
gpgv --keyring /usr/share/keyrings/raspibackup-archive-keyring.gpg "$fix.sig" "$fix"
sudo apt-mark unhold raspibackup
sudo apt-get install -y --allow-downgrades "./$fix"
sudo apt-mark hold raspibackup
```

With a tester fix installed, `-U` and `P1` install the newest release (`apt-get install raspibackup=<version>`),
not the candidate of apt, which can be a beta.

#### Sample extensions

`raspiBackupConfig` doesn't install them. Link the ones needed and enable them in the configuration:

```
ln -s /usr/local/share/raspibackup/extensions/raspiBackup_{mem,temp,disk}_{pre,post}.sh /usr/local/bin/
# /usr/local/etc/raspiBackup.conf: DEFAULT_EXTENSIONS="mem temp disk"
```

`apt-get remove` and `purge` delete these links.

#### Uninstall (`raspiBackupConfig -u` or menu uninstall)

`apt-get purge` deletes the package, the timers in `/etc/systemd/system` and `/etc/cron.d`, the links
to the sample extensions, `/usr/local/etc/raspiBackup.conf`, `raspiBackup.conf~` and `raspiBackup.conf.v*`,
`/var/lib/raspiBackup` and `/var/log/raspiBackup`. `raspiBackupConfig -u` and the menu uninstall
additionally delete the files below. Before they start, they list the ones which exist, except the
configuration, and ask. Without a terminal `-u` answers no and deletes nothing, `-y` answers yes,
e.g. in scripts:

```
apt-get purge raspibackup
rm -f /etc/apt/sources.list.d/raspibackup.sources /usr/share/keyrings/raspibackup-archive-keyring.gpg
# in addition by raspiBackupConfig -u:
rm -f /usr/local/bin/raspiBackup_*.sh     # all extensions, also your own ones!
rm -f /usr/local/etc/raspiBackup*         # e.g. raspiBackup.conf.package, .iservices, .eservices
rm -f /usr/local/bin/raspiBackup*.*       # versions saved by former updates, e.g. raspiBackup.0.7.3.sh
rm -f /tmp/raspiBackup*
```

Neither deletes `/var/backups/raspiBackup-legacy`, the backup of a migrated installation.

### 1.11 How the package is verified

```
key published apart from GitHub  (https://linux-tips-and-tricks.de/gpg/, keys.openpgp.org)
  └─ verifies raspiBackupInstall.sh.asc -> raspiBackupInstall.sh  (before running it, see below)
fingerprint built into raspiBackupInstall.sh  (REPO_OWNER_GPG_FINGERPRINT)
  └─ accepts only that key from repo/raspibackup-archive-keyring.gpg
     -> /usr/share/keyrings/raspibackup-archive-keyring.gpg
     -> /etc/apt/sources.list.d/raspibackup.sources  (Signed-By: that keyring only)
        └─ apt verifies the signature of dists/stable/InRelease
           └─ SHA256 of Packages
              └─ SHA256 of raspibackup_<version>_all.deb
```

A modified package, index or key on GitHub is rejected by apt, on the first installation
and on every later `apt-get upgrade`. The only thing users have to trust is the fingerprint
in the installation script. Whoever can change the script can change it too, so the script is
signed as well (`raspiBackupInstall.sh.asc`) and can be verified before it runs, see below:

```
23A2 E977 F377 FC31 CE44  DC9C 4B9E 02DB ACA4 DD24
```

`raspiBackupInstall.sh <file.deb>` installs a downloaded package without the repository.
It verifies `<file.deb>.sig` against the same built-in fingerprint.

#### Verify it yourself (experienced users)

All checks compare against the fingerprint `23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24`.
Take it from at least two places, e.g. this page and the website, and don't continue if they differ.
Don't trust the green *Verified* badge on GitHub: it is shown for any key added to the
GitHub account and for commits made in the web interface (signed by GitHub's key).

1. Get the key independent of GitHub, from the website of framp or from keys.openpgp.org,
   and check its fingerprint:

   ```
   curl -fsSL https://linux-tips-and-tricks.de/gpg/raspibackup-archive-keyring.gpg -o raspibackup.gpg
   gpg --show-keys raspibackup.gpg       # has to show the fingerprint above
   ```

   or `gpg --keyserver hkps://keys.openpgp.org --recv-keys 23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24`
   and `gpg --export 23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24 > raspibackup.gpg`.

2. Verify the installation script before running it. The signature has to be good and made with
   the fingerprint above, otherwise don't run the script:

   ```
   curl -fsSLO https://framps.github.io/raspiBackup/raspiBackupInstall.sh
   curl -fsSLO https://framps.github.io/raspiBackup/raspiBackupInstall.sh.asc
   gpgv --keyring ./raspibackup.gpg raspiBackupInstall.sh.asc raspiBackupInstall.sh
   # gpgv: using RSA key 23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24
   # gpgv: Good signature from "framps (GITHUB-KEY) <...>"
   bash raspiBackupInstall.sh            # the same options as with curl | bash
   ```

   The script is also published with a signed commit on the branch `gh-pages`: `git log -1
   --format='%G? %GF'` of a clone has to show `G` or `U` with the fingerprint above.

3. Verify the repository index. apt does this on every `apt update`, manually:

   ```
   curl -fsSLO https://framps.github.io/raspiBackup/dists/stable/InRelease
   gpgv --keyring ./raspibackup.gpg InRelease
   # Good signature from "framps ..."  using RSA key 23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24
   ```

4. Verify the package. Its SHA256 has to be listed in `Packages`, whose SHA256 is listed in
   the signed `InRelease`:

   ```
   arch=$(dpkg --print-architecture)
   curl -fsSLO https://framps.github.io/raspiBackup/dists/stable/main/binary-$arch/Packages
   sed -n '/^SHA256:/,/^[A-Z]/p' InRelease | grep "main/binary-$arch/Packages$"
   sha256sum Packages                     # has to be the same SHA256 as the line above

   apt-get download raspibackup
   deb=$(ls raspibackup_*.deb)
   awk -v RS= -v f="/$deb" 'index($0, f "\n")' Packages | grep '^SHA256:'
   sha256sum "$deb"                       # has to be the same SHA256 as the line above
   ```

   `apt-get download` needs the repository added already. Without it download the `.deb`
   listed under `Filename:` in `Packages` from `https://framps.github.io/raspiBackup/`.
   For a pre-release use `prerelease` instead of `stable`.

### 1.12 Test a fix (tester fix)

If you reported an issue, the developer may ask you to test its fix before it's released. This
version is called a tester fix. It's built on a fix branch, e.g. `m_972` for issue #972, and published only for you: apt never offers
it and raspiBackup never reports it. The developer tells you the name of the branch.

| Step | Command | Menu of `sudo raspiBackupConfig` |
|------|---------|------|
| install the tester fix, also every newer try | `sudo raspiBackupConfig -F m_972` | - |
| the tester fix doesn't work: back to the release | `sudo raspiBackupConfig -R` | M3, P2 |
| the tester fix is released: update to the release with the tester fix | `sudo raspiBackupConfig -U` | M3, P1 |

#### Install the tester fix

```
sudo raspiBackupConfig -F m_972
```

`-F` downloads the newest try of the tester fix, checks that it's signed with the key of the repository,
installs it and keeps it at this version (apt hold): neither `apt-get upgrade` nor a new release
replaces it. The configuration is kept, new options are added.

- The developer published a new try: run the same command again, it installs the newest try.
  If there is none, it reports `RBI0062I: Fix ... is already installed`.
- The tester fix is based on an older release than the one installed, e.g. on 0.7.5 while 5.8 is
  installed: `-F` asks before it installs the older version (`RBI0061W`).

Check what's installed:

```
dpkg-query -W raspibackup      # package version, e.g. raspibackup 0.7.5-m1+m972.1: try 1 of the tester fix of branch m_972
raspiBackup --version          # version of the code, e.g. 0.7.5-m_972
```

#### The tester fix doesn't work: back to the release

```
sudo raspiBackupConfig -R      # or menu M3, P2
```

`-R` installs the release the tester fix is based on, e.g. `0.7.5-m1` for `0.7.5-m1+m972.1`, and keeps it
at this version. It asks before, because the tester fix is held (`RBI0051W`), answer with yes. Tell the
developer what doesn't work. A newer try is installed with `-F m_972` again.

If you had a newer release before the tester fix, e.g. 5.8 and a tester fix based on 0.7.5, `-R` installs 0.7.5.
`-U` (menu M3, P1) installs the newest release again.

#### The tester fix is released: update

When the tester fix is released, raspiBackup reports the new release at the start of every run, like every
release. The developer tells you which version contains the tester fix.

```
sudo raspiBackupConfig -U      # or menu M3, P1
```

`-U` installs the newest release and removes the hold, so you get all updates again. It asks
before, because the tester fix is held (`RBI0060W`), answer with yes. It never installs a pre-release.

Don't update with `-U` before the tester fix is released: the newest release doesn't contain the tester fix yet,
e.g. an unrelated hotfix, and replaces it. Install the tester fix again with `-F m_972` then.

### 1.13 When raspiBackup reports a new version

At the start of every run raspiBackup checks the apt repository for newer versions. It refreshes the
index of the raspiBackup repository only, at most once a day. Without network access it uses the
index of the last refresh.

| Installed | Available in the repository | Reported | Message |
|-----------|-----------------------------|----------|---------|
| raspiBackup without apt, a version with `RBK0367W`, also after the migration was reverted (`-M`) | - | yes, every run | `RBK0367W` migrate to the package |
| raspiBackup without apt, an older version, also the one restored by `-M` | newer version in its properties file | yes, at most 3 times | `RBK0080I`, `sudo raspiBackup -U` installs the version with `RBK0367W` |
| release or hotfix | newer release or hotfix | yes, at most 3 times per new version, a newer one starts again | `RBK0080I`, update with `-U` or M3 P1 |
| release or hotfix | minor fix of the installed version, e.g. `0.7.5` -> `0.7.5-1` | no, `apt-get upgrade` installs it | - |
| release or hotfix | beta newer than the latest release | yes, at most 3 times per beta, a newer one starts again | `RBK0168I`, install with `-p` or M3 P3 |
| release or hotfix | release candidate | no | - |
| held version (`-R`, `-V`, M3 P2, P6) | newer release or hotfix | yes, at most 3 times | `RBK0366I`, `apt-get upgrade` doesn't install it, `-U` or M3 P1 does |
| tester fix (`-F`) | newer release or hotfix than the tester fix | yes, at most 3 times | `RBK0366I`, the tester fix is held |
| tester fix (`-F`) | the release the tester fix is based on, another try of the tester fix | no | - |
| pre-release (beta, rc) | newer release | yes, every run until it's installed, also if the pre-release was removed from the repository | `RBK0080I` |
| beta or rc | newer beta or rc, no newer release | yes, if it's the newest pre-release, at most 3 times | `RBK0080I` |
| pre-release | pre-release which isn't the newest one | no, `apt-get upgrade` installs the newest one | - |
| deprecated version (removed from the repository) | newer version | yes, every run, not only 3 times | `RBK0135W` 3 times, then `RBK0080I` or `RBK0366I`, raspiBackup stops (`RBK0369E`, `RBK0370I`, rc 149) |
| deprecated version | no newer version without the bug | the revert, every run | `RBK0135W` 3 times, then `RBK0368I`, revert with `-R` (M3 P2), from a pre-release with `-S` (M3 P4), raspiBackup stops (`RBK0369E`, `RBK0370I`, rc 149) |
| any | version removed from the repository | never, apt doesn't know it any more | - |
| beta or rc removed from the repository | newer release | the release, every run; the pre-release isn't deprecated, it's outdated | `RBK0080I` |
| any | tester fix | never, tester fixes are in no suite | - |
| development version or regression test without the package | - | no | - |

The counters of the 3 reports are kept in `/var/lib/raspiBackup`: `package.reminder` for updates,
`prerelease.reminder` for betas offered to users of a release, so both can be reported in the same run. `RBK0080I` means
`apt-get upgrade` installs the new version too. `RBK0366I` means it doesn't, because the package is
held or because apt's candidate is another version.

---

## 2. Maintainer

### 2.1 One time preparation

```
# tools used by the build
sudo apt-get install git gnupg dpkg-dev apt-utils lintian gettext-base

# check the GPG key used for signing is available (secret key required)
gpg --list-secret-keys 23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24
```

`settings.conf` is committed with the settings of the maintainer. `build/release.sh package` creates a template if it's missing.
Check these settings:

| Setting         | Meaning                                                              |
|-----------------|----------------------------------------------------------------------|
| `BRANCH_TO_DEB` | branch the package is built from, empty = current branch             |
| `GPG_KEYID`     | full fingerprint of the signing key                                  |
| `GPG_KEY_UID`   | regex, only matching user IDs of the key are published (e.g. `GITHUB-KEY`), empty = all |
| `REPO_SUITE`    | `stable`, has to match `REPO_SUITE` in `raspiBackupInstall.sh`       |
| `REPO_PRE_RELEASE_SUITE` | `prerelease`, has to match `REPO_PRE_RELEASE_SUITE` in `raspiBackupInstall.sh`  |
| `VERSION_RASPIBACKUP` | version inserted into `raspiBackup` and used for the package, empty = `VERSION` of `raspiBackup.sh` |
| `DEB_REVISION` | Debian revision appended to the package version for a minor fix, e.g. `1` -> `0.7.5-1`, empty = none |
| `FIXES` | fix branches in the package, e.g. `m_972 m_965`, empty = branches `m_<issue>` merged since the last tag, see [Fix branches in the package](#24-fix-branches-in-the-package) |

GitHub Pages is already enabled (repository settings -> Pages -> Deploy from a branch ->
`gh-pages`, `/ (root)`). Nothing else has to be done on GitHub.

### 2.2 Every release

```
# 1. Set a new, higher version in raspiBackup.sh, e.g. VERSION="0.7.5"
#    (or VERSION_RASPIBACKUP="0.7.5" in settings.conf)
#    and commit and push it. Only committed changes are packaged!
git commit -am "Release 0.7.5"
git push

# 2. Build, sign and add the package to the local repository build/repo
build/release.sh package --dry-run     # optional: check version, suite and fix branches first
build/release.sh package

# 3. Publish the repository on GitHub Pages (branch gh-pages).
#    raspiBackupInstall.sh is published from the committed code of BRANCH_TO_DEB too
build/release.sh publish --dry-run     # optional: check what is published first
build/release.sh publish

# 4. Check after one or two minutes that the new version is online
curl -fsS https://framps.github.io/raspiBackup/dists/stable/main/binary-armhf/Packages | grep -E '^(Version|Fixes):'

# 5. Check that everything published is signed with your key and unchanged
build/release.sh verify
```

`release.sh` is the one script for all build activities. It can be called from any directory, e.g.
from the top directory of the repository as above, it changes into `build/` itself.
`build/release.sh -h` lists its commands, `build/release.sh <command> -h` explains a command.
The commands run the scripts in `build/scripts/`: `package` runs `makePackage.sh`, `publish`,
`remove` and `list` run `publishRepo.sh`, `verify` runs `verifyPublished.sh`.

`gpg` asks for the passphrase of the signing key during steps 2 and 3.

`release.sh release` runs steps 2 and 3 in one go, the publish only if the build succeeded. Its
options are passed on (`--dry-run` to both, `--no-check` and `--fix <try>` to the build,
`--no-push` to the publish):

```
build/release.sh release --dry-run
build/release.sh release
build/release.sh release -n       # while testing: DEB_REVISION + 1 first, e.g. 1.0-2 -> 1.0-3
build/release.sh list             # list the published versions, nothing is changed
```

apt installs only a new version, so a rebuild of the same version isn't installed on a test system.
`-n` increases `DEB_REVISION` in `settings.conf` before building, then `sudo raspiBackupConfig -U`
installs the rebuild. Empty `DEB_REVISION` again for the next release.

The build (`makePackage.sh`) refuses to build a version which is already published on the Pages branch, also
in a dry run: systems which installed it would never get the rebuild. A version only in the local
`repo/` wasn't published yet and can be built again, `--no-repo` builds any version.

#### Check before building and publishing

`release`, `package`, `publish` and `remove` have a `--dry-run` which changes nothing. It doesn't sign (no passphrase), doesn't
touch `build/deb/` and `build/repo/` and doesn't commit or push. Only `logs/makePackage.log` is rewritten.

| Command | Shows | Warns if |
|---------|-------|----------|
| `build/release.sh package --dry-run [--no-repo] [<version>]`, `build/release.sh package --dry-run --fix <try>` | branch and commit, package version, versions of raspiBackup and raspiBackupConfig, fix branches (`Fixes`), last tag, target suite or for `--fix` the fix directory | the version is a build of a fix branch (`-m_972`) which would go into a suite, the version is already in `build/repo/`, or it's lower than the highest version of its suite in `build/repo/` (apt wouldn't install it as update) |
| `build/release.sh publish --dry-run`, `build/release.sh remove --dry-run [<version>] [--pattern <pattern>] [--fix-branch <branch>]` | versions which would be published, marked `(new)`, removed versions, fixes for testers per branch, removed fixes, the commit `raspiBackupInstall.sh` is published from | the local `raspiBackupInstall.sh` differs from the committed one, `BRANCH_TO_DEB` has no `raspiBackupInstall.sh` |

`build/release.sh publish --no-push` is no dry run: it signs and updates `build/repo/` and creates the
commit locally, only pushing is skipped.

`release.sh package --dry-run` only knows the versions in the local `build/repo/`. The published ones are
shown by `build/release.sh publish --dry-run` or `build/release.sh list`.

A fix branch build like `5.8.1-m-972` is dangerous in suite `stable`: apt reads it as release
`5.8.1-m` plus revision `972`, so it sorts above every hotfix `5.8.1-m1`, `5.8.1-m2`, ... Users who
installed it never get a hotfix of `5.8.1`. So `makePackage.sh` and `buildRepo.sh` refuse to add it to a
suite. Build a fix for the tester with `--fix <try>`, see [Fix of a branch for one tester](#26-fix-of-a-branch-for-one-tester).

Notes:

- **Always use a new, higher version number.** apt only installs a package with a higher
  version than the installed one. A rebuild with the same version won't reach users.
- Version numbers are compared by `dpkg --compare-versions`, see `compareVersions.sh`:
  `0.7.5~beta1 < 0.7.5~rc1 < 0.7.5 < 0.7.5-m1 < 0.7.6`.
  An underscore in `VERSION` (e.g. `0.7.4-m_972`) is converted to `-` (`0.7.4-m-972`).
- raspiBackup and raspiBackupConfig have one version, the version of the package. `makePackage.sh`
  inserts `VERSION` of `raspiBackup.sh`, or `VERSION_RASPIBACKUP` of `settings.conf`, into both
  packaged scripts, the committed sources stay unchanged. The configuration has its own version
  (`VERSION_CONF` of the templates), it only changes with new or removed options.
- raspiBackup detects new releases, hotfixes and betas in the repository itself (once a day
  `apt-get update` of the raspiBackup repository only) and reports them at the start of every run.
  Users of a release get new releases and betas reported, no release candidates.
  Users of a pre-release get a new release reported first, on every run until it's installed. If
  there is none, newer betas and release candidates. A pre-release is only reported if it's
  the newest one. `P3` of `raspiBackupConfig` offers the most current pre-release newer than the
  installed version and the latest release, like `-p` and `raspiBackupInstall.sh --prerelease`,
  `P6` and `-V` any version.
  A version with a severe bug is removed from the repository, its users get a warning, see
  [Deprecate a version](#27-deprecate-a-version). A package installation doesn't download
  `raspiBackup.properties` any more, only installations without apt still read it.
- All published versions stay in the repository (unless removed with `--remove`, see [Revert a faulty release](#28-revert-a-faulty-release)),
  so users can always go back.
  `publishRepo.sh` copies packages published earlier but missing locally back into `repo/`,
  so you can publish from any system.
- Neither `build/deb/` nor `build/repo/` are committed to `master`. The packages exist on
  `gh-pages` only.

### 2.3 Version numbers

| Purpose                           | `VERSION`         | Debian version     | Where                                   |
|-----------------------------------|-------------------|--------------------|-----------------------------------------|
| beta, release candidate           | `0.7.6-beta1`     | `0.7.6~beta1`      | suite `prerelease`, installed only on request |
| release                           | `0.7.5`           | `0.7.5`            | suite `stable`                          |
| minor fix, not reported          | `0.7.5`           | `0.7.5-1`          | suite `stable`, `DEB_REVISION="1"`      |
| hotfix for all users              | `0.7.5-m1`        | `0.7.5-m1`         | suite `stable`                          |
| fix of a branch for one tester    | `0.7.5-m_972`     | `0.7.5-m1+m972.1`  | in no suite, `repo/fixes/m_972`, see [below](#26-fix-of-a-branch-for-one-tester) |

They sort in this order, so every version is replaced by the next public one:

```
0.7.5 < 0.7.5-1 < 0.7.5-2 < 0.7.5-m1 < 0.7.5-m1+m972.1 < 0.7.5-m1+m972.2 < 0.7.5-m2 < 0.7.6~beta1 < 0.7.6
```

- A minor fix (small code fix, packaging, maintainer scripts, ...) keeps `VERSION` of raspiBackup
  and sets `DEB_REVISION` in `settings.conf`: `"1"` for the first rebuild, `"2"` for the next one,
  and so on. `makePackage.sh` inserts it into the scripts as well, so `raspiBackup --version` and
  `raspiBackupConfig` show the version of the package, e.g. `0.7.5-1`. Empty it again for the next release. New installations get the fix, existing
  installations get it with `apt upgrade`, but raspiBackup doesn't tell users of the same version
  about it (`0.7.5` -> `0.7.5-1`). Users of an older version are told about the latest one
  (`0.7.4` -> `0.7.5-1`). If the version before the minor fix has a severe bug, remove it from
  the repository (see [Deprecate a version](#27-deprecate-a-version)): `release.sh remove 0.7.5`
  reports `0.7.5-1` to the users of `0.7.5` at every run, together with the warning.

- Use `~` only for versions which have to sort **before** the version in front of it:
  pre-releases (`~beta`, `~rc`).
  A `~` sorts before everything, even before the end of the version.
- Behind the `~` the text is compared alphabetically. That's why `beta < rc` works,
  but `0.7.6~m972` would sort between `0.7.6~beta1` and `0.7.6~rc1`. Use only `beta`
  and `rc` for pre-releases. There are no alphas, a beta is the first pre-release.
- `buildRepo.sh` puts every version containing `~` into the suite `prerelease`.
- Never use `~` for a fix of a published release: `0.7.5~1` sorts before `0.7.5`, so users of
  `0.7.5` never get it (only as a downgrade), and it lands in suite `prerelease`. A fix of `0.7.5` is
  `0.7.5-1` (not reported) or `0.7.5-m1` (reported).
- Rule of thumb: should the version replace something already published? Then no `~`.
  Should it be replaced by something not published yet? Then `~`.

| You want                              | Version            | Reported to users of `0.7.5` | Installed by                                      |
|---------------------------------------|--------------------|------------------------------|---------------------------------------------------|
| fix of `0.7.5`, silent                | `0.7.5-1`          | no                           | `apt upgrade`, `raspiBackupConfig -U`, new installation |
| fix of `0.7.5` for everybody, announced | `0.7.5-m1`       | yes                          | `apt upgrade`, `raspiBackupConfig -U`, new installation |
| next release                          | `0.7.6`            | yes                          | `apt upgrade`, `raspiBackupConfig -U`, new installation |
| test version before `0.7.6`           | `0.7.6~beta1`      | as beta available            | `raspiBackupConfig -p`, `apt-get install -t prerelease`, `raspiBackupInstall.sh --prerelease` |
| fix of a branch, tested by one user   | `0.7.5-m1+m972.1`  | no, never offered to others  | the tester with `raspiBackupConfig -F m_972`      |

### 2.4 Fix branches in the package

Which fix branch went into which version is recorded automatically, nothing has to be
documented by hand. The branch number is the issue number: `m_972` fixes issue #972.

`makePackage.sh` writes two own fields into the package:

| Field | Content |
|-------|---------|
| `Fixes` | fix branches in the package, e.g. `m_972 m_965`. `makePackage.sh` takes the branches `m_<issue>` merged since the last tag (`Merge branch 'm_972'`, `Merge pull request #.. from ../m_972`). Set `FIXES` in `settings.conf` if that's wrong or incomplete, e.g. for a squash merge |
| `Git-Commit` | commit the package was built from |

Every version in the repository shows them, on GitHub (`dists/stable/main/binary-armhf/Packages` on branch `gh-pages`)
and on every system with the repository:

```
apt-cache show raspibackup | grep -E '^(Version|Fixes):'
```

Git tags and GitHub releases aren't created by the scripts, they are created manually. The last tag
is the start for `Fixes` and the changelog of the next package.

### 2.5 Pre-releases

#### How it works

The repository has two suites. Both share the packages in `pool/`:

| Suite    | Contains                                    | Installed by apt                          |
|----------|---------------------------------------------|-------------------------------------------|
| `stable` | releases and hotfixes, e.g. `0.7.4`, `0.7.4-m972` | always, the default                 |
| `prerelease` | all versions containing `~`, e.g. `0.7.5~beta1`, `0.7.5~rc1` | only on request          |

`buildRepo.sh` sorts the packages into the suites by their version. The `Release` file of
`prerelease` is marked `NotAutomatic: yes` and `ButAutomaticUpgrades: yes`. So apt

- never installs a pre-release by itself, not even with `apt-get upgrade`,
- installs a pre-release only with `apt-get install -t prerelease raspibackup`,
- keeps an installed pre-release updated to newer pre-releases and finally to the release.

`makePackage.sh` converts the suffixes `-beta` and `-rc` of `VERSION` in `raspiBackup.sh`
to `~beta` and `~rc`, e.g. `0.7.5-beta1` to `0.7.5~beta1`. A `~` sorts before
everything, even before the end of the version:

```
0.7.4 < 0.7.4-m972 < 0.7.5~beta1 < 0.7.5~beta2 < 0.7.5~rc1 < 0.7.5 < 0.7.5-m1
```

Without `~` a beta `0.7.5-beta1` would be newer than the release `0.7.5` and the release
would never be installed on systems running the beta.

#### Publish a pre-release

```
# 1. Set the pre-release version in raspiBackup.sh and commit it. Only committed changes are packaged!
#    VERSION="0.7.5-beta1"
git commit -am "Beta 0.7.5-beta1"
git push

# 2. Build, sign and add the package to the local repository. It goes into the suite prerelease.
build/release.sh package

# 3. Publish the repository on GitHub Pages
build/release.sh publish

# 4. Check after one or two minutes that the pre-release is online
curl -fsS https://framps.github.io/raspiBackup/dists/prerelease/main/binary-armhf/Packages | grep ^Version
```

Next steps:

| Step                         | `VERSION` in raspiBackup.sh | Result for beta testers on their next `apt-get upgrade` |
|------------------------------|-----------------------------|---------------------------------------------------------|
| fix bugs in the beta         | `0.7.5-beta2`, `0.7.5-beta3`, ... | get the new beta                                  |
| release candidate (optional) | `0.7.5-rc1`                 | get the release candidate                               |
| final release, see [Every release](#22-every-release) | `0.7.5`                     | get the release and are back on `stable`                |

Notes:

- **Every beta build needs a new, higher version** (`beta1`, `beta2`, ...). A rebuild with
  the same version won't reach beta testers.
- Nothing has to be removed from `prerelease` after the release. Old betas stay in the repository
  but are never installed again, because the release is newer.
- To give up a beta, publish the release or a new beta which contains the good code.
  Beta testers can also revert themselves, see below.

### 2.6 Fix of a branch for one tester

A fix is developed on a fix branch `m_<issue>`, e.g. `m_972` for issue #972, with
`VERSION="0.7.5-m_972"` in `raspiBackup.sh`. Before it's merged, the user who reported the issue
tests it. Nobody else gets it or is told about it until it's released.

Every package in a suite reaches all users of that suite. So the fix isn't added to a suite, but
published next to the repository in `fixes/m_972/` on `gh-pages`. apt never sees it, raspiBackup
never reports it. Only who knows the branch can install it, and only signed with the key of the
repository. `makePackage.sh` and `buildRepo.sh` refuse to add a build of a fix branch to a suite.

**Version.** `makePackage.sh --fix <try>` takes the release named in `VERSION` (`0.7.5` of
`0.7.5-m_972`), uses its newest published version as base, which may be a minor fix or hotfix, and appends
`+m<issue>.<try>`, with `-0` if the base has no Debian revision:

| Newest published version of 0.7.5 | Try 1             | Try 2             |
|-----------------------------------|-------------------|-------------------|
| `0.7.5`                           | `0.7.5-0+m972.1`  | `0.7.5-0+m972.2`  |
| `0.7.5-1`                         | `0.7.5-1+m972.1`  | `0.7.5-1+m972.2`  |
| `0.7.5-m1`                        | `0.7.5-m1+m972.1` | `0.7.5-m1+m972.2` |

Every try is above its base and the previous try, and below **every** later public version:
a minor fix, any hotfix (`0.7.5-m2`, `0.7.5-m10`), a beta or the next release. So it doesn't
matter in which order fixes of different branches are released. Without the `-0`,
`0.7.5+m972.1` would sort above the hotfix `0.7.5-m1`.

So a fix can be built for any published release, also an older one: with `VERSION="0.7.5-m_972"` the
fix is based on 0.7.5 even if 5.8 is the newest release. For a tester on 5.8 the fix is a downgrade,
`raspiBackupConfig -F` asks before it installs it. `makePackage.sh` fails if the release isn't published
and lists the published releases.

**Maintainer**

```
# 1. On the fix branch: VERSION="0.7.5-m_972" in raspiBackup.sh, the fix committed
git switch m_972
build/release.sh package --dry-run --fix 1  # shows the version of the fix
build/release.sh package --fix 1            # -> repo/fixes/m_972/raspibackup_0.7.5-m1+m972.1_all.deb and .sig
build/release.sh publish                    # publishes fixes/m_972 on gh-pages

# 2. Tell the tester: sudo raspiBackupConfig -F m_972, see 1.12 Test a fix of a branch

# 3. The fix isn't sufficient: next try, every try needs a new, higher number
build/release.sh release --fix 2            # build and publish in one go

# 4. The fix works: merge it and release it as hotfix or with the next release
git switch master && git merge m_972        # VERSION="0.7.5-m2" or "0.7.6"
build/release.sh release                    # Fixes: m_972

# 5. Tell the tester: sudo raspiBackupConfig -U
#    After the tester updated, remove the fix
build/release.sh remove --fix-branch m_972
```

`build/release.sh list` and `build/release.sh publish --dry-run` show the published fixes per branch. The build with `--fix`
notes if the fix is based on an older release than the newest one. The branch should contain the code of
the release in `VERSION`, the fix replaces it for the tester.

**Tester**

The steps of the tester are described in [Test a fix (tester fix)](#112-test-a-fix-tester-fix).
How it works:

`-F` downloads the newest try, checks its signature against the key apt trusts for the
repository, installs it and holds the package. Nothing replaces it then: neither
`apt-get upgrade`, nor a hotfix of another branch, nor a beta. raspiBackup still reports new
releases at the start of every run, also the release with the fix, and refers to `raspiBackupConfig -U`.
`-U` installs the newest release then and releases the hold. It never installs a beta, although
apt's candidate can be a beta: a package installed from a file has the same apt priority as
the pre-release suite. `-R` installs the release the fix is based on and holds it, `-F` installs the fix
again. Like before with the fixed `raspiBackup.sh`: if the tester updates with `-U` to an
unrelated hotfix before the fix is released, the fix is gone. Tell the tester which version
contains the fix.

Useful commands:

```
build/release.sh --help                     # commands: release, package, publish, remove, list, verify
build/release.sh package --help             # options: --dry-run, --fix <try>, --no-check (no lintian), --no-repo
build/release.sh remove --help              # <version>, --pattern <pattern>, --fix-branch <branch>, --dry-run, --no-push
build/scripts/buildRepo.sh                  # re-create and re-sign the repository index only
git fetch origin gh-pages && git ls-tree -r --name-only FETCH_HEAD pool   # published versions
```

### 2.7 Deprecate a version

A published version with a severe bug is removed from the repository. Publish the fixed version
first, then remove the faulty one:

```
build/release.sh remove --dry-run 0.7.5     # check, --pattern removes several versions
build/release.sh remove 0.7.5
```

- The removal is exact: `release.sh remove 0.7.5` removes neither `0.7.5-1` nor `0.7.5-m1`. Remove every
  faulty version: `release.sh remove 0.7.5 --pattern '0.7.5-*'` also removes its minor fixes and
  hotfixes, but not `0.7.50`. Check it with `--dry-run`.
- apt never installs a removed version again, `apt upgrade` installs the newest version of the
  repository. `raspiBackupConfig` doesn't offer it (menu `P1`-`P6`, `-U`, `-R`, `-p`, `-S`, `-V`).
- raspiBackup reports the installed version as deprecated if the package index doesn't list it any
  more: at the start of every run (RBK0135W, three times). Then it **stops** before any backup or
  restore (RBK0369E, rc 149). RBK0370I tells the user that backup and restore are disabled, points
  to the release pages (`VERSION_PAGE`) and to `DEFAULT_SKIP_DEPRECATED` in the configuration to
  enable them. raspiBackup sends the eMail even with `MAIL_ON_ERROR_ONLY`. Telegram, Pushover
  and Slack get 💀 in their notification if they are configured to send messages.
  `SKIP_DEPRECATED` in the configuration of raspiBackup suppresses the warning for a version and
  lets raspiBackup run with it, e.g. if the bug doesn't affect a user.
- raspiBackup also tells users of a deprecated version how to get rid of it. If there is a newer
  version, it reports it after every run, not only three times like other updates. Otherwise it
  offers to revert (RBK0368I) to the version `raspiBackupConfig` installs: the previous release
  with `-R` (menu `P2`), for a pre-release the release with `-S` (menu `P4`). Without such a
  version raspiBackup stops anyway, only `SKIP_DEPRECATED` lets it run.
- raspiBackup reads the local package index, which `apt-daily` and raspiBackup itself (once a day)
  update. A removal reaches the users within a day, if they run raspiBackup.
- So remove only versions with a severe bug, never good versions to clean up: every user of a removed
  version has no backups until they update or revert. Exceptions, never
  deprecated:
  - a pre-release older than a release: its users get the release reported at every run anyway, so
    old betas and rcs can be removed after the release,
  - a fix of a branch for one tester (`-F`), it's in no suite,
  - any version if the package index lists no version at all, e.g. it was never updated.
- Only versions with this check report a removed version, i.e. all package versions. Installations
  without apt still read `DEPRECATED` of `raspiBackup.properties`, see
  [Installations without apt](#29-installations-without-apt).

### 2.8 Revert a faulty release

Users with the faulty version only get rid of it with a new, **higher** version:

- fix the bug and publish it as hotfix, e.g. `0.7.5-m1` (see [Every release](#22-every-release)), or
- if the fix takes longer, build the code of the last good version with a higher version
  number, e.g. the code of `0.7.4` as `0.7.5-m1`, and publish it. Users get the good code
  back with their next `apt-get upgrade`.

Deleting the faulty package from the repository doesn't replace it on their systems, apt never
downgrades installed packages by itself. It stops new installations and upgrades to that version,
and raspiBackup stops for its users at every run (see [Deprecate a version](#27-deprecate-a-version)):

```
build/release.sh remove 0.7.5                # or 0.7.5-beta1, several versions can be given
```

Several versions at once with a pattern like for file names in the shell: `*` any text, `?` one
character, `[0-9]` one of the characters, the dot is literal. It has to match the whole Debian
version as listed by `release.sh list`, so check it with `--dry-run` first. Removing all versions is refused:

```
build/release.sh remove --dry-run --pattern '*beta*'     # all betas
build/release.sh remove --pattern '5.8-*'                # 5.8-1, 5.8-2, ... but not 5.8 and 5.8.1
build/release.sh remove --pattern '5.8.1~*'              # all pre-releases of 5.8.1
```

The packages are removed and the indices re-signed in the same commit on `gh-pages`, so the
published index never lists a missing package. Deleting a package only in `build/repo/` doesn't
work, the next publish restores it from `gh-pages`.

Versions published on `gh-pages` with their suite, and the ones in `build/repo/` not yet published:

```
build/release.sh list
git log --format='%cd %b' FETCH_HEAD    # afterwards: "Versions:" and "Removed:" of each publish
```

### 2.9 Installations without apt

Installations with `raspiBackupInstallUI.sh` or `install.sh` don't know the apt repository. They
read `raspiBackup.properties` for new versions, `raspiBackup.sh` for `raspiBackup.sh -U` and
`raspiBackupInstallUI.sh` for the update of the installer, from one of two places. The address is
built into every installed version, so both places have to be kept up to date:

| Installed version | Reads from |
|-------------------|------------|
| 0.7.0 - 0.7.3.1 | `https://www.linux-tips-and-tricks.de/raspiBackup/` |
| 0.7.4 and later | `published/` on `master` (`https://raw.githubusercontent.com/framps/raspiBackup/master/published/`) |

To bring them to the package (see [Migrate an installation without apt](#16-migrate-an-installation-without-apt)),
publish the current code in both places once after the first package release, and with every release
which should be announced to them:

```
# 1. Use a version higher than the ones of the installations without apt (0.7.4.2, e.g. 0.7.5):
#    VERSION in raspiBackup.sh and VERSION in properties/raspiBackup.properties. Commit and push them.
#    publish.sh inserts VERSION of raspiBackup.sh into raspiBackupInstallUI.sh and as
#    VERSION_INSTALLER into the properties, it's higher than the installer 0.5.1 out there.

# 2. Publish raspiBackup.sh, raspiBackupConfig.sh (also as raspiBackupInstallUI.sh),
#    the config templates and raspiBackup.properties into published/ and commit them on master
./publish.sh master

# 3. Copy published/raspiBackup.sh and published/raspiBackup.properties to the website, for 0.7.0 - 0.7.3.1.
#    Copy the published files, not the sources: only they have $Sha1$ and $Date$ replaced.
#    DEPLOYMENT_LOCATION of Makefile.env is the beta directory, not this one.
```

The properties file announces a new version with `VERSION`. `DEPRECATED` reaches only one version per
place: up to 0.7.4.2 raspiBackup compares its version with the whole value, so a list of versions
matches none.

Then

- `raspiBackup.sh` reports the new version and `raspiBackup.sh -U` installs the current
  `raspiBackup.sh`, 0.7.0 - 0.7.3.1 from the website. Without the package it reports at the start of every run how to migrate (RBK0367W)
  and `-U` shows the same instead of updating.
- `raspiBackupInstallUI.sh` offers the update of the installer. The updated installer is
  `raspiBackupConfig` and offers the migration at its start and in the update menu.
- `install.sh` starts `raspiBackupConfig`, which offers the migration as well.

### 2.10 Signing key and fingerprint

Everything users install is verified against the fingerprint of the signing key built into
`raspiBackupInstall.sh`, see [How the package is verified](#111-how-the-package-is-verified).
Publish the fingerprint on the website too, users take it from at least two places:

```
23A2 E977 F377 FC31 CE44  DC9C 4B9E 02DB ACA4 DD24
```

`build/release.sh verify` downloads what users get and checks it against `GPG_KEYID` of `settings.conf`.
It changes nothing and needs no secret key, so it can run anytime, e.g. after every publish
or regularly to notice changes on GitHub:

| Checked | Error if |
|---------|----------|
| signing key | `raspibackup-archive-keyring.gpg` or `.asc` doesn't contain exactly the expected key |
| commits of `gh-pages` | a commit isn't signed with the expected key |
| `InRelease`, `Release`, `Release.gpg` of every suite | a signature isn't valid or not made with the expected key, `Release` differs from `InRelease` |
| package indices | SHA256 or size doesn't match `InRelease` |
| packages | SHA256 or version doesn't match the package index (`--no-debs` skips the download) |
| fixes for one tester | a fix isn't signed with the expected key, `latest` names a missing fix |
| `raspiBackupInstall.sh` | another fingerprint is built in, `raspiBackupInstall.sh.asc` isn't a valid signature made with the expected key, or it isn't in the git history |

Warnings don't change the exit code: files on GitHub Pages which differ from `gh-pages` (not deployed yet),
a published `raspiBackupInstall.sh` which is committed but not the current one of `BRANCH_TO_DEB`.
`--url` checks another repository, `--fingerprint` expects another key.

### 2.11 Test the package

`build/test/testPackageUpdates.sh` checks the whole life cycle of the package with real apt:
it builds test versions, publishes them in a local signed repository (`file://`, temporary GPG
key) and installs, updates, reverts and uninstalls them with apt, `raspiBackupInstall.sh` and
`raspiBackupConfig`. What each section checks is listed by `./testPackageUpdates.sh -h`.

#### Requirements

- **A test system only**, e.g. a spare Raspberry or a VM. The test installs, downgrades and purges
  the package `raspibackup` and its dependencies. It refuses to start if `raspibackup` or its
  repository is installed (`--force` removes them first) or if an installation without apt exists.
- root (`sudo`), git, gnupg, apt-utils, gettext-base, bsdutils and curl (lintian for `-l`).
  The system repositories have to be reachable for the dependencies.
- **Don't use apt in parallel.** apt allows only one run at a time. If something is installed or
  updated during the test (also by `unattended-upgrades`), the next apt command of the test fails
  and the check looks like an error of `raspiBackupConfig` (e.g. `RBI0004E`).
- Only committed changes are tested, the test fetches the commit to test from the local git
  repository. Push them and pull them on the test system first.
- It takes about 30 minutes on a Raspberry Pi 4. The work directory needs only a few MB in `/var/tmp`
  (`-w` selects another directory, `/tmp` is a small tmpfs on Debian 13).

#### Run it

```
cd ~/github.com/framps/raspiBackup
git pull
cd build/test
sudo ./testPackageUpdates.sh                 # -k keeps package, repository and work directory, -x stops at the first failure
```

The test doesn't need a terminal. To run it without keeping a terminal or SSH session open,
start it in the background and follow its output, e.g. from another login:

```
sudo sh -c 'nohup ./testPackageUpdates.sh > /var/tmp/packageTest.out 2>&1 < /dev/null &'
tail -f /var/tmp/packageTest.out                       # Ctrl-C ends tail only, not the test
grep '^=== \[' /var/tmp/packageTest.out | tail -1      # current section, e.g. [5/11]
grep FAIL /var/tmp/packageTest.out                     # failures so far
pgrep -af testPackageUpdates.sh                        # still running?
```

Interrupting the test (Ctrl-C, a closed SSH session) leaves an incomplete run. Start it in the
background as above if the session might be closed. Check afterwards with `dpkg -l raspibackup` and
`ls /etc/apt/sources.list.d/raspibackup.sources` whether package and repository are left, the
next run refuses to start otherwise (`--force` removes them).

#### Output, report and log

- `=== [n/11] ...` starts a section and tells what it checks.
- `--- ...` is an action of the maintainer or a user.
- `$ ...` below it are the exact commands executed. They can be copied and repeated manually.
- `ok ...` and `FAIL ...` are the checks. `refused as expected` means the action had to be rejected.

At the end a summary report is displayed: result, passed and failed checks per section, packages
built, the order of the installed versions and the failures. Afterwards the system is cleaned up:
the package is purged and the test repository removed. Kept are

| File | Contents |
|------|----------|
| `/var/tmp/raspiBackupPkgTest.XXXXXX.report` | summary report |
| `/var/tmp/raspiBackupPkgTest.XXXXXX.log` | complete log: every command with its output and exit code (`rc=`), every check |
| `/var/tmp/raspiBackupPkgTest.XXXXXX/` | work directory with `test.log`, packages and repository, only with `-k` or after a failure |

If a check failed, the work directory, the package and the repository are kept to analyse the
failure. The end of the report tells how to remove them. In the log the output of the command
which failed is right above the `FAIL` line, `grep -B1 '^rc=[1-9]' <log>` lists all failed commands.
`/var/tmp` isn't cleared on reboot, delete old reports and logs with
`sudo rm /var/tmp/raspiBackupPkgTest.*.{report,log}`.

#### Tested version changes

[`build/test/packageUpdatePaths.html`](test/packageUpdatePaths.html) shows every change of the
installed version the test performs and checks: updates, downgrades, betas and release
candidates, fixes of a branch for one tester, install, purge and the migration of an installation
without apt. It has

- the order of all tested versions as dpkg sorts them,
- a matrix of the covered paths: installed kind of version (release, hotfix, minor fix, tester fix,
  beta, rc, not installed, without apt) to the kind afterwards, with the commands which
  made the change,
- one chart per section of the test: the versions, each change colored by its kind and the
  command below it.

Each change shows what a user does for it: the option of `raspiBackupConfig` and the entry of its
update menu, e.g. `-U · M3 P1`. Where the test uses apt directly, the equivalent option is shown.
`system update` is `apt upgrade` of the whole system, e.g. by automatic updates. `test setup`
(grey, dashed) only prepares a state for the next check and isn't a user path. Refusals, e.g. `-R`
below the oldest release, aren't drawn because the version doesn't change.
GitHub only shows the source of an HTML file. Open it from the clone in a browser instead, e.g.
`xdg-open build/test/packageUpdatePaths.html`.

It's created from the log of a run:

```
build/test/packageUpdatePaths.py /var/tmp/raspiBackupPkgTest.XXXXXX.log                        # a run on the test system
build/test/packageUpdatePaths.py build/test/packageTest-results/<run id>/packageTest/*.log    # a run on GitHub
```

The report next to the log adds result, checks and commit to the page. The versions are sorted
with `dpkg --compare-versions`, so create it on a Debian based system. Commit the new page when
the test changed.

#### Run it on GitHub

Without a test system the test can run on a GitHub arm64 runner (Ubuntu). It needs the GitHub CLI
`gh` authenticated with `gh auth login`:

```
cd build/test
./testPackageUpdatesOnGitHub.sh              # tests the pushed HEAD, waits and displays the report
```

It pushes a temporary branch `test-packageTest` with the workflow `packageTest.yml`, waits for the
result and deletes the branch. Report and log are downloaded to `build/test/packageTest-results/<run id>/`.
`-n` only starts the test. Only committed and pushed changes are tested.

#### Test the versions makePackage.sh builds

`build/test/testBuildVersions.sh` checks which version `makePackage.sh` builds for releases,
pre-releases, hotfixes and fixes of a branch, where the package goes and its errors and warnings.
It runs `makePackage.sh --dry-run` of the working tree in a throwaway git repository with fake published
versions, so it needs no sudo, no key and no network and takes about a minute. Run it after every change
of the version handling of `makePackage.sh`. The scenarios are shown in
[`build/test/buildVersionScenarios.html`](test/buildVersionScenarios.html). GitHub only shows the
source of an HTML file. Open it from the clone in a browser instead, e.g.
`xdg-open build/test/buildVersionScenarios.html`.

```
build/test/testBuildVersions.sh               # -v shows the output of makePackage.sh, -k keeps the repository
```

#### Test by hand with a test repository

New versions, betas, removed versions and fixes can be tried on a real system before they are published,
e.g. how `raspiBackupConfig` offers them and what raspiBackup reports at the start of a run. The test
repository is built like the real one, signed with `GPG_KEYID`, and served from the build machine.
`raspiBackupConfig`, `raspiBackup` and apt take the repository URL from
`/etc/apt/sources.list.d/raspibackup.sources` (also for fixes with `-F`), so only that URL is changed
on the test system. Two scripts in `build/test` do all steps:

- `testRepo.sh` on the build machine builds the test versions in a separate build directory
  (a git worktree, default `~/raspiBackup-testRepo`) and serves its repository. **Don't build test
  versions in `build/`**: `release.sh publish` publishes everything in `build/repo`.
- `useTestRepo.sh` on the test system switches between the test repository and the real one.
  `testRepo.sh serve` offers it for download with the URL of the test repository.

On the build machine (`buildhost` stands for its IP address, which `serve` uses and prints):

```
cd build/test
./testRepo.sh init m_972                  # once: test build directory for branch m_972, settings.conf from build/settings.conf
./testRepo.sh build 0.9.1                 # build the latest commit of m_972 as 0.9.1 into the test repository
./testRepo.sh build 0.9.2-beta1           # more versions, a beta goes into the suite prerelease
./testRepo.sh withdraw 0.9.1              # remove versions (Debian versions), raspiBackup reports them as deprecated
./testRepo.sh build --fix 1               # fix for one tester, VERSION of raspiBackup.sh, e.g. 0.9.2-m_972
./testRepo.sh list                        # versions and fixes in the test repository
./testRepo.sh serve                       # serve it on http://buildhost:8000 until Ctrl-C, prints the commands below
```

`serve` uses the IP address of the interface of the default route, a host name often can't be
resolved on the test system. `serve 8080 192.168.0.10` uses another port and address. Only committed changes are built, `build` uses the latest commit
of the branch. The repository can be served while new versions are built in another terminal.

On the test system:

```
curl -fsSL http://buildhost:8000/useTestRepo.sh | sudo bash -s -- on        # use the test repository, installs useTestRepo
sudo raspiBackupConfig                                                        # offers the test versions
sudo raspiBackupConfig -F m_972                                               # fix of a branch
sudo raspiBackup ...                                                          # reports news at the start of the run

sudo useTestRepo refresh                                                      # after a new build or removal
sudo useTestRepo status                                                       # repository used and versions
sudo useTestRepo off                                                          # back to the real repository, removes useTestRepo
```

- `on` replaces the URL in `raspibackup.sources`, apt then knows only the test versions. Without the
  repository (new system) it calls `raspiBackupInstall.sh` with `REPO_URL` of the test repository,
  which adds it and installs raspiBackup from it. `on`, `refresh` and `off` fail if the repository
  can't be read.
- `on` installs the script as `/usr/local/sbin/useTestRepo` with the URL of the test repository, so it's
  called directly afterwards. `install` installs only this copy, e.g. on a system switched before.
- `on` and `refresh` update the package index of the repository and remove
  `/var/lib/raspiBackup/package.index`, so the next backup of raspiBackup updates the index too and
  reports the news at once. An older raspiBackupConfig updates the index only once a day, call
  it with `-f`.
- `off` switches back to `https://framps.github.io/raspiBackup` and needs no build machine. A test
  version newer than the latest published release is replaced by that release and its hold is removed.
  Finally it removes `/usr/local/sbin/useTestRepo`, nothing of the test is left.

Finally remove the test build directory on the build machine with `./testRepo.sh remove`.

What the scripts do by hand: `git worktree add --detach`, `BRANCH_TO_DEB` and `VERSION_RASPIBACKUP` in
its `settings.conf`, `./scripts/makePackage.sh` there and `python3 -m http.server 8000 --directory repo`. On the test
system `sed -i 's|^URIs:.*|URIs: http://buildhost:8000|' /etc/apt/sources.list.d/raspibackup.sources`
and `sudo apt-get update`.

To sign test versions with a throwaway key instead of `GPG_KEYID`, create it in a separate `GNUPGHOME`
like `testPackageUpdates.sh` does and set it as `GPG_KEYID` in the `settings.conf` of the test build
directory. The test system then needs that key: `REPO_URL=http://buildhost:8000
REPO_OWNER_GPG_FINGERPRINT=<its fingerprint> bash raspiBackupInstall.sh`. Call it without both variables
to get the real key and repository back.

This replaces the test of new versions with `URLTARGET` and a test `raspiBackup.properties`, which
only installations without apt still read.

### 2.12 Files in this directory

```
                                                                              set in       set in        in
                                                                              common.sh    settings.conf makePackage.sh
├── settings.conf       # configuration for package build
├── logs                # logs of the build scripts (not committed)           $LOG_DIR
│   ├── makePackage.log     # build log
│   ├── makePackage-debug.log  # build debug log, only while makePackage.sh runs
│   └── release.log     # log of release.sh
├── release.sh          # the one script for all build activities: release, package, publish, remove, list, verify
├── scripts             # the steps, called by release.sh, and helpers
│   ├── makePackage.sh  # build script (release.sh package), calls buildRepo.sh at the end
│   ├── publishRepo.sh  # publishes repo/ and raspiBackupInstall.sh on GitHub Pages, branch gh-pages (release.sh publish, remove, list)
│   ├── verifyPublished.sh # checks the published repository: signatures, hashes, signed gh-pages commits (release.sh verify)
│   ├── buildRepo.sh    # adds packages to the signed apt repository in repo/
│   └── common.sh       # common definitions for build and install
├── compareVersions.sh  # to test version up- and downgrade recognition
├── testPackageUpdates.sh # tests updates and reversals (release, beta, hotfix, fix of a branch for a tester, migration without apt) on a test system
├── test/testRepo.sh    # builds test versions into a test repository and serves it, see "Test by hand with a test repository"
├── test/useTestRepo.sh # on the test system: switches between the test repository and the real one
│
├── deb                 # built deb packages (not committed)                  $DEB_TGT                           <--.
│   ├── raspibackup_<version>.deb                                                                                   |
│   ├── raspibackup_<version>.deb.sig                                                                               |
│   └── VERSION                                                                                                     |
│                                                                                                                   |
├── install.log         # installation log                                                                          |
├── install.sh          # install the locally built package (development)                                           |
│                                                                                                                   |
├── package                                                                   $PACKAGE                              |
│   │                                                                                                               |
│   ├── DEBIAN          # DEBIAN package source                                                             --.     |
│   │   ├── control     # package control file                                                                v     |
│   │   ├── copyright                                                                                         |     |
│   │   ├── preinst     # before installation: save installation without apt, revertMigration.sh              |     |
│   │   ├── postinst    # after installation: create config from template if missing, else merge it         |     |
│   │   ├── prerm       # before apt remove: disable backup timer                                             |     |
│   │   └── postrm      # after apt remove/purge: remove extension links, timers, on purge config            |     ^
│   │                                                                                                         |     |
│   └── src             # deb package build directory (not committed)         $TGT                         <--´   --´
│       ├── DEBIAN
│       │    └── ...
│       └── usr
│           └── local
│               ├── bin                                                                    $DIR_BIN        <--.
│               ├── etc                                                                    $DIR_ETC        <--|
│               ├── lib                                                                    $DIR_LIB        <--|
│               └── share                                                                  $DIR_SHARE      <--|
│                                                                                                             |
├── ../installation/raspiBackupInstall.sh  # public installation script, release.sh publishes it               |
├── repo                    # signed apt repository (not committed), published by release.sh     $REPO         |
│   ├── dists/stable/{InRelease,Release,Release.gpg,main/binary-*/Packages*}                                    |
│   ├── pool/main/r/raspibackup/raspibackup_<version>_all.deb                                                   |
│   └── raspibackup-archive-keyring.{gpg,asc}   # public signing key                                            |
├── downgrade.sh, upgrade.sh, uninstall.sh      # notes and helpers for development                             |
└── README.md               # the file you are reading just now                                               |
                                                                                                              ^
                                                                                                              |
/tmp/raspiBackup_gitsrc4deb.XXXXXX                                                                         $GITSRC
```

#!/bin/bash
#######################################################################################################################
#
# Script to download, install, configure and uninstall raspiBackup.sh using windows.
# Commandline installation is also possible. Use option -h to get a list of all options.
#
# Visit http://www.linux-tips-and-tricks.de/raspiBackup for latest code and other details
#
# Credits to following people for their translation work
#	  FI - teemue - https://github.com/teemue
#	  ZH - GoogleBeEvil - https://github.com/GoogleBeEvil
#	  FR - mgrafr - https://github.com/mgrafr
#	  ES - majegarza (review) - https://github.com/majegarza
#
# ES and IT messages were translated by Claude (Anthropic)
# FI, FR and ZH messages were partly translated by Claude (Anthropic)
#
#######################################################################################################################
#
#    Copyright (c) 2015-2026 framp at linux-tips-and-tricks dot de
#
#    This program is free software: you can redistribute it and/or modify
#    it under the terms of the GNU General Public License as published by
#    the Free Software Foundation, either version 3 of the License, or
#    (at your option) any later version.
#
#    This program is distributed in the hope that it will be useful,
#    but WITHOUT ANY WARRANTY; without even the implied warranty of
#    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#    GNU General Public License for more details.
#
#    You should have received a copy of the GNU General Public License
#    along with this program.  If not, see <http://www.gnu.org/licenses/>.
#
#######################################################################################################################

if [ -z "$BASH_VERSION" ] ;then
	echo "??? ERROR: Unable to execute script. bash interpreter missing."
	echo "??? DEBUG: $(lsof -a -p $$ -d txt | tail -n 1)"
	exit 127
fi

declare -r PS4='|${LINENO}> \011${FUNCNAME[0]:+${FUNCNAME[0]}(): }'

[[ "$(ps --no-headers -o comm 1)" != "systemd" ]]
: "${SYSTEMD_DETECTED:=$?}" # just disable some code for debugging

: "${RASPIBACKUP_INSTALL_DEBUG:=0}" # just disable some code for debugging

MYSELF="$(basename "$(test -L "$0" && readlink "$0" || echo "$0")")"					# use linked script name if the link is used
MYNAME=${MYSELF%.*}
VERSION="0.7.4-m_972"		# the version of raspiBackup, build/makePackage.sh and publish.sh insert VERSION of raspiBackup.sh

[[ "${BASH_SOURCE[0]}" -ef "$0" ]]
INCLUDE_ONLY=$?				# 1: sourced by a test, only variables and functions are defined

if (( BASH_VERSINFO[0] < 4 || ( BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3 ) )); then
	echo "bash version 0.4.3 or beyond is required by $MYSELF" # nameref feature, declare -n var=$v
	exit 1
fi

if [[ -n $URLTARGET ]]; then
	echo "===> URLTARGET: $URLTARGET"
	sleep 1s
fi

# Commands used by raspiBackup and which have to be available
# [command]=package
#
declare -A REQUIRED_COMMANDS=( \
		["parted"]="parted" \
		["fsck.vfat"]="dosfstools" \
		["e2label"]="e2fsprogs" \
		["rsync"]="rsync" \
		["whiptail"]="whiptail" \
		["dosfslabel"]="dosfstools" \
		["fdisk"]="fdisk" \
		["blkid"]="util-linux" \
		["sfdisk"]="fdisk" \
		["curl"]="curl" \
		["gpg"]="gnupg" \
		)

requiredCmds=()
for cmd in "${!REQUIRED_COMMANDS[@]}"; do
	if ! hash "$cmd" 2>/dev/null; then
		requiredCmds+=("$cmd")
	fi
done

requiredPackages=()		# packages of the missing commands, each only once, e.g. dosfstools for fsck.vfat and dosfslabel
for cmd in "${requiredCmds[@]}"; do
	[[ " ${requiredPackages[*]} " == *" ${REQUIRED_COMMANDS[$cmd]} "* ]] || requiredPackages+=("${REQUIRED_COMMANDS[$cmd]}")
done

if (( ${#requiredCmds[@]} > 0 && ! INCLUDE_ONLY )); then
	for cmd in "${requiredCmds[@]}"; do
			echo "$MYSELF depends on $cmd which is available in ${REQUIRED_COMMANDS[$cmd]}"
	done

	echo -n "Install all the missing package(s)? (Y/n) "
	read answer
	answer=${answer:0:1}		# first char only
	answer=${answer:-"y"}	# set default yes
	answer=${answer,,*}		# to lower
	if [[ ! "yj" =~ $answer ]]; then
		echo "Please install the required package(s) manually first and then invoke ./$MYSELF again."
		exit 1
	fi

	# waits for the dpkg lock held by another apt, e.g. apt-daily, the functions with waitForAptLocks aren't defined yet
	if ! apt-get -o DPkg::Lock::Timeout=300 -y install "${requiredPackages[@]}"; then
		echo "Installation of missing package(s) failed. Please install them manually and then invoke ./$MYSELF again."
		exit 1
	fi
fi

GITHUB_URL="https://github.com"
# same as raspiBackup.sh: test data of URLTARGET is on the website, don't pollute github with it
if [[ -n $URLTARGET ]]; then
	readonly MYHOMEURL="https://www.linux-tips-and-tricks.de/raspiBackup"
else
	readonly MYHOMEURL="https://raw.githubusercontent.com/framps/raspiBackup/master/published"
fi


# shellcheck disable=SC2154 # $Date$ is substituted by publish.sh and build/makePackage.sh
GIT_DATE="$Date$"
GIT_DATE_ONLY=${GIT_DATE/: /}
GIT_DATE_ONLY=$(cut -f 2 -d ' ' <<<$GIT_DATE)
GIT_TIME_ONLY=$(cut -f 3 -d ' ' <<<$GIT_DATE)
# shellcheck disable=SC2154 # $Sha1$ is substituted by publish.sh and build/makePackage.sh
GIT_COMMIT="$Sha1$"
GIT_COMMIT_ONLY=$(cut -f 2 -d ' ' <<<$GIT_COMMIT | sed 's/\$//')

GIT_CODEVERSION="$MYSELF $VERSION, $GIT_DATE_ONLY/$GIT_TIME_ONLY - $GIT_COMMIT_ONLY"

FILE_TO_INSTALL="raspiBackup.sh"

RASPIBACKUP_NAME=${FILE_TO_INSTALL%.*}

NL=$'\n'
IGNORE_START_STOP_CHAR=":"
declare -A CONFIG_DOWNLOAD_FILE=(['DE']="raspiBackup_de.conf" ['EN']="raspiBackup_en.conf")
CONFIG_FILE="raspiBackup.conf"
DEFAULT_IFS="$IFS"
MASQUERADE_STRING="@@@@"

[[ -n $URLTARGET ]] && URLTARGET="/$URLTARGET"

INCLUDE_SERVICES_REGEX_FILE="/usr/local/etc/raspiBackup.iservices"
EXCLUDE_SERVICES_REGEX_FILE="/usr/local/etc/raspiBackup.eservices"

read -r -d '' CRON_CONTENTS <<-'EOF'
#
# Crontab entry for raspiBackup.sh
#
# (C) 2017-2019 framp at linux-tips-and-tricks dot de
#
#0 5 * * 0	root	/usr/local/bin/raspiBackup.sh
EOF

read -r -d '' SYSTEMD_SERVICE <<-'EOF'
[Unit]
Description=Creation of a Raspberry backup with raspiBackup

[Service]
Type=simple
# delay start for 3 minutes
ExecStartPre=/bin/sleep 180
ExecStart=/usr/local/bin/raspiBackup.sh
# increase default timeout which is 90s
TimeoutStartSec=200
# For Use with Wrapper Script: ExecStart=/usr/local/bin/raspiBackupWrapper.sh
[Install]
WantedBy=multi-user.target
EOF

read -r -d '' SYSTEMD_TIMER <<-'EOF'
[Unit]
Description=Timer for raspiBackup.service to start backup

[Timer]
OnCalendar=Sun *-*-* 05:00:42
Unit=raspiBackup.service

[Install]
WantedBy=multi-user.target
EOF

if [[ -f $EXCLUDE_SERVICES_REGEX_FILE ]]; then
	EXCLUDE_SERVICES_REGEX="$(<$EXCLUDE_SERVICES_REGEX_FILE)"
else
read -r -d '' EXCLUDE_SERVICES_REGEX <<-'EOF'
acpid
alsa-state
avahi.*
argononed
bluetooth
colord
dbus
dhcpcd
hciuart
kernel.*
LightDM
lvm.*
ModemManager
nfs-
ntp
rng-tools
rpcbind
rsyslog
ssh
smartd
smartmontools
systemd-.*
thermald
triggerhappy
udisks.*
unattended.*
upower
wpa_supplicant
.*@.*
EOF
fi

if [[ -f $INCLUDE_SERVICES_REGEX_FILE ]]; then
	INCLUDE_SERVICES_REGEX="$(<$INCLUDE_SERVICES_REGEX_FILE)"
else
read -r -d '' INCLUDE_SERVICES_REGEX <<-'EOF'
apache.*
containerd
cron
cups
docker
fhem
influxd
iobroker
lighttpd
minidlna
mysql
mariadb
nfs-kernel-server
nmbd
nginx
smbd
snapd
wordpress
EOF
fi

DOWNLOAD_TIMEOUT=60 # seconds
APT_LOCK_TIMEOUT=300 # seconds apt-get and apt-mark wait for the locks of apt and dpkg held by another process, e.g. apt-daily
APT_LOCK_RETRY=60 # seconds between the checks of the locks, the user is told about each one

BIN_DIR="/usr/local/bin"
ETC_DIR="/usr/local/etc"
CRON_DIR="/etc/cron.d"
LOG_FILE="$MYNAME.log"
SYSTEMD_DIR="/etc/systemd/system"

CONFIG_FILE_ABS_PATH="$ETC_DIR"
CONFIG_ABS_FILE="$CONFIG_FILE_ABS_PATH/$CONFIG_FILE"
FILE_TO_INSTALL_ABS_PATH="$BIN_DIR"
FILE_TO_INSTALL_ABS_FILE="$FILE_TO_INSTALL_ABS_PATH/$FILE_TO_INSTALL"
CRON_ABS_FILE="$CRON_DIR/$RASPIBACKUP_NAME"

SYSTEMD_SERVICE_FILE_NAME="${RASPIBACKUP_NAME}.service"
SYSTEMD_SERVICE_ABS_FILE="$SYSTEMD_DIR/$SYSTEMD_SERVICE_FILE_NAME"
SYSTEMD_TIMER_FILE_NAME="${RASPIBACKUP_NAME}.timer"
SYSTEMD_TIMER_ABS_FILE="$SYSTEMD_DIR/$SYSTEMD_TIMER_FILE_NAME"

INSTALLER_ABS_PATH="$BIN_DIR"
INSTALLER_ABS_FILE="$INSTALLER_ABS_PATH/$MYSELF"

PACKAGE_NAME="raspibackup"								# Debian package, apt installs, updates and uninstalls the code
PACKAGE_TEMPLATES_DIR="/usr/local/share/$PACKAGE_NAME"	# config templates provided by the package

# apt repository, has to match raspiBackupInstall.sh
REPO_OWNER_GPG_FINGERPRINT="23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24"	# only a repository signed with this key is accepted
REPO_URL="https://framps.github.io/raspiBackup"
REPO_SUITE="stable"
REPO_PRE_RELEASE_SUITE="prerelease"
REPO_COMPONENT="main"
REPO_KEYRING="/usr/share/keyrings/${PACKAGE_NAME}-archive-keyring.gpg"
REPO_SOURCES="/etc/apt/sources.list.d/${PACKAGE_NAME}.sources"
REPO_FIXES_DIR="fixes"	# fixes of branches for one tester, next to the repository but in no suite, see makePackage.sh --fix
VAR_LIB_DIRECTORY="/var/lib/$RASPIBACKUP_NAME"
NAVIGATION_SHOWN_FILE="$VAR_LIB_DIRECTORY/raspiBackupConfig.navigation" # the keys of the menus were displayed on the first invocation
LEGACY_DIRECTORY="/var/backups/raspiBackup-legacy"	# installation without apt saved by preinst of the package on the migration
REVERT_MIGRATION_SCRIPT="$LEGACY_DIRECTORY/revertMigration.sh"	# created by preinst, restores the installation without apt
PACKAGE_INDEX_REFRESHED=0 # package index of the repository already updated by this invocation
PACKAGE_VERSIONS_DEPRECATED="" # marked in the apt repository (field Deprecated), never offered, read by parsePackageVersions


# borrowed from http://stackoverflow.com/questions/3685970/check-if-an-array-contains-a-value

function containsElement () {
  local e
  for e in "${@:2}"; do [[ "$e" == "$1" ]] && return 0; done
  return 1
}

#
# NLS: Either use system language if language is supported and use English otherwise
#

SUPPORTED_LANGUAGES=("EN" "DE" "FI" "FR" "ZH" "ES" "IT")

# use locale variables to determine language. Precedence is the same as for messages: LC_ALL, LC_MESSAGES, LANG
[[ -z "${LANG}" ]] && LANG="en_US.UTF-8"
LANG_EXT="${LC_ALL:-${LC_MESSAGES:-$LANG}}"
LANG_EXT="${LANG_EXT^^*}"
LANG_SYSTEM="${LANG_EXT:0:2}"
if ! containsElement "${LANG_SYSTEM^^*}" "${SUPPORTED_LANGUAGES[@]}"; then
	LANG_SYSTEM="EN"
fi

# default configs

CONFIG_LANGUAGE=$LANG_SYSTEM
# CONFIG_LANGUAGE= will become the configured language later on

CONFIG_MSG_LEVEL="0"
CONFIG_CLONE_DEVICE=""
CONFIG_CLONE_PARTUUID=""
CONFIG_BACKUPTYPE="rsync"
CONFIG_KEEPBACKUPS="3"
DEFAULT_CONFIG_SMART_RECYCLE="0"
CONFIG_SMART_RECYCLE="$DEFAULT_CONFIG_SMART_RECYCLE"
DEFAULT_CONFIG_SMART_RECYCLE_OPTIONS="7 4 12 1"
CONFIG_SMART_RECYCLE_OPTIONS="$DEFAULT_CONFIG_SMART_RECYCLE_OPTIONS"
DEFAULT_CONFIG_SMART_RECYCLE_DRYRUN="1"
CONFIG_SMART_RECYCLE_DRYRUN="$DEFAULT_CONFIG_SMART_RECYCLE_DRYRUN"
CONFIG_BACKUPPATH="/backup"
CONFIG_PARTITIONBASED_BACKUP="0"
DEFAULT_CONFIG_PARTITIONS_TO_BACKUP="1 2"
CONFIG_PARTITIONS_TO_BACKUP="$DEFAULT_CONFIG_PARTITIONS_TO_BACKUP"
CONFIG_TAR_COMPRESSION_TOOL=""
CONFIG_ZIP_BACKUP="0"
CONFIG_CRON_HOUR="5"
CONFIG_CRON_MINUTE="0"
CONFIG_CRON_DAY="1" # Sun
CONFIG_SYSTEMD_HOUR=$CONFIG_CRON_HOUR
CONFIG_SYSTEMD_MINUTE=$CONFIG_CRON_MINUTE
CONFIG_SYSTEMD_DAY="1" # Sun
CONFIG_MAIL_PROGRAM="mail"
CONFIG_EMAIL=""
CONFIG_RESIZE_ROOTFS="1"

# Whiptail box sizes

ROWS_MSGBOX=20
ROWS_ABOUT=20
ROWS_MENU=20
WINDOW_COLS=60
WINDOW_COLS_WIDE=$((WINDOW_COLS * 2))	# windows with a lot of text, calc_wt_size limits it to the terminal

#
# Messages
#
# To add a new language just execute following steps:
# 1) Add new language id LL (e.g. FI for Finnish) in variable SUPPORTED_LANGUAGES (see above)
# 2) For every MSG_ add a new message MSG_LL
#

MSG_PRF="RBI"

SCNT=0
# index 0, keep it first: getMessageText falls back to it for an undefined message constant (empty index)
MSG_UNDEFINED=$((SCNT++))
MSG_EN[$MSG_UNDEFINED]="${MSG_PRF}0000E: Undefined messageid."
MSG_DE[$MSG_UNDEFINED]="${MSG_PRF}0000E: Unbekannte Meldungsid."
MSG_FI[$MSG_UNDEFINED]="${MSG_PRF}0000E: Määrittämätön viestitunnus."
MSG_FR[$MSG_UNDEFINED]="${MSG_PRF}0000E: ID de message non défini."
MSG_ZH[$MSG_UNDEFINED]="${MSG_PRF}0000E: 未定义的消息ID."
MSG_ES[$MSG_UNDEFINED]="${MSG_PRF}0000E: ID de mensaje no definido."
MSG_IT[$MSG_UNDEFINED]="${MSG_PRF}0000E: ID messaggio non definito."

MSG_VERSION=$((SCNT++))
MSG_EN[$MSG_VERSION]="${MSG_PRF}0001I: %1"
MSG_DE[$MSG_VERSION]="${MSG_PRF}0001I: %1"
MSG_FI[$MSG_VERSION]="${MSG_PRF}0001I: %1"
MSG_FR[$MSG_VERSION]="${MSG_PRF}0001I: %1"
MSG_ZH[$MSG_VERSION]="${MSG_PRF}0001I: %1"
MSG_ES[$MSG_VERSION]="${MSG_PRF}0001I: %1"
MSG_IT[$MSG_VERSION]="${MSG_PRF}0001I: %1"

MSG_DOWNLOADING=$((SCNT++))
MSG_EN[$MSG_DOWNLOADING]="${MSG_PRF}0002I: Downloading %1..."
MSG_DE[$MSG_DOWNLOADING]="${MSG_PRF}0002I: %1 wird aus dem Netz geladen..."
MSG_FI[$MSG_DOWNLOADING]="${MSG_PRF}0002I: Ladataan %1..."
MSG_FR[$MSG_DOWNLOADING]="${MSG_PRF}0002I: Téléchargement de %1..."
MSG_ZH[$MSG_DOWNLOADING]="${MSG_PRF}0002I: 下载中 %1..."
MSG_ES[$MSG_DOWNLOADING]="${MSG_PRF}0002I: Descargando %1..."
MSG_IT[$MSG_DOWNLOADING]="${MSG_PRF}0002I: Download di %1..."

MSG_DOWNLOAD_FAILED=$((SCNT++))
MSG_EN[$MSG_DOWNLOAD_FAILED]="${MSG_PRF}0003E: Download of %1 failed. HTTP code: %2."
MSG_DE[$MSG_DOWNLOAD_FAILED]="${MSG_PRF}0003E: %1 kann nicht aus dem Netz geladen werden. HTTP code: %2."
MSG_FI[$MSG_DOWNLOAD_FAILED]="${MSG_PRF}0003E: Kohteen %1 lataus epäonnistui. HTTP-koodi: %2."
MSG_FR[$MSG_DOWNLOAD_FAILED]="${MSG_PRF}0003E: Le téléchargement de %1 a échoué. Code HTTP : %2."
MSG_ZH[$MSG_DOWNLOAD_FAILED]="${MSG_PRF}0003E: 下载 %1 失败. HTTP-代码: %2."
MSG_ES[$MSG_DOWNLOAD_FAILED]="${MSG_PRF}0003E: La descarga de %1 ha fallado. Código HTTP: %2."
MSG_IT[$MSG_DOWNLOAD_FAILED]="${MSG_PRF}0003E: Download di %1 non riuscito. Codice HTTP: %2."

MSG_INSTALLATION_FAILED=$((SCNT++))
MSG_EN[$MSG_INSTALLATION_FAILED]="${MSG_PRF}0004E: Installation of %1 failed. Check %2."
MSG_DE[$MSG_INSTALLATION_FAILED]="${MSG_PRF}0004E: Installation von %1 fehlerhaft beendet. Prüfe %2."
MSG_FI[$MSG_INSTALLATION_FAILED]="${MSG_PRF}0004E: Kohteen %1 asennus epäonnistui. Tarkista %2."
MSG_FR[$MSG_INSTALLATION_FAILED]="${MSG_PRF}0004E: L'installation de %1 a échoué. Vérifiez %2."
MSG_ZH[$MSG_INSTALLATION_FAILED]="${MSG_PRF}0004E: 安装 %1 失败. 检查 %2."
MSG_ES[$MSG_INSTALLATION_FAILED]="${MSG_PRF}0004E: La instalación de %1 ha fallado. Revise %2."
MSG_IT[$MSG_INSTALLATION_FAILED]="${MSG_PRF}0004E: Installazione di %1 non riuscita. Controllare %2."

MSG_CHMOD_FAILED=$((SCNT++))
MSG_EN[$MSG_CHMOD_FAILED]="${MSG_PRF}0006E: chmod of %1 failed."
MSG_DE[$MSG_CHMOD_FAILED]="${MSG_PRF}0006E: chmod von %1 nicht möglich."
MSG_FI[$MSG_CHMOD_FAILED]="${MSG_PRF}0006E: chmod %1 epäonnistui."
MSG_FR[$MSG_CHMOD_FAILED]="${MSG_PRF}0006E: chmod de %1 a échoué."
MSG_ZH[$MSG_CHMOD_FAILED]="${MSG_PRF}0006E: chmod %1 失败."
MSG_ES[$MSG_CHMOD_FAILED]="${MSG_PRF}0006E: chmod de %1 ha fallado."
MSG_IT[$MSG_CHMOD_FAILED]="${MSG_PRF}0006E: chmod di %1 non riuscito."

MSG_MOVE_FAILED=$((SCNT++))
MSG_EN[$MSG_MOVE_FAILED]="${MSG_PRF}0007E: mv of %1 failed."
MSG_DE[$MSG_MOVE_FAILED]="${MSG_PRF}0007E: mv von %1 nicht möglich."
MSG_FI[$MSG_MOVE_FAILED]="${MSG_PRF}0007E: mv %1 epäonnistui."
MSG_FR[$MSG_MOVE_FAILED]="${MSG_PRF}0007E: mv de %1 a échoué."
MSG_ZH[$MSG_MOVE_FAILED]="${MSG_PRF}0007E: mv %1 失败."
MSG_ES[$MSG_MOVE_FAILED]="${MSG_PRF}0007E: mv de %1 ha fallado."
MSG_IT[$MSG_MOVE_FAILED]="${MSG_PRF}0007E: mv di %1 non riuscito."

MSG_CLEANUP=$((SCNT++))
MSG_EN[$MSG_CLEANUP]="${MSG_PRF}0008I: Cleaning up..."
MSG_DE[$MSG_CLEANUP]="${MSG_PRF}0008I: Räume auf..."
MSG_FI[$MSG_CLEANUP]="${MSG_PRF}0008I: Puhdistetaan..."
MSG_FR[$MSG_CLEANUP]="${MSG_PRF}0008I: Nettoyage..."
MSG_ZH[$MSG_CLEANUP]="${MSG_PRF}0008I: 正在清理..."
MSG_ES[$MSG_CLEANUP]="${MSG_PRF}0008I: Limpiando..."
MSG_IT[$MSG_CLEANUP]="${MSG_PRF}0008I: Pulizia in corso..."

MSG_INSTALLATION_FINISHED=$((SCNT++))
MSG_EN[$MSG_INSTALLATION_FINISHED]="${MSG_PRF}0009I: Installation of %1 finished successfully."
MSG_DE[$MSG_INSTALLATION_FINISHED]="${MSG_PRF}0009I: Installation von %1 erfolgreich beendet."
MSG_FI[$MSG_INSTALLATION_FINISHED]="${MSG_PRF}0009I: Kohde %1 asennettu onnistuneesti."
MSG_FR[$MSG_INSTALLATION_FINISHED]="${MSG_PRF}0009I: L'installation de %1 s'est terminée avec succès."
MSG_ZH[$MSG_INSTALLATION_FINISHED]="${MSG_PRF}0009I: 安装 %1 成功."
MSG_ES[$MSG_INSTALLATION_FINISHED]="${MSG_PRF}0009I: La instalación de %1 ha finalizado correctamente."
MSG_IT[$MSG_INSTALLATION_FINISHED]="${MSG_PRF}0009I: Installazione di %1 completata con successo."

MSG_UPDATING_CONFIG=$((SCNT++))
MSG_EN[$MSG_UPDATING_CONFIG]="${MSG_PRF}0010I: Updating configuration in %1..."
MSG_DE[$MSG_UPDATING_CONFIG]="${MSG_PRF}0010I: Konfigurationsdatei %1 wird angepasst..."
MSG_FI[$MSG_UPDATING_CONFIG]="${MSG_PRF}0010I: Päivitetään asetukset tiedostossa %1..."
MSG_FR[$MSG_UPDATING_CONFIG]="${MSG_PRF}0010I: Mise à jour de la configuration dans %1..."
MSG_ZH[$MSG_UPDATING_CONFIG]="${MSG_PRF}0010I: 正在更新 %1 中的配置..."
MSG_ES[$MSG_UPDATING_CONFIG]="${MSG_PRF}0010I: Actualizando la configuración en %1..."
MSG_IT[$MSG_UPDATING_CONFIG]="${MSG_PRF}0010I: Aggiornamento della configurazione in %1..."

MSG_DELETE_FILE=$((SCNT++))
MSG_EN[$MSG_DELETE_FILE]="${MSG_PRF}0011I: Deleting %1..."
MSG_DE[$MSG_DELETE_FILE]="${MSG_PRF}0011I: Lösche %1..."
MSG_FI[$MSG_DELETE_FILE]="${MSG_PRF}0011I: Poistetaan %1..."
MSG_FR[$MSG_DELETE_FILE]="${MSG_PRF}0011I: Suppression de %1..."
MSG_ZH[$MSG_DELETE_FILE]="${MSG_PRF}0011I: 删除 %1..."
MSG_ES[$MSG_DELETE_FILE]="${MSG_PRF}0011I: Borrando %1..."
MSG_IT[$MSG_DELETE_FILE]="${MSG_PRF}0011I: Eliminazione di %1..."

MSG_UNINSTALL_FINISHED=$((SCNT++))
MSG_EN[$MSG_UNINSTALL_FINISHED]="${MSG_PRF}0012I: Uninstall of %1 finished successfully."
MSG_DE[$MSG_UNINSTALL_FINISHED]="${MSG_PRF}0012I: Deinstallation von %1 erfolgreich beendet."
MSG_FI[$MSG_UNINSTALL_FINISHED]="${MSG_PRF}0012I: Kohteen %1 asennus poistettu onnistuneesti."
MSG_FR[$MSG_UNINSTALL_FINISHED]="${MSG_PRF}0012I: La désinstallation de %1 s'est terminée avec succès."
MSG_ZH[$MSG_UNINSTALL_FINISHED]="${MSG_PRF}0012I: 卸载 %1 成功."
MSG_ES[$MSG_UNINSTALL_FINISHED]="${MSG_PRF}0012I: La desinstalación de %1 ha finalizado correctamente."
MSG_IT[$MSG_UNINSTALL_FINISHED]="${MSG_PRF}0012I: Disinstallazione di %1 completata con successo."

MSG_UNINSTALL_FAILED=$((SCNT++))
MSG_EN[$MSG_UNINSTALL_FAILED]="${MSG_PRF}0013E: Delete of %1 failed."
MSG_DE[$MSG_UNINSTALL_FAILED]="${MSG_PRF}0013E: Löschen von %1 fehlerhaft beendet."
MSG_FI[$MSG_UNINSTALL_FAILED]="${MSG_PRF}0013E: Kohteen %1 poisto epäonnistui."
MSG_FR[$MSG_UNINSTALL_FAILED]="${MSG_PRF}0013E: Échec de la suppression de %1."
MSG_ZH[$MSG_UNINSTALL_FAILED]="${MSG_PRF}0013E: 删除 %1 失败."
MSG_ES[$MSG_UNINSTALL_FAILED]="${MSG_PRF}0013E: El borrado de %1 ha fallado."
MSG_IT[$MSG_UNINSTALL_FAILED]="${MSG_PRF}0013E: Eliminazione di %1 non riuscita."

MSG_CODE_INSTALLED=$((SCNT++))
MSG_EN[$MSG_CODE_INSTALLED]="${MSG_PRF}0015I: Created %1."
MSG_DE[$MSG_CODE_INSTALLED]="${MSG_PRF}0015I: %1 wurde erstellt."
MSG_FI[$MSG_CODE_INSTALLED]="${MSG_PRF}0015I: Kohde %1 luotu."
MSG_FR[$MSG_CODE_INSTALLED]="${MSG_PRF}0015I: %1 a été créé."
MSG_ZH[$MSG_CODE_INSTALLED]="${MSG_PRF}0015I: 创建 %1."
MSG_ES[$MSG_CODE_INSTALLED]="${MSG_PRF}0015I: %1 creado."
MSG_IT[$MSG_CODE_INSTALLED]="${MSG_PRF}0015I: Creato %1."

MSG_NOT_INSTALLED=$((SCNT++))
MSG_EN[$MSG_NOT_INSTALLED]="${MSG_PRF}0016I: %1 not installed."
MSG_DE[$MSG_NOT_INSTALLED]="${MSG_PRF}0016I: %1 nicht installiert."
MSG_FI[$MSG_NOT_INSTALLED]="${MSG_PRF}0016I: %1 ei ole asennettu."
MSG_FR[$MSG_NOT_INSTALLED]="${MSG_PRF}0016I: %1 non installé."
MSG_ZH[$MSG_NOT_INSTALLED]="${MSG_PRF}0016I: %1 未安装."
MSG_ES[$MSG_NOT_INSTALLED]="${MSG_PRF}0016I: %1 no está instalado."
MSG_IT[$MSG_NOT_INSTALLED]="${MSG_PRF}0016I: %1 non installato."



MSG_INSTALLING_CRON_TEMPLATE=$((SCNT++))
MSG_EN[$MSG_INSTALLING_CRON_TEMPLATE]="${MSG_PRF}0020I: Creating cron file %1..."
MSG_DE[$MSG_INSTALLING_CRON_TEMPLATE]="${MSG_PRF}0020I: Crondatei %1 wird erstellt..."
MSG_FI[$MSG_INSTALLING_CRON_TEMPLATE]="${MSG_PRF}0020I: Luodaan cron-tiedosto %1..."
MSG_FR[$MSG_INSTALLING_CRON_TEMPLATE]="${MSG_PRF}0020I: Création du fichier cron %1..."
MSG_ZH[$MSG_INSTALLING_CRON_TEMPLATE]="${MSG_PRF}0020I: 创建cron文件 %1..."
MSG_ES[$MSG_INSTALLING_CRON_TEMPLATE]="${MSG_PRF}0020I: Creando el archivo cron %1..."
MSG_IT[$MSG_INSTALLING_CRON_TEMPLATE]="${MSG_PRF}0020I: Creazione del file cron %1..."

MSG_NO_INTERNET_CONNECTION_FOUND=$((SCNT++))
MSG_EN[$MSG_NO_INTERNET_CONNECTION_FOUND]="${MSG_PRF}0021E: Unable to connect to $MYHOMEDOMAIN. wget RC: %1"
MSG_DE[$MSG_NO_INTERNET_CONNECTION_FOUND]="${MSG_PRF}0021E: Es kann nicht auf $MYHOMEDOMAIN zugegriffen werden. wget RC: %1"
MSG_FI[$MSG_NO_INTERNET_CONNECTION_FOUND]="${MSG_PRF}0021E: Yhdistäminen kohteeseen $MYHOMEDOMAIN epäonnistui. wget RC: %1"
MSG_FR[$MSG_NO_INTERNET_CONNECTION_FOUND]="${MSG_PRF}0021E: Impossible de se connecter à $MYHOMEDOMAIN. Code erreur wget : %1"
MSG_ZH[$MSG_NO_INTERNET_CONNECTION_FOUND]="${MSG_PRF}0021E: 连接 $MYHOMEDOMAIN 失败. wget RC: %1"
MSG_ES[$MSG_NO_INTERNET_CONNECTION_FOUND]="${MSG_PRF}0021E: No se puede conectar con $MYHOMEDOMAIN. wget RC: %1"
MSG_IT[$MSG_NO_INTERNET_CONNECTION_FOUND]="${MSG_PRF}0021E: Impossibile connettersi a $MYHOMEDOMAIN. wget RC: %1"

MSG_CHECK_INTERNET_CONNECTION=$((SCNT++))
MSG_EN[$MSG_CHECK_INTERNET_CONNECTION]="${MSG_PRF}0022I: Checking internet connection..."
MSG_DE[$MSG_CHECK_INTERNET_CONNECTION]="${MSG_PRF}0022I: Teste Internetverbindung..."
MSG_FI[$MSG_CHECK_INTERNET_CONNECTION]="${MSG_PRF}0022I: Tarkistetaan verkkoyhteyttä..."
MSG_FR[$MSG_CHECK_INTERNET_CONNECTION]="${MSG_PRF}0022I: Vérification de la connexion Internet..."
MSG_ZH[$MSG_CHECK_INTERNET_CONNECTION]="${MSG_PRF}0022I: 检查网络连接..."
MSG_ES[$MSG_CHECK_INTERNET_CONNECTION]="${MSG_PRF}0022I: Comprobando la conexión a internet..."
MSG_IT[$MSG_CHECK_INTERNET_CONNECTION]="${MSG_PRF}0022I: Verifica della connessione a internet..."

MSG_SAMPLEEXTENSION_UNINSTALL_FAILED=$((SCNT++))
MSG_EN[$MSG_SAMPLEEXTENSION_UNINSTALL_FAILED]="${MSG_PRF}0023E: Sample extension uninstall failed. %1"
MSG_DE[$MSG_SAMPLEEXTENSION_UNINSTALL_FAILED]="${MSG_PRF}0023E: Beispielserweiterungsdeinstallation fehlgeschlagen. %1"
MSG_FI[$MSG_SAMPLEEXTENSION_UNINSTALL_FAILED]="${MSG_PRF}0023E: Näytelisäosien asennuksen poisto epäonnistui. %1"
MSG_FR[$MSG_SAMPLEEXTENSION_UNINSTALL_FAILED]="${MSG_PRF}0023E: Échec de la désinstallation des exemples d'extensions. %1"
MSG_ZH[$MSG_SAMPLEEXTENSION_UNINSTALL_FAILED]="${MSG_PRF}0023E: 示例扩展卸载失败. %1"
MSG_ES[$MSG_SAMPLEEXTENSION_UNINSTALL_FAILED]="${MSG_PRF}0023E: La desinstalación de las extensiones de ejemplo ha fallado. %1"
MSG_IT[$MSG_SAMPLEEXTENSION_UNINSTALL_FAILED]="${MSG_PRF}0023E: Disinstallazione delle estensioni di esempio non riuscita. %1"

MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS=$((SCNT++))
MSG_EN[$MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS]="${MSG_PRF}0024I: Sample extensions successfully deleted."
MSG_DE[$MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS]="${MSG_PRF}0024I: Beispielserweiterungen erfolgreich gelöscht."
MSG_FI[$MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS]="${MSG_PRF}0024I: Näytelisäosat poistettiin onnistuneesti."
MSG_FR[$MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS]="${MSG_PRF}0024I: Exemples d'extensions supprimés avec succès."
MSG_ZH[$MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS]="${MSG_PRF}0024I: 示例扩展已成功删除."
MSG_ES[$MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS]="${MSG_PRF}0024I: Las extensiones de ejemplo se han borrado correctamente."
MSG_IT[$MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS]="${MSG_PRF}0024I: Estensioni di esempio eliminate con successo."

MSG_UNINSTALLING_CRON_TEMPLATE=$((SCNT++))
MSG_EN[$MSG_UNINSTALLING_CRON_TEMPLATE]="${MSG_PRF}0025I: Deleting cron file %1..."
MSG_DE[$MSG_UNINSTALLING_CRON_TEMPLATE]="${MSG_PRF}0025I: Crondatei %1 wird gelöscht..."
MSG_FI[$MSG_UNINSTALLING_CRON_TEMPLATE]="${MSG_PRF}0025I: Poistetaan cron-tiedosto %1..."
MSG_FR[$MSG_UNINSTALLING_CRON_TEMPLATE]="${MSG_PRF}0025I: Suppression du fichier cron %1..."
MSG_ZH[$MSG_UNINSTALLING_CRON_TEMPLATE]="${MSG_PRF}0025I: 删除cron文件 %1..."
MSG_ES[$MSG_UNINSTALLING_CRON_TEMPLATE]="${MSG_PRF}0025I: Borrando el archivo cron %1..."
MSG_IT[$MSG_UNINSTALLING_CRON_TEMPLATE]="${MSG_PRF}0025I: Eliminazione del file cron %1..."

MSG_UPDATING_CRON=$((SCNT++))
MSG_EN[$MSG_UPDATING_CRON]="${MSG_PRF}0026I: Updating cron configuration in %1..."
MSG_DE[$MSG_UPDATING_CRON]="${MSG_PRF}0026I: Cron Konfigurationsdatei %1 wird angepasst..."
MSG_FI[$MSG_UPDATING_CRON]="${MSG_PRF}0026I: Päivitetään cron-asetukset kohteessa %1..."
MSG_FR[$MSG_UPDATING_CRON]="${MSG_PRF}0026I: Mise à jour de la configuration cron dans %1..."
MSG_ZH[$MSG_UPDATING_CRON]="${MSG_PRF}0026I: 正在更新 %1 中的cron配置..."
MSG_ES[$MSG_UPDATING_CRON]="${MSG_PRF}0026I: Actualizando la configuración de cron en %1..."
MSG_IT[$MSG_UPDATING_CRON]="${MSG_PRF}0026I: Aggiornamento della configurazione cron in %1..."

MSG_MISSING_DIRECTORY=$((SCNT++))
MSG_EN[$MSG_MISSING_DIRECTORY]="${MSG_PRF}0027E: Missing required directory %1."
MSG_DE[$MSG_MISSING_DIRECTORY]="${MSG_PRF}0027E: Erforderliches Verzeichnis %1 existiert nicht."
MSG_FI[$MSG_MISSING_DIRECTORY]="${MSG_PRF}0027E: Vaadittu hakemisto %1 puuttuu."
MSG_FR[$MSG_MISSING_DIRECTORY]="${MSG_PRF}0027E: Le répertoire requis %1 n'existe pas."
MSG_ZH[$MSG_MISSING_DIRECTORY]="${MSG_PRF}0027E: 缺少必要的目录 %1."
MSG_ES[$MSG_MISSING_DIRECTORY]="${MSG_PRF}0027E: Falta el directorio necesario %1."
MSG_IT[$MSG_MISSING_DIRECTORY]="${MSG_PRF}0027E: Manca la directory richiesta %1."

MSG_INSTALLING_SYSTEMD_TEMPLATE=$((SCNT++))
MSG_EN[$MSG_INSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0029I: Creating systemd file %1..."
MSG_DE[$MSG_INSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0029I: Systemddatei %1 wird erstellt..."
MSG_FI[$MSG_INSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0029I: Luodaan systemd-tiedosto %1..."
MSG_FR[$MSG_INSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0029I: Création du fichier systemd %1..."
MSG_ZH[$MSG_INSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0029I: 创建systemd文件 %1..."
MSG_ES[$MSG_INSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0029I: Creando el archivo systemd %1..."
MSG_IT[$MSG_INSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0029I: Creazione del file systemd %1..."

MSG_UNINSTALLING_SYSTEMD_TEMPLATE=$((SCNT++))
MSG_EN[$MSG_UNINSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0030I: Deleting systemd file %1..."
MSG_DE[$MSG_UNINSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0030I: Systemddatei %1 wird gelöscht..."
MSG_FI[$MSG_UNINSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0030I: Poistetaan systemd-tiedosto %1..."
MSG_FR[$MSG_UNINSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0030I: Suppression du fichier systemd %1..."
MSG_ZH[$MSG_UNINSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0030I: 删除systemd文件 %1..."
MSG_ES[$MSG_UNINSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0030I: Borrando el archivo systemd %1..."
MSG_IT[$MSG_UNINSTALLING_SYSTEMD_TEMPLATE]="${MSG_PRF}0030I: Eliminazione del file systemd %1..."

MSG_UPDATING_SYSTEMD=$((SCNT++))
MSG_EN[$MSG_UPDATING_SYSTEMD]="${MSG_PRF}0031I: Updating systemd configuration in %1..."
MSG_DE[$MSG_UPDATING_SYSTEMD]="${MSG_PRF}0031I: Systemd Konfigurationsdatei %1 wird angepasst..."
MSG_FI[$MSG_UPDATING_SYSTEMD]="${MSG_PRF}0031I: Päivitetään systemd-asetukset kohteessa %1..."
MSG_FR[$MSG_UPDATING_SYSTEMD]="${MSG_PRF}0031I: Mise à jour de la configuration systemd dans %1..."
MSG_ZH[$MSG_UPDATING_SYSTEMD]="${MSG_PRF}0031I: 正在更新 %1 中的systemd配置..."
MSG_ES[$MSG_UPDATING_SYSTEMD]="${MSG_PRF}0031I: Actualizando la configuración de systemd en %1..."
MSG_IT[$MSG_UPDATING_SYSTEMD]="${MSG_PRF}0031I: Aggiornamento della configurazione systemd in %1..."

MSG_SYSTEMD_ENABLED=$((SCNT++))
MSG_EN[$MSG_SYSTEMD_ENABLED]="${MSG_PRF}0032I: Systemd enabled."
MSG_DE[$MSG_SYSTEMD_ENABLED]="${MSG_PRF}0032I: Systemd eingeschaltet."
MSG_FI[$MSG_SYSTEMD_ENABLED]="${MSG_PRF}0032I: Systemd otettu käyttöön."
MSG_FR[$MSG_SYSTEMD_ENABLED]="${MSG_PRF}0032I: Systemd activé."
MSG_ZH[$MSG_SYSTEMD_ENABLED]="${MSG_PRF}0032I: systemd已启用."
MSG_ES[$MSG_SYSTEMD_ENABLED]="${MSG_PRF}0032I: Systemd activado."
MSG_IT[$MSG_SYSTEMD_ENABLED]="${MSG_PRF}0032I: Systemd attivato."

MSG_SYSTEMD_DISABLED=$((SCNT++))
MSG_EN[$MSG_SYSTEMD_DISABLED]="${MSG_PRF}0033I: $RASPIBACKUP_NAME systemd timer disabled."
MSG_DE[$MSG_SYSTEMD_DISABLED]="${MSG_PRF}0033I: $RASPIBACKUP_NAME systemd timer ausgeschaltet."
MSG_FI[$MSG_SYSTEMD_DISABLED]="${MSG_PRF}0033I: $RASPIBACKUP_NAME systemd-ajastin poistettu käytöstä."
MSG_FR[$MSG_SYSTEMD_DISABLED]="${MSG_PRF}0033I: Timer systemd de $RASPIBACKUP_NAME désactivé."
MSG_ZH[$MSG_SYSTEMD_DISABLED]="${MSG_PRF}0033I: $RASPIBACKUP_NAME systemd定时器已禁用."
MSG_ES[$MSG_SYSTEMD_DISABLED]="${MSG_PRF}0033I: Temporizador systemd de $RASPIBACKUP_NAME desactivado."
MSG_IT[$MSG_SYSTEMD_DISABLED]="${MSG_PRF}0033I: Timer systemd di $RASPIBACKUP_NAME disattivato."

MSG_TITLE=$((SCNT++))
MSG_EN[$MSG_TITLE]="$RASPIBACKUP_NAME Installation and Configuration Tool V${VERSION}"
MSG_DE[$MSG_TITLE]="$RASPIBACKUP_NAME Installations- und Konfigurations Tool V${VERSION}"
MSG_FI[$MSG_TITLE]="$RASPIBACKUP_NAME Asennus- ja määritystyökalu V${VERSION}"
MSG_FR[$MSG_TITLE]="$RASPIBACKUP_NAME Outil d'installation et de configuration V${VERSION}"
MSG_ZH[$MSG_TITLE]="$RASPIBACKUP_NAME 安装和设置工具 版本V${VERSION}"
MSG_ES[$MSG_TITLE]="Herramienta de instalación y configuración de $RASPIBACKUP_NAME V${VERSION}"
MSG_IT[$MSG_TITLE]="$RASPIBACKUP_NAME Strumento di installazione e configurazione V${VERSION}"

BUTTON_FINISH=$((SCNT++))
MSG_EN[$BUTTON_FINISH]="Finish"
MSG_DE[$BUTTON_FINISH]="Beenden"
MSG_FI[$BUTTON_FINISH]="Lopeta"
MSG_FR[$BUTTON_FINISH]="Terminer"
MSG_ZH[$BUTTON_FINISH]="完成"
MSG_ES[$BUTTON_FINISH]="Terminar"
MSG_IT[$BUTTON_FINISH]="Fine"

BUTTON_SELECT=$((SCNT++))
MSG_EN[$BUTTON_SELECT]="Select"
MSG_DE[$BUTTON_SELECT]="Auswahl"
MSG_FI[$BUTTON_SELECT]="Valitse"
MSG_FR[$BUTTON_SELECT]="Valider"
MSG_ZH[$BUTTON_SELECT]="选择"
MSG_ES[$BUTTON_SELECT]="Seleccionar"
MSG_IT[$BUTTON_SELECT]="Seleziona"

BUTTON_BACK=$((SCNT++))
MSG_EN[$BUTTON_BACK]="Back"
MSG_DE[$BUTTON_BACK]="Zurück"
MSG_FI[$BUTTON_BACK]="Takaisin"
MSG_FR[$BUTTON_BACK]="Retour"
MSG_ZH[$BUTTON_BACK]="返回"
MSG_ES[$BUTTON_BACK]="Atrás"
MSG_IT[$BUTTON_BACK]="Indietro"

SELECT_TIME=$((SCNT++))
MSG_EN[$SELECT_TIME]="Enter time of backup in format hh:mm"
MSG_DE[$SELECT_TIME]="Die Backupzeit im Format hh:mm eingeben"
MSG_FI[$SELECT_TIME]="Syötä varmuuskopioinnin kellonaika muodossa hh:mm"
MSG_FR[$SELECT_TIME]="Saisissez l'heure de la sauvegarde au format hh:mm"
MSG_ZH[$SELECT_TIME]="输入备份时间, 格式为 hh:mm"
MSG_ES[$SELECT_TIME]="Introduzca la hora de la copia de seguridad en formato hh:mm"
MSG_IT[$SELECT_TIME]="Inserire l'ora del backup nel formato hh:mm"

BUTTON_CANCEL=$((SCNT++))
MSG_EN[$BUTTON_CANCEL]="Cancel"
MSG_DE[$BUTTON_CANCEL]="Abbruch"
MSG_FI[$BUTTON_CANCEL]="Peruuta"
MSG_FR[$BUTTON_CANCEL]="Annuler"
MSG_ZH[$BUTTON_CANCEL]="取消"
MSG_ES[$BUTTON_CANCEL]="Cancelar"
MSG_IT[$BUTTON_CANCEL]="Annulla"

BUTTON_OK=$((SCNT++))
MSG_EN[$BUTTON_OK]="Ok"
MSG_DE[$BUTTON_OK]="Bestätigen"
MSG_FI[$BUTTON_OK]="OK"
MSG_FR[$BUTTON_OK]="Confirmer"
MSG_ZH[$BUTTON_OK]="确认"
MSG_ES[$BUTTON_OK]="Aceptar"
MSG_IT[$BUTTON_OK]="Ok"

MSG_QUESTION_UPDATE_CONFIG=$((SCNT++))
MSG_EN[$MSG_QUESTION_UPDATE_CONFIG]="Do you want to save the updated $RASPIBACKUP_NAME configuration now?"
MSG_DE[$MSG_QUESTION_UPDATE_CONFIG]="Soll die geänderte Konfiguration von $RASPIBACKUP_NAME jetzt gespeichert werden?"
MSG_FI[$MSG_QUESTION_UPDATE_CONFIG]="Haluatko tallentaa päivitetyt $RASPIBACKUP_NAME-asetukset nyt?"
MSG_FR[$MSG_QUESTION_UPDATE_CONFIG]="Voulez-vous enregistrer maintenant la configuration mise à jour de $RASPIBACKUP_NAME ?"
MSG_ZH[$MSG_QUESTION_UPDATE_CONFIG]="是否立即保存更新后的 $RASPIBACKUP_NAME 配置?"
MSG_ES[$MSG_QUESTION_UPDATE_CONFIG]="¿Desea guardar ahora la configuración actualizada de $RASPIBACKUP_NAME?"
MSG_IT[$MSG_QUESTION_UPDATE_CONFIG]="Salvare ora la configurazione aggiornata di $RASPIBACKUP_NAME?"

MSG_QUESTION_IGNORE_MISSING_STARTSTOP=$((SCNT++))
MSG_EN[$MSG_QUESTION_IGNORE_MISSING_STARTSTOP]="No services are stopped before the backup is started.${NL}${NL}Inconsistent backups may be created.${NL}${NL}Are you sure?"
MSG_DE[$MSG_QUESTION_IGNORE_MISSING_STARTSTOP]="Es werden keine Services vor dem Start des Backups gestoppt.${NL}${NL}Dadurch können inkonsistente Backups entstehen.${NL}${NL}Ist das beabsichtigt?"
MSG_FI[$MSG_QUESTION_IGNORE_MISSING_STARTSTOP]="Palveluita ei ole valittu pysäytettäväksi ennen varmuuskopiointia.${NL}${NL}Tämä voi johtaa varmuuskopioiden epäyhtenäisyyteen.${NL}${NL}Oletko varma?"
MSG_FR[$MSG_QUESTION_IGNORE_MISSING_STARTSTOP]="Aucun service ne sera arrêté avant le démarrage de la sauvegarde.${NL}${NL}Les sauvegardes peuvent être incohérentes.${NL}${NL}Êtes-vous sûr ?"
MSG_ZH[$MSG_QUESTION_IGNORE_MISSING_STARTSTOP]="备份前没有停止任何服务.${NL}${NL}可能会创建不一致的备份.${NL}${NL}是否继续?"
MSG_ES[$MSG_QUESTION_IGNORE_MISSING_STARTSTOP]="No se detiene ningún servicio antes de iniciar la copia de seguridad.${NL}${NL}Se pueden crear copias de seguridad inconsistentes.${NL}${NL}¿Está seguro?"
MSG_IT[$MSG_QUESTION_IGNORE_MISSING_STARTSTOP]="Non viene arrestato nessun servizio prima di avviare il backup.${NL}${NL}Possono essere creati backup incoerenti.${NL}${NL}Si è sicuri?"

MSG_QUESTION_UPDATE_CRON=$((SCNT++))
MSG_EN[$MSG_QUESTION_UPDATE_CRON]="Do you want to save the updated cron settings for $RASPIBACKUP_NAME now?"
MSG_DE[$MSG_QUESTION_UPDATE_CRON]="Soll die geänderte cron Konfiguration für $RASPIBACKUP_NAME jetzt gespeichert werden?"
MSG_FI[$MSG_QUESTION_UPDATE_CRON]="Haluatko tallentaa nyt päivitetyt cron-asetukset kohteelle $RASPIBACKUP_NAME?"
MSG_FR[$MSG_QUESTION_UPDATE_CRON]="Voulez-vous enregistrer les paramètres cron mis à jour pour $RASPIBACKUP_NAME maintenant ?"
MSG_ZH[$MSG_QUESTION_UPDATE_CRON]="是否立即保存 $RASPIBACKUP_NAME 更新后的cron设置?"
MSG_ES[$MSG_QUESTION_UPDATE_CRON]="¿Desea guardar ahora la configuración de cron actualizada para $RASPIBACKUP_NAME?"
MSG_IT[$MSG_QUESTION_UPDATE_CRON]="Salvare ora le impostazioni cron aggiornate di $RASPIBACKUP_NAME?"

MSG_QUESTION_UPDATE_SYSTEMD=$((SCNT++))
MSG_EN[$MSG_QUESTION_UPDATE_SYSTEMD]="Do you want to save the updated systemd settings for $RASPIBACKUP_NAME now?"
MSG_DE[$MSG_QUESTION_UPDATE_SYSTEMD]="Soll die geänderte systemd Konfiguration für $RASPIBACKUP_NAME jetzt gespeichert werden?"
MSG_FI[$MSG_QUESTION_UPDATE_SYSTEMD]="Haluatko tallentaa päivitetyt systemd-asetukset kohteelle $RASPIBACKUP_NAME nyt?"
MSG_FR[$MSG_QUESTION_UPDATE_SYSTEMD]="Voulez-vous enregistrer les paramètres systemd mis à jour pour $RASPIBACKUP_NAME maintenant ?"
MSG_ZH[$MSG_QUESTION_UPDATE_SYSTEMD]="是否立即保存 $RASPIBACKUP_NAME 更新后的systemd设置?"
MSG_ES[$MSG_QUESTION_UPDATE_SYSTEMD]="¿Desea guardar ahora la configuración de systemd actualizada para $RASPIBACKUP_NAME?"
MSG_IT[$MSG_QUESTION_UPDATE_SYSTEMD]="Salvare ora le impostazioni systemd aggiornate di $RASPIBACKUP_NAME?"

MSG_SEQUENCE_OK=$((SCNT++))
MSG_EN[$MSG_SEQUENCE_OK]="Stopcommands for services will be executed in following sequence. Startcommands will be executed in reverse sequence. Sequence OK?"
MSG_DE[$MSG_SEQUENCE_OK]="Stopbefehle für die Services werden in folgender Reihenfolge ausgeführt. Startbefehle werden umgekehrt ausgeführt. Ist die Reihenfolge richtig?"
MSG_FI[$MSG_SEQUENCE_OK]="Palvelut pysäytetään seuraavassa järjestyksessä ja ne käynnistetään uudelleen käänteisessä järjestyksessä. Onko järjestys OK?"
MSG_FR[$MSG_SEQUENCE_OK]="Les commandes d'arrêt pour les services seront exécutées dans l'ordre suivant. Les commandes de démarrage seront exécutées dans l'ordre inverse. L'ordre est-il correct ?"
MSG_ZH[$MSG_SEQUENCE_OK]="服务的停止命令将按以下顺序执行. 启动命令将按相反顺序执行. 顺序是否正确?"
MSG_ES[$MSG_SEQUENCE_OK]="Los comandos de parada de los servicios se ejecutarán en el siguiente orden. Los comandos de arranque se ejecutarán en orden inverso. ¿Es correcto el orden?"
MSG_IT[$MSG_SEQUENCE_OK]="I comandi di arresto dei servizi verranno eseguiti nella sequenza seguente. I comandi di avvio verranno eseguiti in sequenza inversa. Sequenza corretta?"

BUTTON_YES=$((SCNT++))
MSG_EN[$BUTTON_YES]="Yes"
MSG_DE[$BUTTON_YES]="Ja"
MSG_FI[$BUTTON_YES]="Kyllä"
MSG_FR[$BUTTON_YES]="Oui"
MSG_ZH[$BUTTON_YES]="是"
MSG_ES[$BUTTON_YES]="Sí"
MSG_IT[$BUTTON_YES]="Sì"

BUTTON_NO=$((SCNT++))
MSG_EN[$BUTTON_NO]="No"
MSG_DE[$BUTTON_NO]="Nein"
MSG_FI[$BUTTON_NO]="Ei"
MSG_FR[$BUTTON_NO]="Non"
MSG_ZH[$BUTTON_NO]="否"
MSG_ES[$BUTTON_NO]="No"
MSG_IT[$BUTTON_NO]="No"

MSG_QUESTION_UNINSTALL=$((SCNT++))
MSG_EN[$MSG_QUESTION_UNINSTALL]="Are you sure to uninstall $RASPIBACKUP_NAME ?"
MSG_DE[$MSG_QUESTION_UNINSTALL]="Soll $RASPIBACKUP_NAME wirklich deinstalliert werden ?"
MSG_FI[$MSG_QUESTION_UNINSTALL]="Haluatko varmasti poistaa $RASPIBACKUP_NAME:n asennuksen?"
MSG_FR[$MSG_QUESTION_UNINSTALL]="Êtes-vous sûr de vouloir désinstaller $RASPIBACKUP_NAME ?"
MSG_ZH[$MSG_QUESTION_UNINSTALL]="确定要卸载 $RASPIBACKUP_NAME 吗?"
MSG_ES[$MSG_QUESTION_UNINSTALL]="¿Está seguro de que desea desinstalar $RASPIBACKUP_NAME ?"
MSG_IT[$MSG_QUESTION_UNINSTALL]="Disinstallare davvero $RASPIBACKUP_NAME ?"

MSG_SCRIPT_NOT_INSTALLED=$((SCNT++))
MSG_EN[$MSG_SCRIPT_NOT_INSTALLED]="$RASPIBACKUP_NAME not installed."
MSG_DE[$MSG_SCRIPT_NOT_INSTALLED]="$RASPIBACKUP_NAME ist nicht installiert."
MSG_FI[$MSG_SCRIPT_NOT_INSTALLED]="$RASPIBACKUP_NAME ei ole asennettuna."
MSG_FR[$MSG_SCRIPT_NOT_INSTALLED]="$RASPIBACKUP_NAME n'est pas installé."
MSG_ZH[$MSG_SCRIPT_NOT_INSTALLED]="$RASPIBACKUP_NAME 尚未安装."
MSG_ES[$MSG_SCRIPT_NOT_INSTALLED]="$RASPIBACKUP_NAME no está instalado."
MSG_IT[$MSG_SCRIPT_NOT_INSTALLED]="$RASPIBACKUP_NAME non installato."

MSG_TIMER_NA=$((SCNT++))
MSG_EN[$MSG_TIMER_NA]="Weekly backup disabled."
MSG_DE[$MSG_TIMER_NA]="Wöchentliches Backup ist ausgeschaltet."
MSG_FI[$MSG_TIMER_NA]="Viikoittainen varmuuskopiointi ei ole käytössä."
MSG_FR[$MSG_TIMER_NA]="La sauvegarde hebdomadaire est désactivée."
MSG_ZH[$MSG_TIMER_NA]="每周备份已禁用."
MSG_ES[$MSG_TIMER_NA]="Copia de seguridad semanal desactivada."
MSG_IT[$MSG_TIMER_NA]="Backup settimanale disattivato."

MSG_CONFIG_NOT_INSTALLED=$((SCNT++))
MSG_EN[$MSG_CONFIG_NOT_INSTALLED]="No configuration found."
MSG_DE[$MSG_CONFIG_NOT_INSTALLED]="Keine Konfiguration gefunden."
MSG_FI[$MSG_CONFIG_NOT_INSTALLED]="Asetuksia ei löytynyt."
MSG_FR[$MSG_CONFIG_NOT_INSTALLED]="Aucune configuration trouvée."
MSG_ZH[$MSG_CONFIG_NOT_INSTALLED]="未找到配置文件."
MSG_ES[$MSG_CONFIG_NOT_INSTALLED]="No se ha encontrado ninguna configuración."
MSG_IT[$MSG_CONFIG_NOT_INSTALLED]="Nessuna configurazione trovata."

MSG_CRON_NOT_INSTALLED=$((SCNT++))
MSG_EN[$MSG_CRON_NOT_INSTALLED]="No cron configuration found."
MSG_DE[$MSG_CRON_NOT_INSTALLED]="Keine cron Konfiguration gefunden."
MSG_FI[$MSG_CRON_NOT_INSTALLED]="Cron-asetuksia ei löytynyt."
MSG_FR[$MSG_CRON_NOT_INSTALLED]="Aucune configuration cron trouvée."
MSG_ZH[$MSG_CRON_NOT_INSTALLED]="未找到cron配置."
MSG_ES[$MSG_CRON_NOT_INSTALLED]="No se ha encontrado ninguna configuración de cron."
MSG_IT[$MSG_CRON_NOT_INSTALLED]="Nessuna configurazione cron trovata."



MSG_SCRIPT_ALREADY_INSTALLED=$((SCNT++))
MSG_EN[$MSG_SCRIPT_ALREADY_INSTALLED]="$RASPIBACKUP_NAME already installed.${NL}Do you want to reinstall $RASPIBACKUP_NAME ?"
MSG_DE[$MSG_SCRIPT_ALREADY_INSTALLED]="$RASPIBACKUP_NAME ist bereits installiert.${NL}Soll die bestehende Installation überschrieben werden ?"
MSG_FI[$MSG_SCRIPT_ALREADY_INSTALLED]="$RASPIBACKUP_NAME on jo asennettu.${NL}Haluatko asentaa $RASPIBACKUP_NAME:n uudelleen?"
MSG_FR[$MSG_SCRIPT_ALREADY_INSTALLED]="$RASPIBACKUP_NAME est déjà installé.${NL}Voulez-vous écraser l'installation existante ?"
MSG_ZH[$MSG_SCRIPT_ALREADY_INSTALLED]="$RASPIBACKUP_NAME 已安装.${NL}是否重新安装$RASPIBACKUP_NAME ?"
MSG_ES[$MSG_SCRIPT_ALREADY_INSTALLED]="$RASPIBACKUP_NAME ya está instalado.${NL}¿Desea reinstalar $RASPIBACKUP_NAME ?"
MSG_IT[$MSG_SCRIPT_ALREADY_INSTALLED]="$RASPIBACKUP_NAME è già installato.${NL}Reinstallare $RASPIBACKUP_NAME ?"

MSG_INVALID_KEEP=$((SCNT++))
MSG_EN[$MSG_INVALID_KEEP]="Invalid number %1 entered. Number has to be between 1 and 52."
MSG_DE[$MSG_INVALID_KEEP]="Ungültige Zahl %1 eingegeben. Sie muss zwischen 1 und 52 liegen."
MSG_FI[$MSG_INVALID_KEEP]="Epäkelpo numero %1 syötetty. Numeron tulee olla 1:n ja 52:n väliltä."
MSG_FR[$MSG_INVALID_KEEP]="Nombre non valide %1 saisi. Il doit être compris entre 1 et 52."
MSG_ZH[$MSG_INVALID_KEEP]="输入的数字 %1 无效. 数字必须在1和52之间."
MSG_ES[$MSG_INVALID_KEEP]="Se ha introducido un número no válido %1. El número debe estar entre 1 y 52."
MSG_IT[$MSG_INVALID_KEEP]="Numero %1 non valido. Il numero deve essere compreso tra 1 e 52."

MSG_INVALID_SMART=$((SCNT++))
MSG_EN[$MSG_INVALID_SMART]="Invalid number %1 entered. Number has to be >= 0."
MSG_DE[$MSG_INVALID_SMART]="Ungültige Zahl %1 eingegeben. Sie muss >= 0 sein."
MSG_FI[$MSG_INVALID_SMART]="Epäkelpo numero %1 syötetty. Numeron tulee olla >= 0."
MSG_FR[$MSG_INVALID_SMART]="Nombre non valide %1 saisi. Il doit être >= 0."
MSG_ZH[$MSG_INVALID_SMART]="输入的数字 %1 无效. 数字必须 >= 0."
MSG_ES[$MSG_INVALID_SMART]="Se ha introducido un número no válido %1. El número debe ser >= 0."
MSG_IT[$MSG_INVALID_SMART]="Numero %1 non valido. Il numero deve essere >= 0."

MSG_INVALID_SMART_NUMBER_COUNT=$((SCNT++))
MSG_EN[$MSG_INVALID_SMART_NUMBER_COUNT]="Expect four numbers separated by spaces: daily, weekly, monthly and yearly backups."
MSG_DE[$MSG_INVALID_SMART_NUMBER_COUNT]="Vier durch Leerzeichen getrennte Zahlen werden erwartet: Tägliche, wöchentliche, monatliche und jährliche Backups."
MSG_FI[$MSG_INVALID_SMART_NUMBER_COUNT]="Vaaditaan neljä välilyönnein erotettua numeroa: päivittäinen, viikoittainen, kuukausittainen ja vuosittainen varmuuskopioiden lukumäärä."
MSG_FR[$MSG_INVALID_SMART_NUMBER_COUNT]="Quatre nombres séparés par des espaces sont attendus : sauvegardes quotidiennes, hebdomadaires, mensuelles et annuelles."
MSG_ZH[$MSG_INVALID_SMART_NUMBER_COUNT]="需要输入四个以空格分隔的数字: 每日、每周、每月和每年的备份数."
MSG_ES[$MSG_INVALID_SMART_NUMBER_COUNT]="Se esperan cuatro números separados por espacios: copias de seguridad diarias, semanales, mensuales y anuales."
MSG_IT[$MSG_INVALID_SMART_NUMBER_COUNT]="Sono attesi quattro numeri separati da spazi: backup giornalieri, settimanali, mensili e annuali."

MSG_INVALID_KEEP_NUMBER_COUNT=$((SCNT++))
MSG_EN[$MSG_INVALID_KEEP_NUMBER_COUNT]="Enter one single number only."
MSG_DE[$MSG_INVALID_KEEP_NUMBER_COUNT]="Nur eine einzige Zahl eingeben."
MSG_FI[$MSG_INVALID_KEEP_NUMBER_COUNT]="Syötä vain yksi numero."
MSG_FR[$MSG_INVALID_KEEP_NUMBER_COUNT]="Entrez un seul nombre."
MSG_ZH[$MSG_INVALID_KEEP_NUMBER_COUNT]="请仅输入一个数字."
MSG_ES[$MSG_INVALID_KEEP_NUMBER_COUNT]="Introduzca un único número."
MSG_IT[$MSG_INVALID_KEEP_NUMBER_COUNT]="Inserire un unico numero."

MSG_INVALID_TIME=$((SCNT++))
MSG_EN[$MSG_INVALID_TIME]="Invalid time '%1'. Input has to be in format hh:mm and 0<=hh<24 and 0<=mm<60."
MSG_DE[$MSG_INVALID_TIME]="Ungültige Zeit '%1'. Die Eingabe muss im Format hh:mm sein und 0<=hh<24 und 0<=mm<60."
MSG_FI[$MSG_INVALID_TIME]="Epäkelpo kellonaika '%1'. Ajan tulee olla muodossa hh:mm ja 0<=hh<24 sekä 0<=mm<60."
MSG_FR[$MSG_INVALID_TIME]="Heure non valide '%1'. L'entrée doit être au format hh:mm et 0<=hh<24 et 0<=mm<60."
MSG_ZH[$MSG_INVALID_TIME]="无效的时间 '%1'. 输入的格式必须为 hh:mm, 且 0<=hh<24, 0<=mm<60."
MSG_ES[$MSG_INVALID_TIME]="Hora no válida '%1'. La entrada debe tener el formato hh:mm con 0<=hh<24 y 0<=mm<60."
MSG_IT[$MSG_INVALID_TIME]="Ora '%1' non valida. Il formato deve essere hh:mm con 0<=hh<24 e 0<=mm<60."

MSG_RUNASROOT=$((SCNT++))
MSG_EN[$MSG_RUNASROOT]="$MYSELF has to be started as root. Try 'sudo %1%2'."
MSG_DE[$MSG_RUNASROOT]="$MYSELF muss als root gestartet werden. Benutze 'sudo %1%2'."
MSG_FI[$MSG_RUNASROOT]="$MYSELF tulee käynnistää root-oikeuksin. Käynnistä 'sudo %1%2'."
MSG_FR[$MSG_RUNASROOT]="$MYSELF doit être démarré en tant que root. Utilisez 'sudo %1%2'."
MSG_ZH[$MSG_RUNASROOT]="$MYSELF 必须以root身份启动. 请尝试 'sudo %1%2'."
MSG_ES[$MSG_RUNASROOT]="$MYSELF debe iniciarse como root. Pruebe 'sudo %1%2'."
MSG_IT[$MSG_RUNASROOT]="$MYSELF deve essere avviato come root. Provare 'sudo %1%2'."

MSG_SYSTEMD_NOT_INSTALLED=$((SCNT++))
MSG_EN[$MSG_SYSTEMD_NOT_INSTALLED]="No systemd configuration found."
MSG_DE[$MSG_SYSTEMD_NOT_INSTALLED]="Keine systemd Konfiguration gefunden."
MSG_FI[$MSG_SYSTEMD_NOT_INSTALLED]="Systemd-asetuksia ei löytynyt."
MSG_FR[$MSG_SYSTEMD_NOT_INSTALLED]="Aucune configuration systemd trouvée."
MSG_ZH[$MSG_SYSTEMD_NOT_INSTALLED]="未找到systemd配置."
MSG_ES[$MSG_SYSTEMD_NOT_INSTALLED]="No se ha encontrado ninguna configuración de systemd."
MSG_IT[$MSG_SYSTEMD_NOT_INSTALLED]="Nessuna configurazione systemd trovata."

MSG_SYSTEMD_CONFIG_ERROR=$((SCNT++))
MSG_EN[$MSG_SYSTEMD_CONFIG_ERROR]="Systemd configuration failed with RC %1."
MSG_DE[$MSG_SYSTEMD_CONFIG_ERROR]="Systemd Konfiguration fehlerhaft mit RC %1."
MSG_FI[$MSG_SYSTEMD_CONFIG_ERROR]="Systemd-asetusten määritys epäonnistui, RC %1."
MSG_FR[$MSG_SYSTEMD_CONFIG_ERROR]="La configuration systemd a échoué avec le RC %1."
MSG_ZH[$MSG_SYSTEMD_CONFIG_ERROR]="systemd配置失败, RC %1."
MSG_ES[$MSG_SYSTEMD_CONFIG_ERROR]="La configuración de systemd ha fallado con RC %1."
MSG_IT[$MSG_SYSTEMD_CONFIG_ERROR]="Configurazione systemd non riuscita con RC %1."

DESCRIPTION_COMPRESS=$((SCNT++))
MSG_EN[$DESCRIPTION_COMPRESS]="${NL}$RASPIBACKUP_NAME can compress dd and tar backups to reduce the size of the backup but this will increase backup time. \
dd uses gzip and tar can use zstd, gzip, bzip2, lzip, lzma, lzop, lz4 or xz. \
${NL}Note: There exists a configuration option DEFAULT_TAR_COMPRESSION_TOOL_OPTIONS to add additional invocation options."
MSG_DE[$DESCRIPTION_COMPRESS]="${NL}$RASPIBACKUP_NAME kann dd und tar Backups verkleinern um die Backupgröße zu reduzieren aber dadurch steigt die Backupzeit. \
dd nutzt gzip und tar kann zstd, gzip, bzip2, lzip, lzma, lzop, lz4 oder xz nutzen. \
${NL}Hinweis: Es gibt eine Konfigurationsoption DEFAULT_TAR_COMPRESSION_TOOL_OPTIONS mit der weitere Aufrufoptionen mitgegeben werden können."
MSG_FI[$DESCRIPTION_COMPRESS]="${NL}$RASPIBACKUP_NAME voi pakata dd- ja tar-varmuuskopiot pienentääkseen niiden kokoa, mutta tämä pidentää varmuuskopiointiaikaa. \
dd käyttää gzip-pakkausta ja tar voi käyttää zstd-, gzip-, bzip2-, lzip-, lzma-, lzop-, lz4- tai xz-pakkausta. \
${NL}Huom: Asetuksella DEFAULT_TAR_COMPRESSION_TOOL_OPTIONS voi antaa lisää kutsuparametreja."
MSG_FR[$DESCRIPTION_COMPRESS]="${NL}$RASPIBACKUP_NAME peut compresser les sauvegardes dd et tar pour réduire leur taille, mais cela augmente la durée de la sauvegarde. \
dd utilise gzip et tar peut utiliser zstd, gzip, bzip2, lzip, lzma, lzop, lz4 ou xz. \
${NL}Remarque: L'option de configuration DEFAULT_TAR_COMPRESSION_TOOL_OPTIONS permet d'ajouter des options d'appel supplémentaires."
MSG_ZH[$DESCRIPTION_COMPRESS]="${NL}$RASPIBACKUP_NAME 可以压缩dd和tar备份以减小备份大小, 但会增加备份时间. \
dd使用gzip, tar可以使用zstd、gzip、bzip2、lzip、lzma、lzop、lz4或xz. \
${NL}注意: 可以通过配置选项DEFAULT_TAR_COMPRESSION_TOOL_OPTIONS添加额外的调用参数."
MSG_ES[$DESCRIPTION_COMPRESS]="${NL}$RASPIBACKUP_NAME puede comprimir las copias de seguridad dd y tar para reducir su tamaño, pero esto aumenta la duración de la copia de seguridad. \
dd usa gzip y tar puede usar zstd, gzip, bzip2, lzip, lzma, lzop, lz4 o xz. \
${NL}Nota: Existe la opción de configuración DEFAULT_TAR_COMPRESSION_TOOL_OPTIONS para añadir opciones de llamada adicionales."
MSG_IT[$DESCRIPTION_COMPRESS]="${NL}$RASPIBACKUP_NAME può comprimere i backup dd e tar per ridurne la dimensione, ma questo aumenta la durata del backup. \
dd usa gzip e tar può usare zstd, gzip, bzip2, lzip, lzma, lzop, lz4 o xz. \
${NL}Nota: Esiste l'opzione di configurazione DEFAULT_TAR_COMPRESSION_TOOL_OPTIONS per aggiungere ulteriori opzioni di invocazione."

DESCRIPTION_CRON=$((SCNT++))
MSG_EN[$DESCRIPTION_CRON]="${NL}$RASPIBACKUP_NAME should be started on a regular base when the initial configuration and backup and restore testing was done. \
Configure the backup to be created daily or weekly. For other backup intervals you have to modify /etc/cron.d/raspiBackup manually."
MSG_DE[$DESCRIPTION_CRON]="${NL}$RASPIBACKUP_NAME sollte regelmäßig gestartet werden wenn die initiale Konfiguration sowie Backup und Restore Tests beendet sind. \
Konfiguriere den Backup täglich oder wöchentlich zu erstellen. Für andere Intervalle muss die Datei /etc/cron.d/raspiBackup manuell geändert werden."
MSG_FI[$DESCRIPTION_CRON]="${NL}$RASPIBACKUP_NAME tulisi ajaa säännöllisesti, kun alkuasetukset sekä varmuuskopioinnin ja palautuksen testaus on tehty. \
Ajasta varmuuskopiointi päivittäiseksi tai viikoittaiseksi. Muita varmuuskopioinnin aikavälejä varten tulee muokata tiedostoa /etc/cron.d/raspiBackup manuaalisesti."
MSG_FR[$DESCRIPTION_CRON]="${NL}$RASPIBACKUP_NAME doit être démarré régulièrement lorsque les premiers tests de configuration, de sauvegarde et de restauration sont terminés. \
Configurez la sauvegarde à exécuter quotidiennement ou hebdomadairement. Pour d'autres intervalles de sauvegardes vous devez modifier manuellement le fichier /etc/cron.d/raspiBackup ."
MSG_ZH[$DESCRIPTION_CRON]="${NL}完成初始配置以及备份和恢复测试后, 应定期启动 $RASPIBACKUP_NAME. \
配置每天或每周创建备份。对于其他备份间隔，您必须手动修改/etc/cron.d/raspiBackup."
MSG_ES[$DESCRIPTION_CRON]="${NL}$RASPIBACKUP_NAME debería ejecutarse de forma periódica una vez realizadas la configuración inicial y las pruebas de copia de seguridad y restauración. \
Configure la copia de seguridad para que se cree diaria o semanalmente. Para otros intervalos debe modificar manualmente /etc/cron.d/raspiBackup."
MSG_IT[$DESCRIPTION_CRON]="${NL}$RASPIBACKUP_NAME dovrebbe essere avviato regolarmente dopo aver completato la configurazione iniziale e i test di backup e ripristino. \
Configurare il backup in modo che venga creato ogni giorno o ogni settimana. Per altri intervalli di backup è necessario modificare manualmente /etc/cron.d/raspiBackup."

DESCRIPTION_SYSTEMD=$((SCNT++))
MSG_EN[$DESCRIPTION_SYSTEMD]="${NL}$RASPIBACKUP_NAME should be started on a regular base when the initial configuration and backup and restore testing was done. \
Configure the backup to be created daily or weekly. For other backup intervals you have to modify /etc/systemd/system/raspiBackup.timer manually."
MSG_DE[$DESCRIPTION_SYSTEMD]="${NL}$RASPIBACKUP_NAME sollte regelmäßig gestartet werden wenn die initiale Konfiguration sowie Backup und Restore Tests beendet sind. \
Konfiguriere den Backup täglich oder wöchentlich zu erstellen. Für andere Intervalle muss die Datei /etc/systemd/system/raspiBackup.timer manuell geändert werden."
MSG_FI[$DESCRIPTION_SYSTEMD]="${NL}$RASPIBACKUP_NAME tulisi käynnistää säännöllisesti, kun alkuasetukset sekä varmuuskopioinnin ja palautuksen testaus on tehty. \
Määritä varmuuskopio luotavaksi päivittäin tai viikoittain. Muita varmuuskopiointivälejä varten tiedostoa /etc/systemd/system/raspiBackup.timer on muokattava manuaalisesti."
MSG_FR[$DESCRIPTION_SYSTEMD]="${NL}$RASPIBACKUP_NAME doit être démarré régulièrement lorsque les premiers tests de configuration, de sauvegarde et de restauration sont terminés. \
Configurez la sauvegarde à exécuter quotidiennement ou hebdomadairement. Pour d'autres intervalles de sauvegardes vous devez modifier manuellement le fichier /etc/systemd/system/raspiBackup.timer ."
MSG_ZH[$DESCRIPTION_SYSTEMD]="${NL}完成初始配置以及备份和恢复测试后, 应定期启动 $RASPIBACKUP_NAME. \
配置每天或每周创建备份。对于其他备份间隔，您必须手动修改/etc/systemd/system/raspiBackup.timer."
MSG_ES[$DESCRIPTION_SYSTEMD]="${NL}$RASPIBACKUP_NAME debería ejecutarse de forma periódica una vez realizadas la configuración inicial y las pruebas de copia de seguridad y restauración. \
Configure la copia de seguridad para que se cree diaria o semanalmente. Para otros intervalos debe modificar manualmente /etc/systemd/system/raspiBackup.timer."
MSG_IT[$DESCRIPTION_SYSTEMD]="${NL}$RASPIBACKUP_NAME dovrebbe essere avviato regolarmente dopo aver completato la configurazione iniziale e i test di backup e ripristino. \
Configurare il backup in modo che venga creato ogni giorno o ogni settimana. Per altri intervalli di backup è necessario modificare manualmente /etc/systemd/system/raspiBackup.timer."

DESCRIPTION_SMARTMODE=$((SCNT++))
MSG_EN[$DESCRIPTION_SMARTMODE]="${NL}There exist two different ways to define the number of backups. Just by defining the maximum number of backups to keep or \
by using the smart backup strategy. See https://framps.github.io/raspiBackupDoc/smart-recycle for details about the strategy."
MSG_DE[$DESCRIPTION_SMARTMODE]="${NL}Es gibt grundsätzlich zwei Methoden, die Anzahl der vorzuhaltenden Backups festzulegen. Dies erfolgt entweder durch die Definition der maximalen Anzahl oder durch Verwendung der intelligenten Backupstrategie. \
Eine Detailbeschreibung der Strategie befindet sich auf https://framps.github.io/raspiBackupDoc/smart-recycle."
MSG_FI[$DESCRIPTION_SMARTMODE]="${NL}Voit määrittää säilytettävien varmuuskopioiden lukumäärän joko määrittämällä säilytettävien varmuuskopioiden maksimimäärän tai \
käyttämällä älykästä varmuuskopiointia.${NL}Katso lisätietoa osoitteesta https://framps.github.io/raspiBackupDoc/smart-recycle."
MSG_FR[$DESCRIPTION_SMARTMODE]="${NL}Il existe deux méthodes pour définir le nombre de sauvegardes à conserver : SIMPLE ou INTELLIGENTE. Cela se fait soit en définissant un nombre maximum, soit en utilisant la stratégie de sauvegarde intelligente. \
Une description détaillée de la stratégie est disponible sur https://framps.github.io/raspiBackupDoc/smart-recycle."
MSG_ZH[$DESCRIPTION_SMARTMODE]="${NL}当前有两种方法定义备份数量:仅定义要保留的最大备份数, 或者使用智能备份策略. 策略详情见 \
${NL}https://framps.github.io/raspiBackupDoc/smart-recycle."
MSG_ES[$DESCRIPTION_SMARTMODE]="${NL}Existen dos formas de definir el número de copias de seguridad: indicando el número máximo de copias de seguridad que se conservan o \
usando la estrategia inteligente de copias de seguridad. Consulte https://framps.github.io/raspiBackupDoc/smart-recycle para más detalles sobre la estrategia."
MSG_IT[$DESCRIPTION_SMARTMODE]="${NL}Esistono due modi diversi per definire il numero di backup: definendo semplicemente il numero massimo di backup da conservare oppure \
usando la strategia di backup intelligente. Vedere https://framps.github.io/raspiBackupDoc/smart-recycle per i dettagli sulla strategia."

DESCRIPTION_MESSAGEDETAIL=$((SCNT++))
MSG_EN[$DESCRIPTION_MESSAGEDETAIL]="${NL}$RASPIBACKUP_NAME can either be very verbose or just write important messages. \
Usually it makes sense to turn all on when installing $RASPIBACKUP_NAME the first time. Later on you can change it to write important messages only."
MSG_DE[$DESCRIPTION_MESSAGEDETAIL]="${NL}$RASPIBACKUP_NAME kann viele Meldungen schreiben oder nur die Wichtigsten. \
Es macht Sinn alle beim ersten Installieren von $RASPIBACKUP_NAME anzuschalten. Später können sie auf die Wichtigsten reduziert werden."
MSG_FI[$DESCRIPTION_MESSAGEDETAIL]="${NL}$RASPIBACKUP_NAME voi joko kirjoittaa yksityiskohtaiset tai vain tärkeät viestit. \
Yleensä ensimmäisen $RASPIBACKUP_NAME-asennuksen jälkeen yksityiskohtaiset viestit on hyvä näyttää. Voit myöhemmin valita kirjoitettavaksi vain tärkeät viestit."
MSG_FR[$DESCRIPTION_MESSAGEDETAIL]="${NL}$RASPIBACKUP_NAME peut écrire de nombreux messages ou seulement les plus importants. \
Il est logique de les activer tous lors de la première installation de $RASPIBACKUP_NAME. Plus tard, ils peuvent être réduits aux plus importants."
MSG_ZH[$DESCRIPTION_MESSAGEDETAIL]="${NL}$RASPIBACKUP_NAME 可以输出非常详细的信息, 也可以只输出重要信息. \
通常在首次安装 $RASPIBACKUP_NAME 时开启所有信息是有意义的, 之后可以切换为只输出重要信息."
MSG_ES[$DESCRIPTION_MESSAGEDETAIL]="${NL}$RASPIBACKUP_NAME puede mostrar muchos mensajes o solo los importantes. \
Normalmente tiene sentido activar todos al instalar $RASPIBACKUP_NAME por primera vez. Más adelante se puede cambiar para mostrar solo los mensajes importantes."
MSG_IT[$DESCRIPTION_MESSAGEDETAIL]="${NL}$RASPIBACKUP_NAME può essere molto dettagliato oppure scrivere solo i messaggi importanti. \
Di solito ha senso attivare tutti i messaggi quando si installa $RASPIBACKUP_NAME per la prima volta. In seguito è possibile modificarlo per scrivere solo i messaggi importanti."

DESCRIPTION_STARTSTOP=$((SCNT++))
MSG_EN[$DESCRIPTION_STARTSTOP]="${NL}Before and after creating a backup important services should be stopped and started. Add the required services separated by a space which should be stopped in the correct order. \
The services will be started in reverse order when backup finished. For further details see https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_DE[$DESCRIPTION_STARTSTOP]="${NL}Vor und nach einem Backup sollten immer alle wichtigen Services gestoppt und gestartet werden. Dazu müssen die notwendigen Services die gestoppt werden sollen getrennt durch Leerzeichen in der richtigen Reihenfolge eingegeben werden. \
In umgekehrter Reihenfolge werden die Services nach dem Backup wieder gestartet. Weitere Details finden sich auf https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_FI[$DESCRIPTION_STARTSTOP]="${NL}Tärkeät palvelut tulisi pysäyttää varmuuskopioinnin ajaksi. Lisää pysäytettävät palvelut välilyönnillä erotettuna pysäytysjärjestyksessä. \
Palvelut käynnistetään käänteisessä järjestyksessä varmuuskopioinnin päättyessä. Lisätietoa löydät osoitteesta https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_FR[$DESCRIPTION_STARTSTOP]="${NL}Avant et après une sauvegarde, tous les services importants doivent toujours être arrêtés et démarrés. Pour ce faire, les services nécessaires qui doivent être arrêtés doivent être saisis dans le bon ordre, séparés par des espaces. \
Les services sont redémarrés dans l'ordre inverse après la sauvegarde. Vous trouverez plus de détails sur https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_ZH[$DESCRIPTION_STARTSTOP]="${NL}创建备份之前应停止重要服务, 备份之后再启动这些服务. 按正确的停止顺序添加所需的服务, 多个服务用空格分隔. \
备份完成后, 这些服务将按相反顺序启动. 详情见 https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_ES[$DESCRIPTION_STARTSTOP]="${NL}Antes y después de crear una copia de seguridad se deben detener e iniciar los servicios importantes. Añada, separados por un espacio y en el orden correcto, los servicios que deben detenerse. \
Los servicios se iniciarán en orden inverso al finalizar la copia de seguridad. Para más detalles consulte https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_IT[$DESCRIPTION_STARTSTOP]="${NL}Prima e dopo la creazione di un backup i servizi importanti dovrebbero essere arrestati e avviati. Aggiungere, separati da uno spazio e nell'ordine corretto, i servizi che devono essere arrestati. \
I servizi verranno avviati in ordine inverso al termine del backup. Per ulteriori dettagli vedere https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."

DESCRIPTION_STARTSTOP_SEQUENCE=$((SCNT++))
MSG_EN[$DESCRIPTION_STARTSTOP_SEQUENCE]="${NL}Select step by step every service which should be stopped first, second, third and so on and confirm every single service with <Ok> until there is no service any more. \
Actual sequence is displayed top down. \
For further details see https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_DE[$DESCRIPTION_STARTSTOP_SEQUENCE]="${NL}Wähle der Reihe nach die Services aus wie sie vor dem Backup gestoppt werden sollen und bestätige jeden einzelnen Service mit <Bestätigen> bis keine Services mehr angezeigt werden. \
Die aktuelle Reihenfolge wird von oben nach unten angezeigt. \
Weitere Details finden sich auf https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_FI[$DESCRIPTION_STARTSTOP_SEQUENCE]="${NL}Valitse pysäytettävät palvelut yksi kerrallaan painaen <OK>, kunnes listalla ei ole palveluita. \
Toteutuva järjestys näytetään ylhäältä alas. \
${NL}Lisätietoja näet osoitteesta https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_FR[$DESCRIPTION_STARTSTOP_SEQUENCE]="${NL}Sélectionnez les services les uns après les autres dans l'ordre dans lequel ils doivent être arrêtés avant la sauvegarde et confirmez chaque service individuel avec <Confirmer> jusqu'à ce qu'aucun autre service ne s'affiche. \
L'ordre en cours est affiché de haut en bas. \
Vous trouverez plus de détails sur https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_ZH[$DESCRIPTION_STARTSTOP_SEQUENCE]="${NL}逐个选择应第一个、第二个、第三个……停止的服务, 每选择一个服务都用<Ok>确认, 直到没有剩余的服务为止. \
当前顺序自上而下显示. \
${NL}详情见 https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_ES[$DESCRIPTION_STARTSTOP_SEQUENCE]="${NL}Seleccione paso a paso cada servicio que debe detenerse en primer, segundo, tercer lugar, etc. y confirme cada servicio con <Aceptar> hasta que no quede ningún servicio. \
El orden actual se muestra de arriba abajo. \
Para más detalles consulte https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."
MSG_IT[$DESCRIPTION_STARTSTOP_SEQUENCE]="${NL}Selezionare passo dopo passo il servizio da arrestare per primo, secondo, terzo e così via e confermare ogni singolo servizio con <Ok> finché non rimangono più servizi. \
La sequenza attuale è mostrata dall'alto verso il basso. \
Per ulteriori dettagli vedere https://framps.github.io/raspiBackupDoc/faq#18-which-services-must-be-stopped-before-the-backup-and-then-restarted."

DESCRIPTION_STARTSTOP_SERVICES=$((SCNT++))
MSG_EN[$DESCRIPTION_STARTSTOP_SERVICES]="${NL}Select all services in sequence how they should be stopped before the backup starts. \
Current sequence is displayed. \
They will be started in reverse sequence again when the backup finished."
MSG_DE[$DESCRIPTION_STARTSTOP_SERVICES]="${NL}Wähle alle wichtigen Services aus die vor dem Backup gestoppt werden sollen. \
Sie werden wieder in umgekehrter Reihenfolge gestartet wenn der Backup beendet wurde."
MSG_FI[$DESCRIPTION_STARTSTOP_SERVICES]="${NL}Palvelut pysäytetään ennen varmuuskopiointia siinä järjestyksessä, jossa valitset ne. \
Listalla näytetään nykyinen järjestys. \
Palvelut käynnistetään käänteisessä järjestyksessä varmuuskopioinnin päättyessä."
MSG_FR[$DESCRIPTION_STARTSTOP_SERVICES]="${NL}Sélectionnez tous les services dans l'ordre dans lequel ils doivent être arrêtés avant la sauvegarde. \
La séquence en cours est affichée. \
Ils sont redémarrés dans l'ordre inverse lorsque la sauvegarde est terminée."
MSG_ZH[$DESCRIPTION_STARTSTOP_SERVICES]="${NL}按顺序选择备份开始前应停止的所有服务. \
当前顺序已显示. \
备份完成后, 这些服务会按相反顺序重新启动."
MSG_ES[$DESCRIPTION_STARTSTOP_SERVICES]="${NL}Seleccione todos los servicios en el orden en que deben detenerse antes de iniciar la copia de seguridad. \
Se muestra el orden actual. \
Se volverán a iniciar en orden inverso al finalizar la copia de seguridad."
MSG_IT[$DESCRIPTION_STARTSTOP_SERVICES]="${NL}Selezionare tutti i servizi nella sequenza in cui devono essere arrestati prima dell'avvio del backup. \
Viene mostrata la sequenza attuale. \
Verranno riavviati in sequenza inversa al termine del backup."

DESCRIPTION_PARTITIONS=$((SCNT++))
MSG_EN[$DESCRIPTION_PARTITIONS]="${NL}Select all partitions which should be included in the backup. \
${NL}${NL}Note: The first two partitions have to be selected all the time."
MSG_DE[$DESCRIPTION_PARTITIONS]="${NL}Wähle alle Partitionen aus die im Backup enthalten sein sollen. \
${NL}${NL}Hinweis: Die ersten beiden Partitionen müssen immer ausgewählt werden."
MSG_FI[$DESCRIPTION_PARTITIONS]="${NL}Valitse kaikki varmuuskopioitavat osiot. \
${NL}${NL}Huom: Kaksi ensimmäistä osiota tulee olla aina valittuna."
MSG_FR[$DESCRIPTION_PARTITIONS]="${NL}Sélectionnez toutes les partitions qui doivent être incluses dans la sauvegarde. \
${NL}${NL}Remarque : les deux premières partitions doivent toujours être sélectionnées."
MSG_ZH[$DESCRIPTION_PARTITIONS]="${NL}选择所有需要备份的分区. \
${NL}${NL}注意: 前两个分区必须始终被选中."
MSG_ES[$DESCRIPTION_PARTITIONS]="${NL}Seleccione todas las particiones que deben incluirse en la copia de seguridad. \
${NL}${NL}Nota: Las dos primeras particiones deben estar siempre seleccionadas."
MSG_IT[$DESCRIPTION_PARTITIONS]="${NL}Selezionare tutte le partizioni da includere nel backup. \
${NL}${NL}Nota: Le prime due partizioni devono essere sempre selezionate."

DESCRIPTION_LANGUAGE=$((SCNT++))
MSG_EN[$DESCRIPTION_LANGUAGE]="${NL}$RASPIBACKUP_NAME and this installer support following languages as of now. Default language is the system language.\
${NL}${NL}Any help to add another language is welcome."
MSG_DE[$DESCRIPTION_LANGUAGE]="${NL}$RASPIBACKUP_NAME und dieser Installer unterstützen momentan folgende Sprachen. Standardsprache ist die Systemsprache.\
${NL}${NL}Jede Hilfe eine weitere Sprache dazuzubringen ist herzlich willkommen."
MSG_FI[$DESCRIPTION_LANGUAGE]="${NL}$RASPIBACKUP_NAME ja tämä asennustyökalu tukevat tällä hetkellä ${NL}alla lueteltuja kieliä. Oletuksena on järjestelmän kieli.\
${NL}${NL}Apu muiden kielien lisäämiseen on tervetullut."
MSG_FR[$DESCRIPTION_LANGUAGE]="${NL}$RASPIBACKUP_NAME et ce programme d'installation prennent actuellement en charge les langues suivantes. La langue par défaut est la langue du système.\
${NL}${NL}Toute aide pour ajouter une autre langue est la bienvenue."
MSG_ZH[$DESCRIPTION_LANGUAGE]="${NL}$RASPIBACKUP_NAME 和本安装程序目前支持下列语言. 默认语言为系统语言.\
${NL}${NL}欢迎帮助添加其他语言."
MSG_ES[$DESCRIPTION_LANGUAGE]="${NL}$RASPIBACKUP_NAME y este instalador admiten actualmente los siguientes idiomas. El idioma predeterminado es el idioma del sistema.\
${NL}${NL}Cualquier ayuda para añadir otro idioma es bienvenida."
MSG_IT[$DESCRIPTION_LANGUAGE]="${NL}$RASPIBACKUP_NAME e questo programma di installazione supportano attualmente le seguenti lingue. La lingua predefinita è la lingua del sistema.\
${NL}${NL}Qualsiasi aiuto per aggiungere un'altra lingua è benvenuto."

DESCRIPTION_KEEP=$((SCNT++))
MSG_EN[$DESCRIPTION_KEEP]="${NL}Enter number of backups to keep. Number has to be between 1 and 52."
MSG_DE[$DESCRIPTION_KEEP]="${NL}Gib die Anzahl der Backups ein, die aufbewahrt werden sollen. Die Zahl muss zwischen 1 und 52 liegen."
MSG_FI[$DESCRIPTION_KEEP]="${NL}Syötä säilytettävien varmuuskopioiden lukumäärä. Numeron tulee olla 1:n ja 52:n väliltä."
MSG_FR[$DESCRIPTION_KEEP]="${NL}Entrez le nombre de sauvegardes à conserver. Le nombre doit être compris entre 1 et 52."
MSG_ZH[$DESCRIPTION_KEEP]="${NL}输入要保留的备份数. 数字必须在1和52之间."
MSG_ES[$DESCRIPTION_KEEP]="${NL}Introduzca el número de copias de seguridad que desea conservar. El número debe estar entre 1 y 52."
MSG_IT[$DESCRIPTION_KEEP]="${NL}Inserire il numero di backup da conservare. Il numero deve essere compreso tra 1 e 52."

DESCRIPTION_SMART=$((SCNT++))
MSG_EN[$DESCRIPTION_SMART]="${NL}Enter four numbers separated by spaces to define the smart recycle backup strategy parameters. The numbers define how many daily, weekly, monthly and yearly backups are kept. \
For details about the backup strategy see https://framps.github.io/raspiBackupDoc/backup-options#smartrecycleoptions-smartrecycle-options."
MSG_DE[$DESCRIPTION_SMART]="${NL}Gib mit vier durch Leerzeichen getrennten Zahlen die Parameter für die intelligente Rotationsstrategie ein. Die Zahlen definieren wie viele tägliche, wöchentliche, monatliche und jährliche Backups vorgehalten werden. \
Details zur Backupstrategie können auf https://framps.github.io/raspiBackupDoc/backup-options#smartrecycleoptions-smartrecycle-options nachgelesen werden."
MSG_FI[$DESCRIPTION_SMART]="${NL}Syötä neljä välilyönnein erotettua numeroa määrittääksesi älykkään varmuuskopioinnin parametrit. Numerot määrittävät kuinka monta päivittäistä, viikoittaista, kuukausittaista ja vuosittaista varmuuskopiota säilytetään. \
Lisätietoa löydät osoitteesta https://framps.github.io/raspiBackupDoc/backup-options#smartrecycleoptions-smartrecycle-options."
MSG_FR[$DESCRIPTION_SMART]="${NL}Saisissez les paramètres de la stratégie intelligente avec quatre nombres séparés par des espaces. Les nombres définissent combien de sauvegardes quotidiennes, hebdomadaires, mensuelles et annuelles sont conservées. \
Des détails sur la stratégie de sauvegarde sont disponibles sur https://framps.github.io/raspiBackupDoc/backup-options#smartrecycleoptions-smartrecycle-options."
MSG_ZH[$DESCRIPTION_SMART]="${NL}输入四个以空格分隔的数字来定义智能备份策略的参数. 这些数字分别定义保留多少个每日、每周、每月和每年的备份. \
备份策略详情见 https://framps.github.io/raspiBackupDoc/backup-options#smartrecycleoptions-smartrecycle-options."
MSG_ES[$DESCRIPTION_SMART]="${NL}Introduzca cuatro números separados por espacios para definir los parámetros de la estrategia inteligente de copias de seguridad. Los números definen cuántas copias de seguridad diarias, semanales, mensuales y anuales se conservan. \
Para más detalles sobre la estrategia consulte https://framps.github.io/raspiBackupDoc/backup-options#smartrecycleoptions-smartrecycle-options."
MSG_IT[$DESCRIPTION_SMART]="${NL}Inserire quattro numeri separati da spazi per definire i parametri della strategia di backup smart recycle. I numeri definiscono quanti backup giornalieri, settimanali, mensili e annuali vengono conservati. \
Per i dettagli sulla strategia di backup vedere https://framps.github.io/raspiBackupDoc/backup-options#smartrecycleoptions-smartrecycle-options."

DESCRIPTION_ERROR=$((SCNT++))
MSG_EN[$DESCRIPTION_ERROR]="Unrecoverable error occurred. Check logfile $LOG_FILE."
MSG_DE[$DESCRIPTION_ERROR]="Ein nicht behebbarer Fehler ist aufgetreten. Siehe Logdatei $LOG_FILE."
MSG_FI[$DESCRIPTION_ERROR]="Tapahtui korjaamaton virhe. Tarkista lokitiedosto $LOG_FILE."
MSG_FR[$DESCRIPTION_ERROR]="Une erreur irrécupérable s'est produite. Voir le fichier journal $LOG_FILE."
MSG_ZH[$DESCRIPTION_ERROR]="发生了无法恢复的错误. 请检查日志文件 $LOG_FILE."
MSG_ES[$DESCRIPTION_ERROR]="Se ha producido un error irrecuperable. Revise el archivo de registro $LOG_FILE."
MSG_IT[$DESCRIPTION_ERROR]="Si è verificato un errore irreversibile. Controllare il file di log $LOG_FILE."

DESCRIPTION_CLONE_DEVICE=$((SCNT++))
MSG_EN[$DESCRIPTION_CLONE_DEVICE]="${NL}Define a clone device and one PARTUUID. \
${NL}${NL}Examples: \
${NL}/dev/sdb ef429bca-01 \
${NL}/dev/mmcblk1 ef429bca-02 \
${NL}/dev/nvme0n1 8a852566-5f18-416a-9639-bcfd1f674054"
MSG_DE[$DESCRIPTION_CLONE_DEVICE]="${NL}Definiere ein Clonegerät und eine PARTUUID. \
${NL}${NL}Beispiele: \
${NL}/dev/sdb ef429bca-01 \
${NL}/dev/mmcblk1 ef429bca-02 \
${NL}/dev/nvme0n1 8a852566-5f18-416a-9639-bcfd1f674054"
MSG_FI[$DESCRIPTION_CLONE_DEVICE]="${NL}Määritä kloonauslaite ja yksi PARTUUID. \
${NL}${NL}Esimerkkejä: \
${NL}/dev/sdb ef429bca-01 \
${NL}/dev/mmcblk1 ef429bca-02 \
${NL}/dev/nvme0n1 8a852566-5f18-416a-9639-bcfd1f674054"
MSG_FR[$DESCRIPTION_CLONE_DEVICE]="${NL}Définissez un périphérique de clonage et une PARTUUID. \
${NL}${NL}Exemples : \
${NL}/dev/sdb ef429bca-01 \
${NL}/dev/mmcblk1 ef429bca-02 \
${NL}/dev/nvme0n1 8a852566-5f18-416a-9639-bcfd1f674054"
MSG_ZH[$DESCRIPTION_CLONE_DEVICE]="${NL}定义一个克隆设备和一个PARTUUID. \
${NL}${NL}示例: \
${NL}/dev/sdb ef429bca-01 \
${NL}/dev/mmcblk1 ef429bca-02 \
${NL}/dev/nvme0n1 8a852566-5f18-416a-9639-bcfd1f674054"
MSG_ES[$DESCRIPTION_CLONE_DEVICE]="${NL}Defina un dispositivo de clonación y una PARTUUID. \
${NL}${NL}Ejemplos: \
${NL}/dev/sdb ef429bca-01 \
${NL}/dev/mmcblk1 ef429bca-02 \
${NL}/dev/nvme0n1 8a852566-5f18-416a-9639-bcfd1f674054"
MSG_IT[$DESCRIPTION_CLONE_DEVICE]="${NL}Definire un dispositivo di clonazione e una PARTUUID. \
${NL}${NL}Esempi: \
${NL}/dev/sdb ef429bca-01 \
${NL}/dev/mmcblk1 ef429bca-02 \
${NL}/dev/nvme0n1 8a852566-5f18-416a-9639-bcfd1f674054"

DESCRIPTION_BACKUPPATH=$((SCNT++))
MSG_EN[$DESCRIPTION_BACKUPPATH]="${NL}On the backup path a partition has to be mounted which is used by $FILE_TO_INSTALL to store the backups. \
This can be a local partition or a mounted remote partition."
MSG_DE[$DESCRIPTION_BACKUPPATH]="${NL}Am Backuppfad muss eine Partition gemounted sein auf welcher $FILE_TO_INSTALL die Backups ablegt. \
Das kann eine lokale Partition oder eine remote gemountete Partition."
MSG_FI[$DESCRIPTION_BACKUPPATH]="${NL}Sijainti, johon $FILE_TO_INSTALL:n varmuuskopiot tallennetaan, tulee olla otettuna käyttöön. \
Sijainti voi olla otettu käyttöön joko paikallisesti tai etänä."
MSG_FR[$DESCRIPTION_BACKUPPATH]="${NL}Sur le chemin de sauvegarde, une partition doit être montée, que $FILE_TO_INSTALL utilise pour stocker les sauvegardes. \
Cela peut être une partition locale ou une partition distante montée (ex : samba)."
MSG_ZH[$DESCRIPTION_BACKUPPATH]="${NL}在备份路径必须挂载一个分区，用来为$FILE_TO_INSTALL存储备份文件. \
可以是本地分区, 也可以是挂载的远程分区."
MSG_ES[$DESCRIPTION_BACKUPPATH]="${NL}En la ruta de copia de seguridad debe estar montada una partición que $FILE_TO_INSTALL usa para guardar las copias de seguridad. \
Puede ser una partición local o una partición remota montada."
MSG_IT[$DESCRIPTION_BACKUPPATH]="${NL}Sul percorso di backup deve essere montata una partizione che $FILE_TO_INSTALL usa per memorizzare i backup. \
Può essere una partizione locale o una partizione remota montata."

DESCRIPTION_BACKUPMODE=$((SCNT++))
MSG_EN[$DESCRIPTION_BACKUPMODE]="${NL}Preferred mode is the normal backup mode. If you need to save more than two partitions with tar or rsync use the partition oriented mode. \
Use normal mode and dd backup if you need a dd backup. Default is to backup the first two partitions only but it's possible to add any additional partition."
MSG_DE[$DESCRIPTION_BACKUPMODE]="${NL}Empfohlener Modus ist der normale Backup Modus. Wenn allerdings mehr als zwei Partitionen gesichert werden sollen mit tar oder rsync ist der paritionsorientiert Modus zu wählen. \
Den normalen Modus muss man aber wählen wenn man ein dd Backup haben möchte. Standard ist nur die ersten beiden Partitionen zu sichern aber es kann jede weitere Partition dazugefügt werden."
MSG_FI[$DESCRIPTION_BACKUPMODE]="${NL}Oletuksena on suositeltu normaali varmuuskopiointitila, jolloin kaksi ensimmäistä osiota varmuuskopioidaan. Jos haluat varmuuskopioida useamman kuin kaksi osiota käyttäen tar:ia tai rsync:iä, käytä jälkimmäistä, osio-orientoitua tilaa. \
Käytä normaalia tilaa ja dd-varmuuskopiointia, jos haluat dd-varmuuskopion. Lisäosioita on kuitenkin mahdollista lisätä."
MSG_FR[$DESCRIPTION_BACKUPMODE]="${NL}Le mode recommandé est le mode de sauvegarde normal. Cependant, si plus de deux partitions doivent être sauvegardées avec tar ou rsync, le mode orienté partition doit être sélectionné. \
Vous devez choisir le mode normal si vous souhaitez une sauvegarde dd. Par défaut, seules les deux premières partitions sont sauvegardées, mais toute partition supplémentaire peut être ajoutée."
MSG_ZH[$DESCRIPTION_BACKUPMODE]="${NL}预设的是常规备份模式, 若想用tar 或rsync备份2个以上分区，请选择分区导向模式. \
如需dd备份, 请使用常规模式和dd备份. 默认只备份前两个分区, 但可以添加任意其他分区."
MSG_ES[$DESCRIPTION_BACKUPMODE]="${NL}El modo preferido es el modo normal. Si necesita guardar más de dos particiones con tar o rsync use el modo orientado a particiones. \
Use el modo normal y una copia de seguridad dd si necesita una copia de seguridad dd. De forma predeterminada solo se guardan las dos primeras particiones, pero es posible añadir cualquier otra partición."
MSG_IT[$DESCRIPTION_BACKUPMODE]="${NL}La modalità preferita è la modalità di backup normale. Se è necessario salvare più di due partizioni con tar o rsync, usare la modalità orientata alle partizioni. \
Usare la modalità normale e il backup dd se serve un backup dd. Per impostazione predefinita vengono salvate solo le prime due partizioni, ma è possibile aggiungere qualsiasi altra partizione."

DESCRIPTION_BACKUPTYPE=$((SCNT++))
MSG_EN[$DESCRIPTION_BACKUPTYPE]="${NL}rsync is the suggested backuptype because when using hardlinks from EXT3/4 filesystem it's fast because only changed or new files will be saved. \
tar should be used if the backup filesystem is no EXT3/4, e.g a remote mounted samba share. Don't use a FAT32 filesystem because the maximum filesize is 4GB. \
dd should be used if you want to restore the backup on a Windows OS. \
dd and tar backups can be compressed. \
For further details about backup type see${NL}https://framps.github.io/raspiBackupDoc/backup-types."
MSG_DE[$DESCRIPTION_BACKUPTYPE]="${NL}rsync ist der empfohlene Backuptyp da durch Hardlinks vom ETX3/4 Dateisystem der Backup schnell ist da nur neue oder geänderte Dateien gesichert werden. \
tar sollte man benutzen wenn das Backupdateisystem kein EXT3/4 ist, z.B. ein remotes Samba Laufwerk. Ein FAT32 Dateisystem ist ungeeignet da die maximale Dateigröße nur 4GB ist. \
dd ist die richtige Wahl wenn man den Backup auf einem Windows OS wiederherstellen will. \
dd und tar Backups können noch zusätzlich komprimiert werden. \
Weiter Details zum Backuptyp finden sich${NL}https://framps.github.io/raspiBackupDoc/backup-types"
MSG_FI[$DESCRIPTION_BACKUPTYPE]="${NL}EXT3/4-tiedostojärjestelmässä on suositeltavaa valita rsync, sillä hardlinkit nopeuttavat varmuuskopiointia: vain uudet ja muuttuneet tiedostot kopioidaan. \
Valitse tar, jos varmuuskopioiden tallennuskohteen tiedostojärjestelmä ei ole EXT3/4, esim. etänä käyttöönotettu samba-jako. Älä käytä FAT32-tiedostojärjestelmää, koska sen maksimitiedostokoko on 4Gt. \
Valitse dd, jos haluat palauttaa varmuuskopion Windows-järjestelmässä. dd- ja tar-varmuuskopiot voidaan pakata tilan säästämiseksi. \
${NL}${NL}Lisätietoja varmuuskopiotyypeistä löydät osoitteesta https://framps.github.io/raspiBackupDoc/backup-types."
MSG_FR[$DESCRIPTION_BACKUPTYPE]="${NL}rsync est le type de sauvegarde recommandé car, avec les liens physiques d'un système de fichiers EXT3/4, la sauvegarde est rapide : seuls les fichiers nouveaux ou modifiés sont enregistrés. \
tar doit être utilisé si le système de fichiers de sauvegarde n'est pas un EXT3/4, par exemple un lecteur Samba distant. Un système de fichiers FAT32 ne convient pas car la taille maximale du fichier n'est que de 4 Go. \
dd est le bon choix si vous souhaitez restaurer la sauvegarde sur un système d'exploitation Windows. \
Les sauvegardes dd et tar peuvent également être compressées. \
Vous trouverez plus de détails sur le type de sauvegarde sur${NL}https://framps.github.io/raspiBackupDoc/backup-types."
MSG_ZH[$DESCRIPTION_BACKUPTYPE]="${NL}rsync是建议的备份类型, 因为使用EXT3/4文件系统的硬链接时速度很快, 只有修改过的或新的文件才会被保存. \
如果备份文件系统不是EXT3/4, 例如远程挂载的samba共享, 应使用tar. 不要使用FAT32文件系统, 因为其最大文件大小为4GB. \
如果要在Windows系统上恢复备份, 应使用dd. \
dd和tar模式下生成的备份可以被压缩. \
${NL}有关备份类型的更多详情见${NL}https://framps.github.io/raspiBackupDoc/backup-types."
MSG_ES[$DESCRIPTION_BACKUPTYPE]="${NL}rsync es el tipo de copia de seguridad recomendado porque, al usar enlaces duros (hardlinks) de un sistema de archivos EXT3/4, es rápido ya que solo se guardan los archivos nuevos o modificados. \
tar debería usarse si el sistema de archivos de la copia de seguridad no es EXT3/4, p. ej. un recurso samba remoto montado. No use un sistema de archivos FAT32 porque el tamaño máximo de archivo es de 4GB. \
dd debería usarse si desea restaurar la copia de seguridad en Windows. \
Las copias de seguridad dd y tar se pueden comprimir. \
Para más detalles sobre los tipos de copia de seguridad consulte${NL}https://framps.github.io/raspiBackupDoc/backup-types."
MSG_IT[$DESCRIPTION_BACKUPTYPE]="${NL}rsync è il tipo di backup consigliato perché, usando gli hardlink su un filesystem EXT3/4, è veloce dato che vengono salvati solo i file nuovi o modificati. \
tar dovrebbe essere usato se il filesystem di backup non è EXT3/4, ad es. una condivisione samba remota montata. Non usare un filesystem FAT32 perché la dimensione massima dei file è di 4GB. \
dd dovrebbe essere usato se si desidera ripristinare il backup su Windows. \
I backup dd e tar possono essere compressi. \
Per ulteriori dettagli sui tipi di backup vedere${NL}https://framps.github.io/raspiBackupDoc/backup-types."

DESCRIPTION_TAR_COMPRESSION_TOOL=$((SCNT++))
MSG_EN[$DESCRIPTION_TAR_COMPRESSION_TOOL]="${NL}There are various compression tools available to compress a tar backup. \
${NL}The default compression tool of tar is gzip. \
${NL}zstd is suggested to use because it has a much better compression rate and faster decompression speed."
MSG_DE[$DESCRIPTION_TAR_COMPRESSION_TOOL]="${NL}Es gibt verschiedene Kompressionstools um ein tar Backup zu verkleinern. \
${NL}Das Standardtool von tar ist gzip. \
${NL}zstd ist empfohlen da es hat eine wesentlich bessere Kompressionsrate und schnellere Dekompressionsgeschwindigkeit hat."
MSG_FI[$DESCRIPTION_TAR_COMPRESSION_TOOL]="${NL}Tar-varmuuskopion pakkaamiseen on saatavilla useita pakkaustyökaluja. \
${NL}Tarin oletuspakkaustyökalu on gzip. \
${NL}zstd:n käyttöä suositellaan, koska sen pakkaussuhde on paljon parempi ja purkunopeus suurempi."
MSG_FR[$DESCRIPTION_TAR_COMPRESSION_TOOL]="${NL}Différents outils de compression sont disponibles pour compresser une sauvegarde tar. \
${NL}L'outil de compression par défaut de tar est gzip. \
${NL}zstd est recommandé car il offre un bien meilleur taux de compression et une décompression plus rapide."
MSG_ZH[$DESCRIPTION_TAR_COMPRESSION_TOOL]="${NL}有多种压缩工具可用于压缩tar备份. \
${NL}tar的默认压缩工具是gzip. \
${NL}建议使用zstd，因为它的压缩率更高，解压速度更快."
MSG_ES[$DESCRIPTION_TAR_COMPRESSION_TOOL]="${NL}Hay varias herramientas disponibles para comprimir una copia de seguridad tar. \
${NL}La herramienta de compresión predeterminada de tar es gzip. \
${NL}Se recomienda zstd porque ofrece una tasa de compresión mucho mejor y una descompresión más rápida."
MSG_IT[$DESCRIPTION_TAR_COMPRESSION_TOOL]="${NL}Sono disponibili diversi strumenti di compressione per comprimere un backup tar. \
${NL}Lo strumento di compressione predefinito di tar è gzip. \
${NL}Si consiglia zstd perché offre un rapporto di compressione molto migliore e una decompressione più veloce."

DESCRIPTION_MAIL_PROGRAM=$((SCNT++))
MSG_EN[$DESCRIPTION_MAIL_PROGRAM]="Select the mail program to use to send notification eMails."
MSG_DE[$DESCRIPTION_MAIL_PROGRAM]="Wähle das Mailprogramm aus welches zum Versenden von Benachrichtigungen benutzt werden soll."
MSG_FI[$DESCRIPTION_MAIL_PROGRAM]="Valitse sähköpostisovellus ilmoitussähköpostien lähettämiseen."
MSG_FR[$DESCRIPTION_MAIL_PROGRAM]="Sélectionnez le programme de messagerie qui doit être utilisé pour envoyer des notifications."
MSG_ZH[$DESCRIPTION_MAIL_PROGRAM]="选择用于发送通知邮件的程序."
MSG_ES[$DESCRIPTION_MAIL_PROGRAM]="Seleccione el programa de correo que se usará para enviar los correos de notificación."
MSG_IT[$DESCRIPTION_MAIL_PROGRAM]="Selezionare il programma di posta da usare per inviare le eMail di notifica."

DESCRIPTION_EMAIL=$((SCNT++))
MSG_EN[$DESCRIPTION_EMAIL]="Enter the eMail address to send notifications to. Enter no eMail address to disable notifications.\n\nNOTE: eMails will be sent only if a local MTA has been configured correctly."
MSG_DE[$DESCRIPTION_EMAIL]="Gib die eMail Adresse ein, die Benachrichtigungen erhalten soll. Keine eMail Adresse schaltet Benachrichtigungen aus.\n\nHINWEIS: eMails werden nur gesendet, wenn ein lokaler MTA korrekt konfiguriert wurde."
MSG_FI[$DESCRIPTION_EMAIL]="Syötä sähköpostiosoite, johon ilmoitukset lähetetään. Jos et halua ilmoituksia, älä syötä lainkaan sähköpostiosoitetta.\n\nHUOM: Sähköposteja lähetetään vain, jos paikallinen MTA on määritetty oikein."
MSG_FR[$DESCRIPTION_EMAIL]="Saisissez l'adresse e-mail à laquelle envoyer les notifications. Ne saisissez aucune adresse e-mail pour désactiver les notifications.\n\nREMARQUE : les e-mails ne seront envoyés que si un MTA local a été correctement configuré."
MSG_ZH[$DESCRIPTION_EMAIL]="输入接收通知的邮件地址，留空则禁用邮件通知.\n\n注意: 只有正确配置了本地MTA后才会发送邮件."
MSG_ES[$DESCRIPTION_EMAIL]="Introduzca la dirección de correo electrónico a la que se enviarán las notificaciones. Deje la dirección vacía para desactivar las notificaciones.\n\nNOTA: Los correos solo se enviarán si se ha configurado correctamente un MTA local."
MSG_IT[$DESCRIPTION_EMAIL]="Inserire l'indirizzo eMail a cui inviare le notifiche. Non inserire nessun indirizzo eMail per disattivare le notifiche.\n\nNOTA: Le eMail verranno inviate solo se è stato configurato correttamente un MTA locale."

TITLE_ERROR=$((SCNT++))
MSG_EN[$TITLE_ERROR]="Error"
MSG_DE[$TITLE_ERROR]="Fehler"
MSG_FI[$TITLE_ERROR]="Virhe"
MSG_FR[$TITLE_ERROR]="Erreur"
MSG_ZH[$TITLE_ERROR]="错误"
MSG_ES[$TITLE_ERROR]="Error"
MSG_IT[$TITLE_ERROR]="Errore"

TITLE_FIRST_STEPS=$((SCNT++))
MSG_EN[$TITLE_FIRST_STEPS]="First steps"
MSG_DE[$TITLE_FIRST_STEPS]="Erste Schritte"
MSG_FI[$TITLE_FIRST_STEPS]="Ensiaskeleet"
MSG_FR[$TITLE_FIRST_STEPS]="Premiers pas"
MSG_ZH[$TITLE_FIRST_STEPS]="入门步骤"
MSG_ES[$TITLE_FIRST_STEPS]="Primeros pasos"
MSG_IT[$TITLE_FIRST_STEPS]="Primi passi"

TITLE_HELP=$((SCNT++))
MSG_EN[$TITLE_HELP]="Help"
MSG_DE[$TITLE_HELP]="Hilfe"
MSG_FI[$TITLE_HELP]="Ohje"
MSG_FR[$TITLE_HELP]="Aide"
MSG_ZH[$TITLE_HELP]="帮助"
MSG_ES[$TITLE_HELP]="Ayuda"
MSG_IT[$TITLE_HELP]="Aiuto"

TITLE_WARNING=$((SCNT++))
MSG_EN[$TITLE_WARNING]="Warning"
MSG_DE[$TITLE_WARNING]="Warnung"
MSG_FI[$TITLE_WARNING]="Varoitus"
MSG_FR[$TITLE_WARNING]="Attention"
MSG_ZH[$TITLE_WARNING]="警告"
MSG_ES[$TITLE_WARNING]="Advertencia"
MSG_IT[$TITLE_WARNING]="Attenzione"

TITLE_INFORMATION=$((SCNT++))
MSG_EN[$TITLE_INFORMATION]="Information"
MSG_DE[$TITLE_INFORMATION]="Information"
MSG_FI[$TITLE_INFORMATION]="Tietoa"
MSG_FR[$TITLE_INFORMATION]="Information"
MSG_ZH[$TITLE_INFORMATION]="信息"
MSG_ES[$TITLE_INFORMATION]="Información"
MSG_IT[$TITLE_INFORMATION]="Informazioni"

TITLE_NAVIGATION=$((SCNT++))
MSG_EN[$TITLE_NAVIGATION]="Navigation"
MSG_DE[$TITLE_NAVIGATION]="Navigation"
MSG_FI[$TITLE_NAVIGATION]="Navigointi"
MSG_FR[$TITLE_NAVIGATION]="Navigation"
MSG_ZH[$TITLE_NAVIGATION]="导航"
MSG_ES[$TITLE_NAVIGATION]="Navegación"
MSG_IT[$TITLE_NAVIGATION]="Navigazione"

TITLE_VALIDATIONERROR=$((SCNT++))
MSG_EN[$TITLE_VALIDATIONERROR]="Invalid input"
MSG_DE[$TITLE_VALIDATIONERROR]="Ungültige Eingabe"
MSG_FI[$TITLE_VALIDATIONERROR]="Virheellinen syöte"
MSG_FR[$TITLE_VALIDATIONERROR]="Entrée invalide"
MSG_ZH[$TITLE_VALIDATIONERROR]="无效输入"
MSG_ES[$TITLE_VALIDATIONERROR]="Entrada no válida"
MSG_IT[$TITLE_VALIDATIONERROR]="Input non valido"

TITLE_CONFIRM=$((SCNT++))
MSG_EN[$TITLE_CONFIRM]="Please confirm"
MSG_DE[$TITLE_CONFIRM]="Bitte bestätigen"
MSG_FI[$TITLE_CONFIRM]="Ole hyvä ja varmista"
MSG_FR[$TITLE_CONFIRM]="Veuillez confirmer"
MSG_ZH[$TITLE_CONFIRM]="请确认"
MSG_ES[$TITLE_CONFIRM]="Confirme, por favor"
MSG_IT[$TITLE_CONFIRM]="Confermare"

MSG_INVALID_CLONE_DEVICE=$((SCNT++))
MSG_EN[$MSG_INVALID_CLONE_DEVICE]="Clone device %1 not found. \
${NL}${NL}Examples: \
${NL}/dev/sda \
${NL}/dev/mmcblk1p \
${NL}/dev/nvme1n1"
MSG_DE[$MSG_INVALID_CLONE_DEVICE]="Clonegerät %1 nicht gefunden. \
${NL}${NL}Beispiele: \
${NL}/dev/sda \
${NL}/dev/mmcblk1p \
${NL}/dev/nvme1n1"
MSG_FI[$MSG_INVALID_CLONE_DEVICE]="Kloonauslaitetta %1 ei löytynyt. \
${NL}${NL}Esimerkkejä: \
${NL}/dev/sda \
${NL}/dev/mmcblk1p \
${NL}/dev/nvme1n1"
MSG_FR[$MSG_INVALID_CLONE_DEVICE]="Périphérique de clonage %1 introuvable. \
${NL}${NL}Exemples : \
${NL}/dev/sda \
${NL}/dev/mmcblk1p \
${NL}/dev/nvme1n1"
MSG_ZH[$MSG_INVALID_CLONE_DEVICE]="未找到克隆设备 %1. \
${NL}${NL}示例: \
${NL}/dev/sda \
${NL}/dev/mmcblk1p \
${NL}/dev/nvme1n1"
MSG_ES[$MSG_INVALID_CLONE_DEVICE]="No se ha encontrado el dispositivo de clonación %1. \
${NL}${NL}Ejemplos: \
${NL}/dev/sda \
${NL}/dev/mmcblk1p \
${NL}/dev/nvme1n1"
MSG_IT[$MSG_INVALID_CLONE_DEVICE]="Dispositivo di clonazione %1 non trovato. \
${NL}${NL}Esempi: \
${NL}/dev/sda \
${NL}/dev/mmcblk1p \
${NL}/dev/nvme1n1"

MSG_MISSING_PARTUUID=$((SCNT++))
MSG_EN[$MSG_MISSING_PARTUUID]="Missing a PARTUUID of the clone device. \
${NL}${NL}Examples: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Note: Separate clone device and PARTUUID by a space"
MSG_DE[$MSG_MISSING_PARTUUID]="Es fehlt eine PARTUUID des Clonegeräts. \
${NL}${NL}Beispiele: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Hinweis: Trenne Clonegerät und PARTUUID durch ein Leerzeichen"
MSG_FI[$MSG_MISSING_PARTUUID]="Kloonauslaitteen PARTUUID puuttuu. \
${NL}${NL}Esimerkkejä: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Huom: Erota kloonauslaite ja PARTUUID välilyönnillä"
MSG_FR[$MSG_MISSING_PARTUUID]="Il manque une PARTUUID du périphérique de clonage. \
${NL}${NL}Exemples : \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Remarque : séparez le périphérique de clonage et la PARTUUID par un espace"
MSG_ZH[$MSG_MISSING_PARTUUID]="缺少克隆设备的PARTUUID. \
${NL}${NL}示例: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}提示: 克隆设备和PARTUUID之间用一个空格分隔"
MSG_ES[$MSG_MISSING_PARTUUID]="Falta una PARTUUID del dispositivo de clonación. \
${NL}${NL}Ejemplos: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Nota: Separe el dispositivo de clonación y la PARTUUID con un espacio"
MSG_IT[$MSG_MISSING_PARTUUID]="Manca una PARTUUID del dispositivo di clonazione. \
${NL}${NL}Esempi: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Nota: Separare il dispositivo di clonazione e la PARTUUID con uno spazio"

MSG_INVALID_PARTUUID=$((SCNT++))
MSG_EN[$MSG_INVALID_PARTUUID]="Invalid PARTUUID %1 \
${NL}${NL}Examples: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Note: Separate clone device and PARTUUID by spaces"
MSG_ZH[$MSG_INVALID_PARTUUID]="无效的PARTUUID %1 \
${NL}${NL}示例: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}提示: 克隆设备和PARTUUID之间用空格分隔"

MSG_DE[$MSG_INVALID_PARTUUID]="Ungültige PARTUUID %1 \
${NL}${NL}Beispiele: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Hinweis: Trenne Clonegerät und PARTUUID durch ein Leerzeichen"
MSG_FI[$MSG_INVALID_PARTUUID]="Epäkelpo PARTUUID %1 \
${NL}${NL}Esimerkkejä: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Huom: Erota kloonauslaite ja PARTUUID välilyönneillä"
MSG_FR[$MSG_INVALID_PARTUUID]="PARTUUID %1 invalide \
${NL}${NL}Exemples : \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Remarque : séparez le périphérique de clonage et la PARTUUID par un espace"
MSG_ES[$MSG_INVALID_PARTUUID]="PARTUUID no válida %1 \
${NL}${NL}Ejemplos: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Nota: Separe el dispositivo de clonación y la PARTUUID con espacios"
MSG_IT[$MSG_INVALID_PARTUUID]="PARTUUID %1 non valida \
${NL}${NL}Esempi: \
${NL}ef429bca-01 \
${NL}8a852566-5f18-416a-9639-bcfd1f674054 \
${NL}${NL}Nota: Separare il dispositivo di clonazione e la PARTUUID con spazi"

MSG_PARTUUID_NOT_FOUND=$((SCNT++))
MSG_EN[$MSG_PARTUUID_NOT_FOUND]="PARTUUID %1 not found on clone device %2."
MSG_DE[$MSG_PARTUUID_NOT_FOUND]="PARTUUID %1 existiert nicht auf Clonegerät %2."
MSG_FI[$MSG_PARTUUID_NOT_FOUND]="PARTUUID:ta %1 ei löytynyt kloonauslaitteelta %2."
MSG_FR[$MSG_PARTUUID_NOT_FOUND]="PARTUUID %1 introuvable sur le périphérique de clonage %2."
MSG_ZH[$MSG_PARTUUID_NOT_FOUND]="在克隆设备 %2 上未找到PARTUUID %1."
MSG_ES[$MSG_PARTUUID_NOT_FOUND]="No se ha encontrado la PARTUUID %1 en el dispositivo de clonación %2."
MSG_IT[$MSG_PARTUUID_NOT_FOUND]="PARTUUID %1 non trovato sul dispositivo di clonazione %2."

MSG_INVALID_BACKUPPATH=$((SCNT++))
MSG_EN[$MSG_INVALID_BACKUPPATH]="Backup path %1 does not exist"
MSG_DE[$MSG_INVALID_BACKUPPATH]="Sicherungsverzeichnis %1 existiert nicht"
MSG_FI[$MSG_INVALID_BACKUPPATH]="Varmuuskopiopolkua %1 ei ole olemassa"
MSG_FR[$MSG_INVALID_BACKUPPATH]="Le répertoire de sauvegarde %1 n'existe pas"
MSG_ZH[$MSG_INVALID_BACKUPPATH]="备份路径 %1 不存在"
MSG_ES[$MSG_INVALID_BACKUPPATH]="La ruta de copia de seguridad %1 no existe"
MSG_IT[$MSG_INVALID_BACKUPPATH]="Il percorso di backup %1 non esiste"

MSG_INVALID_EMAIL=$((SCNT++))
MSG_EN[$MSG_INVALID_EMAIL]="Invalid eMail address %1"
MSG_DE[$MSG_INVALID_EMAIL]="Ungültige eMail Adresse %1"
MSG_FI[$MSG_INVALID_EMAIL]="Virheellinen sähköpostiosoite %1"
MSG_FR[$MSG_INVALID_EMAIL]="Adresse e-mail invalide %1"
MSG_ZH[$MSG_INVALID_EMAIL]="邮箱地址无效 %1"
MSG_ES[$MSG_INVALID_EMAIL]="Dirección de correo electrónico no válida %1"
MSG_IT[$MSG_INVALID_EMAIL]="Indirizzo eMail %1 non valido"

MSG_LOCAL_BACKUPPATH=$((SCNT++))
MSG_EN[$MSG_LOCAL_BACKUPPATH]="Backup would be stored on SD card"
MSG_DE[$MSG_LOCAL_BACKUPPATH]="Backup würde auf der SD Karte gespeichert werden"
MSG_FI[$MSG_LOCAL_BACKUPPATH]="Varmuuskopio tallennettaisiin SD-kortille"
MSG_FR[$MSG_LOCAL_BACKUPPATH]="La sauvegarde serait enregistrée sur la carte SD"
MSG_ZH[$MSG_LOCAL_BACKUPPATH]="备份文件将被存储在SD卡"
MSG_ES[$MSG_LOCAL_BACKUPPATH]="La copia de seguridad se guardaría en la tarjeta SD"
MSG_IT[$MSG_LOCAL_BACKUPPATH]="Il backup verrebbe memorizzato sulla scheda SD"

MSG_NAVIGATION_INSTALLED=$((SCNT++))	# first line of the navigation page, in the system language too
MSG_EN[$MSG_NAVIGATION_INSTALLED]="$RASPIBACKUP_NAME %1 is installed. The following menus configure it for your needs."
MSG_DE[$MSG_NAVIGATION_INSTALLED]="$RASPIBACKUP_NAME %1 ist installiert. Die folgenden Menüs konfigurieren es für deine Bedürfnisse."
MSG_FI[$MSG_NAVIGATION_INSTALLED]="$RASPIBACKUP_NAME %1 on asennettu. Seuraavissa valikoissa määrität sen tarpeisiisi."
MSG_FR[$MSG_NAVIGATION_INSTALLED]="$RASPIBACKUP_NAME %1 est installé. Les menus suivants le configurent selon vos besoins."
MSG_ZH[$MSG_NAVIGATION_INSTALLED]="$RASPIBACKUP_NAME %1 已安装. 接下来的菜单可以按您的需求进行配置."
MSG_ES[$MSG_NAVIGATION_INSTALLED]="$RASPIBACKUP_NAME %1 está instalado. Los siguientes menús lo configuran según sus necesidades."
MSG_IT[$MSG_NAVIGATION_INSTALLED]="$RASPIBACKUP_NAME %1 è installato. I menu seguenti lo configurano secondo le proprie esigenze."

MSG_NAVIGATION=$((SCNT++))	# displayed in the system language only, it's displayed before the language is configured
MSG_EN[$MSG_NAVIGATION]="Mouse: Don't use it, the menus are operated with the keyboard only${NL}\
Cursor keys: Move the cursor to the next menu item, list item or button${NL}\
Space key: Select or unselect an item in a selection list${NL}\
Tab key: Jump to the buttons at the bottom"
MSG_DE[$MSG_NAVIGATION]="Maus: Nicht benutzen, die Menüs werden nur mit der Tastatur bedient${NL}\
Pfeiltasten: Bewege die Schreibmarke zum nächsten Menüeintrag, Listeneintrag oder Auswahlknopf${NL}\
Leertaste: Wähle einen Eintrag in einer Auswahlliste aus oder ab${NL}\
Tabulatortaste: Springe zu den Auswahlknöpfen unten"
MSG_FI[$MSG_NAVIGATION]="Hiiri: Älä käytä, valikoita käytetään vain näppäimistöllä${NL}\
Nuolinäppäimet: Siirrä kursori seuraavaan valikon kohtaan, listan kohtaan tai painikkeeseen${NL}\
Välilyönti: Valitse kohde valintalistassa tai poista valinta${NL}\
Sarkain: Siirry alareunan painikkeisiin"
MSG_FR[$MSG_NAVIGATION]="Souris : ne pas l'utiliser, les menus se commandent uniquement au clavier${NL}\
Touches fléchées : déplacent le curseur vers l'élément suivant du menu, de la liste ou vers le bouton${NL}\
Barre d'espace : sélectionner/désélectionner des éléments dans une liste${NL}\
Touche de tabulation : accéder aux boutons du bas"
MSG_ZH[$MSG_NAVIGATION]="鼠标: 请勿使用，菜单只能通过键盘操作${NL}\
箭头方向键: 移动到下一个菜单选项、列表选项或按钮${NL}\
空格键: 在选择列表中选中或取消选中${NL}\
Tab键: 跳至底部按钮"
MSG_ES[$MSG_NAVIGATION]="Ratón: No lo uses, los menús se manejan solo con el teclado${NL}\
Teclas de cursor: Mueven el cursor al siguiente elemento del menú, de la lista o al siguiente botón${NL}\
Barra espaciadora: Selecciona/deselecciona elementos de una lista de selección${NL}\
Tecla Tab: Salta a los botones inferiores"
MSG_IT[$MSG_NAVIGATION]="Mouse: Non usarlo, i menu si usano solo con la tastiera${NL}\
Tasti cursore: Spostano il cursore alla voce di menu, alla voce di elenco o al pulsante successivo${NL}\
Barra spaziatrice: Seleziona/deseleziona le voci in un elenco di selezione${NL}\
Tasto Tab: Salta ai pulsanti in basso"


MSG_ABOUT=$((SCNT++))
MSG_EN[$MSG_ABOUT]="%1${NL}${NL}\
This tool provides a straight-forward way of doing installation,${NL} updating and configuration of $RASPIBACKUP_NAME.${NL}${NL}\
Visit https://framps.github.io/raspiBackupDoc/introduction${NL}for details about $RASPIBACKUP_NAME."
MSG_DE[$MSG_ABOUT]="%1${NL}${NL}\
Dieses Tool ermöglicht es möglichst einfach $RASPIBACKUP_NAME zu installieren,${NL} zu updaten und die Konfiguration anzupassen.${NL}${NL}\
Besuche https://framps.github.io/raspiBackupDoc/introduction${NL}um Weiteres zu $RASPIBACKUP_NAME zu erfahren."
MSG_FI[$MSG_ABOUT]="%1${NL}${NL}\
Tämä työkalu tarjoaa $RASPIBACKUP_NAME:n suoraviivaisen asennuksen,${NL} päivittämisen ja asetusten määrittämisen.${NL}${NL}\
Löydät lisätietoa $RASPIBACKUP_NAME:sta osoitteesta${NL}https://framps.github.io/raspiBackupDoc/introduction"
MSG_FR[$MSG_ABOUT]="%1${NL}${NL}\
Cet outil facilite au maximum l'installation,${NL} la mise à jour et la configuration de $RASPIBACKUP_NAME.${NL}${NL}\
Visitez https://framps.github.io/raspiBackupDoc/introduction${NL}pour plus de détails sur $RASPIBACKUP_NAME."
MSG_ZH[$MSG_ABOUT]="%1${NL}${NL}\
此工具提供了一种简单直接的方式来安装,${NL}更新和配置 $RASPIBACKUP_NAME.${NL}${NL}\
获取 $RASPIBACKUP_NAME 详情请访问${NL}https://framps.github.io/raspiBackupDoc/introduction"
MSG_ES[$MSG_ABOUT]="%1${NL}${NL}\
Esta herramienta ofrece una forma sencilla de instalar,${NL} actualizar y configurar $RASPIBACKUP_NAME.${NL}${NL}\
Visite https://framps.github.io/raspiBackupDoc/introduction${NL}para más detalles sobre $RASPIBACKUP_NAME."
MSG_IT[$MSG_ABOUT]="%1${NL}${NL}\
Questo strumento offre un modo semplice per installare,${NL} aggiornare e configurare $RASPIBACKUP_NAME.${NL}${NL}\
Visitare https://framps.github.io/raspiBackupDoc/introduction${NL}per i dettagli su $RASPIBACKUP_NAME."

MSG_FIRST_STEPS=$((SCNT++))
MSG_EN[$MSG_FIRST_STEPS]="Congratulations! $RASPIBACKUP_NAME installed successfully.${NL}${NL}\
Next steps:${NL}
1) Start $RASPIBACKUP_NAME in the commandline and create a backup${NL}\
2) Start $RASPIBACKUP_NAME to restore the backup on a different SD card${NL}\
3) Verify the restored backup works fine.${NL}\
4) Read the FAQ page https://framps.github.io/raspiBackupDoc/faq${NL}\
5) Visit the options page and fine tune $RASPIBACKUP_NAME${NL}\
   https://framps.github.io/raspiBackupDoc/backup${NL}\
6) Enable regular backup with the installer${NL}\
7) Visit https://framps.github.io/raspiBackupDoc/introduction for a lot more information about $RASPIBACKUP_NAME"
MSG_DE[$MSG_FIRST_STEPS]="Herzlichen Glückwunsch! $RASPIBACKUP_NAME wurde erfolgreich installiert.${NL}${NL}\
Nächste Schritte:${NL}
1) Starte $RASPIBACKUP_NAME in der Befehlszeile und erzeuge ein Backup${NL}\
2) Stelle das Backup mit $RASPIBACKUP_NAME auf einer anderen SD Karte wieder her${NL}\
3) Verifiziere dass das System ohne Probleme läuft.${NL}\
4) Lies die FAQ Seite https://framps.github.io/raspiBackupDoc/faq${NL}\
5) Besuche die Optionsseite und passe $RASPIBACKUP_NAME genau an${NL}\
   https://framps.github.io/raspiBackupDoc/backup${NL}\
6) Schalte den regelmäßigen Backup mit dem Installer ein${NL}\
7) Mehr Infos: https://framps.github.io/raspiBackupDoc/introduction"
MSG_FI[$MSG_FIRST_STEPS]="Onnittelut! $RASPIBACKUP_NAME on asennettu onnistuneesti.${NL}${NL}\
Seuraavat vaiheet:${NL}
1) Käynnistä $RASPIBACKUP_NAME komentoriviltä ja luo varmuuskopio${NL}\
2) Käynnistä $RASPIBACKUP_NAME palauttaaksesi varmuuskopion toiselle SD-kortille${NL}\
3) Varmista, että palautettu varmuuskopio toimii oikein.${NL}\
4) Lue FAQ-sivu osoitteessa https://framps.github.io/raspiBackupDoc/faq${NL}\
5) Käy valintasivulla ja tee $RASPIBACKUP_NAME-hienosäädöt${NL}\
   https://framps.github.io/raspiBackupDoc/backup${NL}\
6) Ota käyttöön säännölliset varmuuskopiot asennusohjelmalla${NL}\
7) Käy osoitteessa https://framps.github.io/raspiBackupDoc/introduction ja lue paljon lisää $RASPIBACKUP_NAME-tietoa"
MSG_FR[$MSG_FIRST_STEPS]="Toutes nos félicitations! $RASPIBACKUP_NAME est installé avec succès.${NL}${NL}\
Prochaines étapes :${NL}
1) Démarrez $RASPIBACKUP_NAME dans la ligne de commande et créez une sauvegarde${NL}\
2) Démarrez $RASPIBACKUP_NAME pour restaurer la sauvegarde sur une autre carte SD${NL}\
3) Vérifiez que la sauvegarde restaurée fonctionne correctement.${NL}\
4) Lisez la page FAQ https://framps.github.io/raspiBackupDoc/faq${NL}\
5) Visitez la page des options et affinez la configuration de $RASPIBACKUP_NAME${NL}\
   https://framps.github.io/raspiBackupDoc/backup${NL}\
6) Activez la sauvegarde régulière avec le programme raspiBackupInstallUI.sh${NL}\
7) Visitez https://framps.github.io/raspiBackupDoc/introduction pour beaucoup plus d'informations sur $RASPIBACKUP_NAME"
MSG_ZH[$MSG_FIRST_STEPS]="恭喜! $RASPIBACKUP_NAME 安装成功.${NL}${NL}\
接下来你可以:${NL}
1) 在命令行中启动 $RASPIBACKUP_NAME 并创建一个备份${NL}\
2) 启动 $RASPIBACKUP_NAME 将备份还原到另一张SD卡上${NL}\
3) 验证还原后的备份可以正常工作.${NL}\
4) 阅读FAQ页面 https://framps.github.io/raspiBackupDoc/faq${NL}\
5) 访问选项页面并微调 $RASPIBACKUP_NAME${NL}\
   https://framps.github.io/raspiBackupDoc/backup${NL}\
6) 使用安装程序开启定期备份${NL}\
7) 访问https://framps.github.io/raspiBackupDoc/introduction 获取更多$RASPIBACKUP_NAME信息"
MSG_ES[$MSG_FIRST_STEPS]="¡Enhorabuena! $RASPIBACKUP_NAME se ha instalado correctamente.${NL}${NL}\
Próximos pasos:${NL}
1) Inicie $RASPIBACKUP_NAME en la línea de comandos y cree una copia de seguridad${NL}\
2) Inicie $RASPIBACKUP_NAME para restaurar la copia de seguridad en otra tarjeta SD${NL}\
3) Compruebe que la copia de seguridad restaurada funciona correctamente.${NL}\
4) Lea la página de preguntas frecuentes https://framps.github.io/raspiBackupDoc/faq${NL}\
5) Visite la página de opciones y ajuste $RASPIBACKUP_NAME${NL}\
   https://framps.github.io/raspiBackupDoc/backup${NL}\
6) Active la copia de seguridad periódica con el instalador${NL}\
7) Visite https://framps.github.io/raspiBackupDoc/introduction para obtener mucha más información sobre $RASPIBACKUP_NAME"
MSG_IT[$MSG_FIRST_STEPS]="Congratulazioni! $RASPIBACKUP_NAME è stato installato con successo.${NL}${NL}\
Prossimi passi:${NL}
1) Avviare $RASPIBACKUP_NAME dalla riga di comando e creare un backup${NL}\
2) Avviare $RASPIBACKUP_NAME per ripristinare il backup su un'altra scheda SD${NL}\
3) Verificare che il backup ripristinato funzioni correttamente.${NL}\
4) Leggere la pagina delle FAQ https://framps.github.io/raspiBackupDoc/faq${NL}\
5) Visitare la pagina delle opzioni e ottimizzare $RASPIBACKUP_NAME${NL}\
   https://framps.github.io/raspiBackupDoc/backup${NL}\
6) Attivare il backup periodico con il programma di installazione${NL}\
7) Visitare https://framps.github.io/raspiBackupDoc/introduction per molte altre informazioni su $RASPIBACKUP_NAME"

MSG_HELP=$((SCNT++))
MSG_EN[$MSG_HELP]="In case you have any issue or question about $RASPIBACKUP_NAME just use one of the following paths to get help${NL}
1) Read the FAQ page https://framps.github.io/raspiBackupDoc/faq${NL}\
2) Visit https://framps.github.io/raspiBackupDoc/introduction for a lot more information about $RASPIBACKUP_NAME${NL}\
3) Create an issue on github https://github.com/framps/raspiBackup/issues. That's my preference${NL}\
4) Visit $RASPIBACKUP_NAME on Facebook"
MSG_DE[$MSG_HELP]="Falls es irgendwelche Fragen oder Probleme zu $RASPIBACKUP_NAME gibt bestehen folgende Möglichkeiten Hilfe zu bekommen${NL}
1) Lies die FAQ Seite https://framps.github.io/raspiBackupDoc/faq${NL}\
2) Besuche https://framps.github.io/raspiBackupDoc/introduction um noch wesentlich detailiertere Informationen zu $RASPIBACKUP_NAME zu erhalten${NL}\
3) Erstelle einen Fehlerbericht auf github https://github.com/framps/raspiBackup/issues. Gerne auch in Deutsch. Das ist meine Präferenz.${NL} \
4) Besuche $RASPIBACKUP_NAME auf Facebook"
MSG_FI[$MSG_HELP]="Jos sinulla on kysymyksiä tai ongelmia $RASPIBACKUP_NAME:n kanssa, käytä jotain seuraavista tavoista saadaksesi apua${NL}
1) Lue FAQ-sivu osoitteessa https://framps.github.io/raspiBackupDoc/faq${NL}\
2) Käy osoitteessa https://framps.github.io/raspiBackupDoc/introduction ja lue paljon lisää $RASPIBACKUP_NAME-tietoa${NL}\
3) Luo issue githubissa https://github.com/framps/raspiBackup/issues. Tätä suosin.${NL}\
4) Käy $RASPIBACKUP_NAME:n Facebook-sivulla"
MSG_FR[$MSG_HELP]="Si vous avez un problème ou une question concernant $RASPIBACKUP_NAME, utilisez simplement un des liens suivants pour obtenir une aide :${NL}
1) Lisez la page FAQ https://framps.github.io/raspiBackupDoc/faq${NL}\
2) Visitez https://framps.github.io/raspiBackupDoc/introduction pour plus d'informations sur $RASPIBACKUP_NAME${NL}\
3) Exposez le problème sur github https://github.com/framps/raspiBackup/issues. C'est ma préférence${NL}\
4) Ajoutez des commentaires sur toute page Web traitant de $RASPIBACKUP_NAME sur $MYHOMEDOMAIN${NL}\
5) Visitez $RASPIBACKUP_NAME sur Facebook"
MSG_ZH[$MSG_HELP]="如果你有任何关于 $RASPIBACKUP_NAME 的问题, 可以通过以下方式获取帮助${NL}
1) 阅读FAQ页面 https://framps.github.io/raspiBackupDoc/faq${NL}\
2) 访问 https://framps.github.io/raspiBackupDoc/introduction 获取更多 $RASPIBACKUP_NAME 信息${NL}\
3) 在github上创建issue https://github.com/framps/raspiBackup/issues. 这是我首选的方式${NL}\
4) 在 $MYHOMEDOMAIN 上任何关于 $RASPIBACKUP_NAME 的页面留言评论${NL}\
5) 访问$RASPIBACKUP_NAME 的Facebook页面"
MSG_ES[$MSG_HELP]="Si tiene algún problema o pregunta sobre $RASPIBACKUP_NAME, use una de las siguientes vías para obtener ayuda${NL}
1) Lea la página de preguntas frecuentes https://framps.github.io/raspiBackupDoc/faq${NL}\
2) Visite https://framps.github.io/raspiBackupDoc/introduction para obtener mucha más información sobre $RASPIBACKUP_NAME${NL}\
3) Cree una incidencia en github https://github.com/framps/raspiBackup/issues. Es la vía que prefiero${NL}\
4) Añada comentarios en cualquier página web sobre $RASPIBACKUP_NAME en $MYHOMEDOMAIN${NL}\
5) Visite $RASPIBACKUP_NAME en Facebook"
MSG_IT[$MSG_HELP]="In caso di problemi o domande su $RASPIBACKUP_NAME usare uno dei seguenti canali per ottenere aiuto${NL}
1) Leggere la pagina delle FAQ https://framps.github.io/raspiBackupDoc/faq${NL}\
2) Visitare https://framps.github.io/raspiBackupDoc/introduction per molte altre informazioni su $RASPIBACKUP_NAME${NL}\
3) Creare una issue su github https://github.com/framps/raspiBackup/issues. È il canale che preferisco${NL}\
4) Aggiungere commenti su qualsiasi pagina web dedicata a $RASPIBACKUP_NAME su $MYHOMEDOMAIN${NL}\
5) Visitare $RASPIBACKUP_NAME su Facebook"

MSG_FIRST_PARTITIONS_NOT_SELECTED=$((SCNT++))
MSG_EN[$MSG_FIRST_PARTITIONS_NOT_SELECTED]="At least the first two partitions have to be selected."
MSG_DE[$MSG_FIRST_PARTITIONS_NOT_SELECTED]="Wenigstens die beiden ersten Partitionen müssen ausgewählt sein."
MSG_FI[$MSG_FIRST_PARTITIONS_NOT_SELECTED]="Vähintään kaksi ensimmäistä osiota on valittava."
MSG_FR[$MSG_FIRST_PARTITIONS_NOT_SELECTED]="Au moins les deux premières partitions doivent être sélectionnées."
MSG_ZH[$MSG_FIRST_PARTITIONS_NOT_SELECTED]="至少必须选择前两个分区."
MSG_ES[$MSG_FIRST_PARTITIONS_NOT_SELECTED]="Deben seleccionarse al menos las dos primeras particiones."
MSG_IT[$MSG_FIRST_PARTITIONS_NOT_SELECTED]="Devono essere selezionate almeno le prime due partizioni."

MSG_SENSITIVE_WARNING=$((SCNT++))
MSG_EN[$MSG_SENSITIVE_WARNING]="| ===> A lot of sensitive information is masqueraded in this log file. Nevertheless please check the log carefully before you distribute it <=== |"
MSG_DE[$MSG_SENSITIVE_WARNING]="| ===>  Viele sensitive Informationen werden in dieser Logdatei maskiert. Vor dem Verteilen des Logs sollte es trotzdem ueberprueft werden  <=== |"
MSG_FI[$MSG_SENSITIVE_WARNING]="| ===>            Sensitiivisiä tietoja on piilotettu tästä lokitiedostosta. Tarkista lisäksi loki huolellisesti ennen sen jakoa            <=== |"
MSG_FR[$MSG_SENSITIVE_WARNING]="| ===>De nombreuses informations sensibles sont masquées dans ce fichier journal. Avant de distribuer le log, il faut quand même le vérifier<=== |"
MSG_ZH[$MSG_SENSITIVE_WARNING]="|                                 ===> 此日志文件中的大量敏感信息已被屏蔽。但在分发日志之前，请仍然仔细检查 <===                                 |"
MSG_ES[$MSG_SENSITIVE_WARNING]="| ===>   Gran parte de la información sensible está enmascarada en este archivo de registro. Aun así, revíselo bien antes de distribuirlo   <=== |"
MSG_IT[$MSG_SENSITIVE_WARNING]="| ===>  Molte informazioni sensibili sono mascherate in questo file di log. Tuttavia controllare attentamente il log prima di distribuirlo  <=== |"

MSG_SENSITIVE_SEPARATOR=$((SCNT++))
MSG_EN[$MSG_SENSITIVE_SEPARATOR]="+================================================================================================================================================+"
MSG_ES[$MSG_SENSITIVE_SEPARATOR]="+================================================================================================================================================+"
MSG_IT[$MSG_SENSITIVE_SEPARATOR]="+================================================================================================================================================+"
MSG_DE[$MSG_SENSITIVE_SEPARATOR]="+================================================================================================================================================+"
MSG_FI[$MSG_SENSITIVE_SEPARATOR]="+================================================================================================================================================+"
MSG_FR[$MSG_SENSITIVE_SEPARATOR]="+================================================================================================================================================+"
MSG_ZH[$MSG_SENSITIVE_SEPARATOR]="+================================================================================================================================================+"

MSG_PACKAGE_UPDATE=$((SCNT++))
MSG_EN[$MSG_PACKAGE_UPDATE]="$RASPIBACKUP_NAME is installed as Debian package. Update it with menu M3 or with 'sudo raspiBackupConfig -U'."
MSG_DE[$MSG_PACKAGE_UPDATE]="$RASPIBACKUP_NAME ist als Debian Paket installiert. Aktualisiere es mit Menü M3 oder mit 'sudo raspiBackupConfig -U'."
MSG_FI[$MSG_PACKAGE_UPDATE]="$RASPIBACKUP_NAME on asennettu Debian-pakettina. Päivitä se valikosta M3 tai komennolla 'sudo raspiBackupConfig -U'."
MSG_FR[$MSG_PACKAGE_UPDATE]="$RASPIBACKUP_NAME est installé en tant que paquet Debian. Mettez-le à jour avec le menu M3 ou avec 'sudo raspiBackupConfig -U'."
MSG_ZH[$MSG_PACKAGE_UPDATE]="$RASPIBACKUP_NAME 已作为Debian软件包安装. 请使用菜单 M3 或 'sudo raspiBackupConfig -U' 进行更新."
MSG_ES[$MSG_PACKAGE_UPDATE]="$RASPIBACKUP_NAME está instalado como paquete Debian. Actualícelo con el menú M3 o con 'sudo raspiBackupConfig -U'."
MSG_IT[$MSG_PACKAGE_UPDATE]="$RASPIBACKUP_NAME è installato come pacchetto Debian. Aggiornarlo con il menu M3 o con 'sudo raspiBackupConfig -U'."

MSG_REPOSITORY_ADD_FAILED=$((SCNT++))
MSG_EN[$MSG_REPOSITORY_ADD_FAILED]="${MSG_PRF}0034E: Adding apt repository %1 failed. Key not found or invalid."
MSG_DE[$MSG_REPOSITORY_ADD_FAILED]="${MSG_PRF}0034E: Hinzufügen des apt Repositories %1 fehlgeschlagen. Schlüssel nicht gefunden oder ungültig."
MSG_FI[$MSG_REPOSITORY_ADD_FAILED]="${MSG_PRF}0034E: apt-pakettivaraston %1 lisääminen epäonnistui. Avainta ei löytynyt tai se on virheellinen."
MSG_FR[$MSG_REPOSITORY_ADD_FAILED]="${MSG_PRF}0034E: L'ajout du dépôt apt %1 a échoué. Clé introuvable ou invalide."
MSG_ZH[$MSG_REPOSITORY_ADD_FAILED]="${MSG_PRF}0034E: 添加apt软件源 %1 失败. 密钥未找到或无效."
MSG_ES[$MSG_REPOSITORY_ADD_FAILED]="${MSG_PRF}0034E: Error al añadir el repositorio apt %1. Clave no encontrada o no válida."
MSG_IT[$MSG_REPOSITORY_ADD_FAILED]="${MSG_PRF}0034E: Aggiunta del repository apt %1 non riuscita. Chiave non trovata o non valida."

MSG_PACKAGE_INSTALL_FAILED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_INSTALL_FAILED]="${MSG_PRF}0035E: Installation of package %1 with apt-get failed."
MSG_DE[$MSG_PACKAGE_INSTALL_FAILED]="${MSG_PRF}0035E: Installation des Pakets %1 mit apt-get fehlgeschlagen."
MSG_FI[$MSG_PACKAGE_INSTALL_FAILED]="${MSG_PRF}0035E: Paketin %1 asennus apt-get-komennolla epäonnistui."
MSG_FR[$MSG_PACKAGE_INSTALL_FAILED]="${MSG_PRF}0035E: L'installation du paquet %1 avec apt-get a échoué."
MSG_ZH[$MSG_PACKAGE_INSTALL_FAILED]="${MSG_PRF}0035E: 使用apt-get安装软件包 %1 失败."
MSG_ES[$MSG_PACKAGE_INSTALL_FAILED]="${MSG_PRF}0035E: Error en la instalación del paquete %1 con apt-get."
MSG_IT[$MSG_PACKAGE_INSTALL_FAILED]="${MSG_PRF}0035E: Installazione del pacchetto %1 con apt-get non riuscita."

MSG_PACKAGE_UNINSTALL_FAILED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_UNINSTALL_FAILED]="${MSG_PRF}0036E: Uninstall of package %1 with apt-get failed."
MSG_DE[$MSG_PACKAGE_UNINSTALL_FAILED]="${MSG_PRF}0036E: Deinstallation des Pakets %1 mit apt-get fehlgeschlagen."
MSG_FI[$MSG_PACKAGE_UNINSTALL_FAILED]="${MSG_PRF}0036E: Paketin %1 poisto apt-get-komennolla epäonnistui."
MSG_FR[$MSG_PACKAGE_UNINSTALL_FAILED]="${MSG_PRF}0036E: La désinstallation du paquet %1 avec apt-get a échoué."
MSG_ZH[$MSG_PACKAGE_UNINSTALL_FAILED]="${MSG_PRF}0036E: 使用apt-get卸载软件包 %1 失败."
MSG_ES[$MSG_PACKAGE_UNINSTALL_FAILED]="${MSG_PRF}0036E: Error en la desinstalación del paquete %1 con apt-get."
MSG_IT[$MSG_PACKAGE_UNINSTALL_FAILED]="${MSG_PRF}0036E: Disinstallazione del pacchetto %1 con apt-get non riuscita."

MSG_PACKAGE_INDEX_UPDATE_FAILED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_INDEX_UPDATE_FAILED]="${MSG_PRF}0037E: Update of the package index with apt-get update failed."
MSG_DE[$MSG_PACKAGE_INDEX_UPDATE_FAILED]="${MSG_PRF}0037E: Aktualisierung des Paketindex mit apt-get update fehlgeschlagen."
MSG_FI[$MSG_PACKAGE_INDEX_UPDATE_FAILED]="${MSG_PRF}0037E: Pakettihakemiston päivitys komennolla apt-get update epäonnistui."
MSG_FR[$MSG_PACKAGE_INDEX_UPDATE_FAILED]="${MSG_PRF}0037E: La mise à jour de l'index des paquets avec apt-get update a échoué."
MSG_ZH[$MSG_PACKAGE_INDEX_UPDATE_FAILED]="${MSG_PRF}0037E: 使用apt-get update更新软件包索引失败."
MSG_ES[$MSG_PACKAGE_INDEX_UPDATE_FAILED]="${MSG_PRF}0037E: Error al actualizar el índice de paquetes con apt-get update."
MSG_IT[$MSG_PACKAGE_INDEX_UPDATE_FAILED]="${MSG_PRF}0037E: Aggiornamento dell'indice dei pacchetti con apt-get update non riuscito."

MSG_PACKAGE_INDEX_UPDATING=$((SCNT++))
MSG_EN[$MSG_PACKAGE_INDEX_UPDATING]="${MSG_PRF}0065I: Updating the package index..."
MSG_DE[$MSG_PACKAGE_INDEX_UPDATING]="${MSG_PRF}0065I: Der Paketindex wird aktualisiert..."
MSG_FI[$MSG_PACKAGE_INDEX_UPDATING]="${MSG_PRF}0065I: Päivitetään pakettihakemistoa..."
MSG_FR[$MSG_PACKAGE_INDEX_UPDATING]="${MSG_PRF}0065I: Mise à jour de l'index des paquets..."
MSG_ZH[$MSG_PACKAGE_INDEX_UPDATING]="${MSG_PRF}0065I: 正在更新软件包索引..."
MSG_ES[$MSG_PACKAGE_INDEX_UPDATING]="${MSG_PRF}0065I: Actualizando el índice de paquetes..."
MSG_IT[$MSG_PACKAGE_INDEX_UPDATING]="${MSG_PRF}0065I: Aggiornamento dell'indice dei pacchetti..."

MSG_PACKAGE_VERSION_UNKNOWN=$((SCNT++))
MSG_EN[$MSG_PACKAGE_VERSION_UNKNOWN]="${MSG_PRF}0067E: Version %1 of $RASPIBACKUP_NAME isn't available. Available versions: %2"
MSG_DE[$MSG_PACKAGE_VERSION_UNKNOWN]="${MSG_PRF}0067E: Version %1 von $RASPIBACKUP_NAME ist nicht verfügbar. Verfügbare Versionen: %2"
MSG_FI[$MSG_PACKAGE_VERSION_UNKNOWN]="${MSG_PRF}0067E: Kohteen $RASPIBACKUP_NAME versiota %1 ei ole saatavilla. Saatavilla olevat versiot: %2"
MSG_FR[$MSG_PACKAGE_VERSION_UNKNOWN]="${MSG_PRF}0067E: La version %1 de $RASPIBACKUP_NAME n'est pas disponible. Versions disponibles : %2"
MSG_ZH[$MSG_PACKAGE_VERSION_UNKNOWN]="${MSG_PRF}0067E: $RASPIBACKUP_NAME 的版本 %1 不可用. 可用版本: %2"
MSG_ES[$MSG_PACKAGE_VERSION_UNKNOWN]="${MSG_PRF}0067E: La versión %1 de $RASPIBACKUP_NAME no está disponible. Versiones disponibles: %2"
MSG_IT[$MSG_PACKAGE_VERSION_UNKNOWN]="${MSG_PRF}0067E: La versione %1 di $RASPIBACKUP_NAME non è disponibile. Versioni disponibili: %2"

MSG_PACKAGE_VERSION_DEPRECATED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_VERSION_DEPRECATED]="${MSG_PRF}0068E: Version %1 of $RASPIBACKUP_NAME has a severe bug and isn't installed."
MSG_DE[$MSG_PACKAGE_VERSION_DEPRECATED]="${MSG_PRF}0068E: Version %1 von $RASPIBACKUP_NAME hat einen gravierenden Fehler und wird nicht installiert."
MSG_FI[$MSG_PACKAGE_VERSION_DEPRECATED]="${MSG_PRF}0068E: Kohteen $RASPIBACKUP_NAME versiossa %1 on vakava bugi, eikä sitä asenneta."
MSG_FR[$MSG_PACKAGE_VERSION_DEPRECATED]="${MSG_PRF}0068E: La version %1 de $RASPIBACKUP_NAME a un bogue grave et n'est pas installée."
MSG_ZH[$MSG_PACKAGE_VERSION_DEPRECATED]="${MSG_PRF}0068E: $RASPIBACKUP_NAME 的版本 %1 有严重错误, 不会被安装."
MSG_ES[$MSG_PACKAGE_VERSION_DEPRECATED]="${MSG_PRF}0068E: La versión %1 de $RASPIBACKUP_NAME tiene un error grave y no se instala."
MSG_IT[$MSG_PACKAGE_VERSION_DEPRECATED]="${MSG_PRF}0068E: La versione %1 di $RASPIBACKUP_NAME ha un errore grave e non viene installata."

MSG_PACKAGE_VERSION_INSTALLED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_VERSION_INSTALLED]="${MSG_PRF}0069I: $RASPIBACKUP_NAME %1 is already installed."
MSG_DE[$MSG_PACKAGE_VERSION_INSTALLED]="${MSG_PRF}0069I: $RASPIBACKUP_NAME %1 ist bereits installiert."
MSG_FI[$MSG_PACKAGE_VERSION_INSTALLED]="${MSG_PRF}0069I: $RASPIBACKUP_NAME %1 on jo asennettu."
MSG_FR[$MSG_PACKAGE_VERSION_INSTALLED]="${MSG_PRF}0069I: $RASPIBACKUP_NAME %1 est déjà installé."
MSG_ZH[$MSG_PACKAGE_VERSION_INSTALLED]="${MSG_PRF}0069I: $RASPIBACKUP_NAME %1 已经安装."
MSG_ES[$MSG_PACKAGE_VERSION_INSTALLED]="${MSG_PRF}0069I: $RASPIBACKUP_NAME %1 ya está instalado."
MSG_IT[$MSG_PACKAGE_VERSION_INSTALLED]="${MSG_PRF}0069I: $RASPIBACKUP_NAME %1 è già installato."

MSG_PACKAGE_VERSION_KEPT=$((SCNT++))
MSG_EN[$MSG_PACKAGE_VERSION_KEPT]="${MSG_PRF}0070W: $RASPIBACKUP_NAME %1 was installed and is kept at this version. Use the update menu or option -U of $MYSELF to update it."
MSG_DE[$MSG_PACKAGE_VERSION_KEPT]="${MSG_PRF}0070W: $RASPIBACKUP_NAME %1 wurde installiert und bleibt auf dieser Version. Aktualisiere es mit dem Update Menü oder der Option -U von $MYSELF."
MSG_FI[$MSG_PACKAGE_VERSION_KEPT]="${MSG_PRF}0070W: $RASPIBACKUP_NAME %1 asennettiin ja pidetään tässä versiossa. Päivitä se päivitysvalikolla tai komennon $MYSELF valinnalla -U."
MSG_FR[$MSG_PACKAGE_VERSION_KEPT]="${MSG_PRF}0070W: $RASPIBACKUP_NAME %1 a été installé et reste à cette version. Mettez-le à jour avec le menu de mise à jour ou l'option -U de $MYSELF."
MSG_ZH[$MSG_PACKAGE_VERSION_KEPT]="${MSG_PRF}0070W: $RASPIBACKUP_NAME %1 已安装并保持在此版本. 使用更新菜单或 $MYSELF 的选项 -U 进行更新."
MSG_ES[$MSG_PACKAGE_VERSION_KEPT]="${MSG_PRF}0070W: $RASPIBACKUP_NAME %1 se ha instalado y se mantiene en esta versión. Actualícelo con el menú de actualización o la opción -U de $MYSELF."
MSG_IT[$MSG_PACKAGE_VERSION_KEPT]="${MSG_PRF}0070W: $RASPIBACKUP_NAME %1 è stato installato e viene mantenuto a questa versione. Aggiornarlo con il menu di aggiornamento o l'opzione -U di $MYSELF."

MSG_PACKAGE_HOLD_FAILED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_HOLD_FAILED]="${MSG_PRF}0038E: apt-mark hold of package %1 failed."
MSG_DE[$MSG_PACKAGE_HOLD_FAILED]="${MSG_PRF}0038E: apt-mark hold des Pakets %1 fehlgeschlagen."
MSG_FI[$MSG_PACKAGE_HOLD_FAILED]="${MSG_PRF}0038E: Paketin %1 apt-mark hold epäonnistui."
MSG_FR[$MSG_PACKAGE_HOLD_FAILED]="${MSG_PRF}0038E: apt-mark hold du paquet %1 a échoué."
MSG_ZH[$MSG_PACKAGE_HOLD_FAILED]="${MSG_PRF}0038E: 软件包 %1 的apt-mark hold失败."
MSG_ES[$MSG_PACKAGE_HOLD_FAILED]="${MSG_PRF}0038E: Error en apt-mark hold del paquete %1."
MSG_IT[$MSG_PACKAGE_HOLD_FAILED]="${MSG_PRF}0038E: apt-mark hold del pacchetto %1 non riuscito."

# messages of the maintainer scripts of the package, see option --package-message
MSG_PACKAGE_INSTALLED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_INSTALLED]="${MSG_PRF}0071I: $RASPIBACKUP_NAME installed. Configure it with 'sudo raspiBackupConfig'"
MSG_DE[$MSG_PACKAGE_INSTALLED]="${MSG_PRF}0071I: $RASPIBACKUP_NAME ist installiert. Konfiguriere es mit 'sudo raspiBackupConfig'"
MSG_FI[$MSG_PACKAGE_INSTALLED]="${MSG_PRF}0071I: $RASPIBACKUP_NAME on asennettu. Määritä se komennolla 'sudo raspiBackupConfig'"
MSG_FR[$MSG_PACKAGE_INSTALLED]="${MSG_PRF}0071I: $RASPIBACKUP_NAME est installé. Configurez-le avec 'sudo raspiBackupConfig'"
MSG_ZH[$MSG_PACKAGE_INSTALLED]="${MSG_PRF}0071I: $RASPIBACKUP_NAME 已安装. 请使用 'sudo raspiBackupConfig' 进行配置"
MSG_ES[$MSG_PACKAGE_INSTALLED]="${MSG_PRF}0071I: $RASPIBACKUP_NAME está instalado. Configúrelo con 'sudo raspiBackupConfig'"
MSG_IT[$MSG_PACKAGE_INSTALLED]="${MSG_PRF}0071I: $RASPIBACKUP_NAME è installato. Configurarlo con 'sudo raspiBackupConfig'"

MSG_PACKAGE_UPDATED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_UPDATED]="${MSG_PRF}0072I: $RASPIBACKUP_NAME updated. Change the configuration with 'sudo raspiBackupConfig'"
MSG_DE[$MSG_PACKAGE_UPDATED]="${MSG_PRF}0072I: $RASPIBACKUP_NAME ist aktualisiert. Ändere die Konfiguration mit 'sudo raspiBackupConfig'"
MSG_FI[$MSG_PACKAGE_UPDATED]="${MSG_PRF}0072I: $RASPIBACKUP_NAME on päivitetty. Muuta asetuksia komennolla 'sudo raspiBackupConfig'"
MSG_FR[$MSG_PACKAGE_UPDATED]="${MSG_PRF}0072I: $RASPIBACKUP_NAME est mis à jour. Modifiez la configuration avec 'sudo raspiBackupConfig'"
MSG_ZH[$MSG_PACKAGE_UPDATED]="${MSG_PRF}0072I: $RASPIBACKUP_NAME 已更新. 请使用 'sudo raspiBackupConfig' 修改配置"
MSG_ES[$MSG_PACKAGE_UPDATED]="${MSG_PRF}0072I: $RASPIBACKUP_NAME está actualizado. Cambie la configuración con 'sudo raspiBackupConfig'"
MSG_IT[$MSG_PACKAGE_UPDATED]="${MSG_PRF}0072I: $RASPIBACKUP_NAME è aggiornato. Modificare la configurazione con 'sudo raspiBackupConfig'"

MSG_PACKAGE_MIGRATED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_MIGRATED]="${MSG_PRF}0073I: $RASPIBACKUP_NAME installed without apt was migrated to the Debian package. Revert the migration with 'sudo raspiBackupConfig -M' or menu M3 (P6)"
MSG_DE[$MSG_PACKAGE_MIGRATED]="${MSG_PRF}0073I: Das ohne apt installierte $RASPIBACKUP_NAME wurde auf das Debian-Paket migriert. Mache die Migration mit 'sudo raspiBackupConfig -M' oder Menü M3 (P6) rückgängig"
MSG_FI[$MSG_PACKAGE_MIGRATED]="${MSG_PRF}0073I: Ilman apt:ia asennettu $RASPIBACKUP_NAME siirrettiin Debian-pakettiin. Peru siirto komennolla 'sudo raspiBackupConfig -M' tai valikosta M3 (P6)"
MSG_FR[$MSG_PACKAGE_MIGRATED]="${MSG_PRF}0073I: $RASPIBACKUP_NAME installé sans apt a été migré vers le paquet Debian. Annulez la migration avec 'sudo raspiBackupConfig -M' ou le menu M3 (P6)"
MSG_ZH[$MSG_PACKAGE_MIGRATED]="${MSG_PRF}0073I: 未通过 apt 安装的 $RASPIBACKUP_NAME 已迁移到 Debian 软件包. 可以使用 'sudo raspiBackupConfig -M' 或菜单 M3 (P6) 撤销迁移"
MSG_ES[$MSG_PACKAGE_MIGRATED]="${MSG_PRF}0073I: $RASPIBACKUP_NAME instalado sin apt se ha migrado al paquete Debian. Deshaga la migración con 'sudo raspiBackupConfig -M' o el menú M3 (P6)"
MSG_IT[$MSG_PACKAGE_MIGRATED]="${MSG_PRF}0073I: $RASPIBACKUP_NAME installato senza apt è stato migrato al pacchetto Debian. Annullare la migrazione con 'sudo raspiBackupConfig -M' o il menu M3 (P6)"

MSG_MIGRATION_NOT_REVERTIBLE=$((SCNT++))
MSG_EN[$MSG_MIGRATION_NOT_REVERTIBLE]="${MSG_PRF}0074E: $RASPIBACKUP_NAME wasn't migrated from an installation without apt to the Debian package $PACKAGE_NAME. There is no migration to revert."
MSG_DE[$MSG_MIGRATION_NOT_REVERTIBLE]="${MSG_PRF}0074E: $RASPIBACKUP_NAME wurde nicht von einer Installation ohne apt auf das Debian-Paket $PACKAGE_NAME migriert. Es gibt keine Migration, die rückgängig gemacht werden kann."
MSG_FI[$MSG_MIGRATION_NOT_REVERTIBLE]="${MSG_PRF}0074E: $RASPIBACKUP_NAME ei ole siirretty ilman apt:ia tehdystä asennuksesta Debian-pakettiin $PACKAGE_NAME. Peruttavaa siirtoa ei ole."
MSG_FR[$MSG_MIGRATION_NOT_REVERTIBLE]="${MSG_PRF}0074E: $RASPIBACKUP_NAME n'a pas été migré d'une installation sans apt vers le paquet Debian $PACKAGE_NAME. Il n'y a aucune migration à annuler."
MSG_ZH[$MSG_MIGRATION_NOT_REVERTIBLE]="${MSG_PRF}0074E: $RASPIBACKUP_NAME 并非从未通过 apt 的安装迁移到 Debian 软件包 $PACKAGE_NAME. 没有可撤销的迁移."
MSG_ES[$MSG_MIGRATION_NOT_REVERTIBLE]="${MSG_PRF}0074E: $RASPIBACKUP_NAME no se migró de una instalación sin apt al paquete Debian $PACKAGE_NAME. No hay ninguna migración que deshacer."
MSG_IT[$MSG_MIGRATION_NOT_REVERTIBLE]="${MSG_PRF}0074E: $RASPIBACKUP_NAME non è stato migrato da un'installazione senza apt al pacchetto Debian $PACKAGE_NAME. Non c'è nessuna migrazione da annullare."

MSG_MIGRATION_REVERT_FAILED=$((SCNT++))
MSG_EN[$MSG_MIGRATION_REVERT_FAILED]="${MSG_PRF}0075E: The revert of the migration failed with rc %1. See the messages above."
MSG_DE[$MSG_MIGRATION_REVERT_FAILED]="${MSG_PRF}0075E: Die Migration konnte nicht rückgängig gemacht werden (rc %1). Siehe die Meldungen oben."
MSG_FI[$MSG_MIGRATION_REVERT_FAILED]="${MSG_PRF}0075E: Siirron peruminen epäonnistui (rc %1). Katso yllä olevat viestit."
MSG_FR[$MSG_MIGRATION_REVERT_FAILED]="${MSG_PRF}0075E: L'annulation de la migration a échoué (rc %1). Voir les messages ci-dessus."
MSG_ZH[$MSG_MIGRATION_REVERT_FAILED]="${MSG_PRF}0075E: 撤销迁移失败 (rc %1). 请查看上面的信息."
MSG_ES[$MSG_MIGRATION_REVERT_FAILED]="${MSG_PRF}0075E: No se pudo deshacer la migración (rc %1). Consulte los mensajes anteriores."
MSG_IT[$MSG_MIGRATION_REVERT_FAILED]="${MSG_PRF}0075E: L'annullamento della migrazione non è riuscito (rc %1). Vedere i messaggi sopra."

MSG_MIGRATION_REVERT_CONFIRM=$((SCNT++))	# question, the answer is added
MSG_EN[$MSG_MIGRATION_REVERT_CONFIRM]="Revert the migration? The Debian package $PACKAGE_NAME %1 and its apt repository are removed and $RASPIBACKUP_NAME %2 installed without apt is restored with its configuration, extensions and timer. raspiBackupConfig is removed too, raspiBackupInstallUI configures $RASPIBACKUP_NAME again."
MSG_DE[$MSG_MIGRATION_REVERT_CONFIRM]="Soll die Migration rückgängig gemacht werden? Das Debian-Paket $PACKAGE_NAME %1 und sein apt Repository werden entfernt und das ohne apt installierte $RASPIBACKUP_NAME %2 wird mit seiner Konfiguration, seinen Erweiterungen und seinem Timer wiederhergestellt. raspiBackupConfig wird auch entfernt, raspiBackupInstallUI konfiguriert $RASPIBACKUP_NAME dann wieder."
MSG_FI[$MSG_MIGRATION_REVERT_CONFIRM]="Perutaanko siirto? Debian-paketti $PACKAGE_NAME %1 ja sen apt-varasto poistetaan ja ilman apt:ia asennettu $RASPIBACKUP_NAME %2 palautetaan asetuksineen, laajennuksineen ja ajastimineen. Myös raspiBackupConfig poistetaan, raspiBackupInstallUI määrittää $RASPIBACKUP_NAME:n jälleen."
MSG_FR[$MSG_MIGRATION_REVERT_CONFIRM]="Annuler la migration ? Le paquet Debian $PACKAGE_NAME %1 et son dépôt apt sont supprimés et $RASPIBACKUP_NAME %2 installé sans apt est restauré avec sa configuration, ses extensions et son minuteur. raspiBackupConfig est également supprimé, raspiBackupInstallUI configure à nouveau $RASPIBACKUP_NAME."
MSG_ZH[$MSG_MIGRATION_REVERT_CONFIRM]="撤销迁移? 将删除 Debian 软件包 $PACKAGE_NAME %1 及其 apt 软件源, 并恢复未通过 apt 安装的 $RASPIBACKUP_NAME %2 及其配置、扩展和定时器. raspiBackupConfig 也会被删除, 之后由 raspiBackupInstallUI 配置 $RASPIBACKUP_NAME."
MSG_ES[$MSG_MIGRATION_REVERT_CONFIRM]="¿Deshacer la migración? Se eliminan el paquete Debian $PACKAGE_NAME %1 y su repositorio apt y se restaura $RASPIBACKUP_NAME %2 instalado sin apt con su configuración, extensiones y temporizador. raspiBackupConfig también se elimina, raspiBackupInstallUI vuelve a configurar $RASPIBACKUP_NAME."
MSG_IT[$MSG_MIGRATION_REVERT_CONFIRM]="Annullare la migrazione? Il pacchetto Debian $PACKAGE_NAME %1 e il suo repository apt vengono rimossi e $RASPIBACKUP_NAME %2 installato senza apt viene ripristinato con la sua configurazione, le estensioni e il timer. Anche raspiBackupConfig viene rimosso, raspiBackupInstallUI configura di nuovo $RASPIBACKUP_NAME."

MSG_PACKAGE_ALREADY_INSTALLED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_ALREADY_INSTALLED]="${MSG_PRF}0039I: $RASPIBACKUP_NAME %1 is already installed. Use option -U to update it."
MSG_DE[$MSG_PACKAGE_ALREADY_INSTALLED]="${MSG_PRF}0039I: $RASPIBACKUP_NAME %1 ist bereits installiert. Benutze Option -U um es zu aktualisieren."
MSG_FI[$MSG_PACKAGE_ALREADY_INSTALLED]="${MSG_PRF}0039I: $RASPIBACKUP_NAME %1 on jo asennettu. Päivitä se valitsimella -U."
MSG_FR[$MSG_PACKAGE_ALREADY_INSTALLED]="${MSG_PRF}0039I: $RASPIBACKUP_NAME %1 est déjà installé. Utilisez l'option -U pour le mettre à jour."
MSG_ZH[$MSG_PACKAGE_ALREADY_INSTALLED]="${MSG_PRF}0039I: $RASPIBACKUP_NAME %1 已安装. 请使用选项 -U 进行更新."
MSG_ES[$MSG_PACKAGE_ALREADY_INSTALLED]="${MSG_PRF}0039I: $RASPIBACKUP_NAME %1 ya está instalado. Use la opción -U para actualizarlo."
MSG_IT[$MSG_PACKAGE_ALREADY_INSTALLED]="${MSG_PRF}0039I: $RASPIBACKUP_NAME %1 è già installato. Usare l'opzione -U per aggiornarlo."

MSG_PACKAGE_UPGRADED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_UPGRADED]="${MSG_PRF}0040I: $RASPIBACKUP_NAME updated from %1 to %2."
MSG_DE[$MSG_PACKAGE_UPGRADED]="${MSG_PRF}0040I: $RASPIBACKUP_NAME von %1 auf %2 aktualisiert."
MSG_FI[$MSG_PACKAGE_UPGRADED]="${MSG_PRF}0040I: $RASPIBACKUP_NAME päivitetty versiosta %1 versioon %2."
MSG_FR[$MSG_PACKAGE_UPGRADED]="${MSG_PRF}0040I: $RASPIBACKUP_NAME mis à jour de %1 vers %2."
MSG_ZH[$MSG_PACKAGE_UPGRADED]="${MSG_PRF}0040I: $RASPIBACKUP_NAME 已从 %1 更新到 %2."
MSG_ES[$MSG_PACKAGE_UPGRADED]="${MSG_PRF}0040I: $RASPIBACKUP_NAME actualizado de %1 a %2."
MSG_IT[$MSG_PACKAGE_UPGRADED]="${MSG_PRF}0040I: $RASPIBACKUP_NAME aggiornato da %1 a %2."

MSG_PACKAGE_UP_TO_DATE=$((SCNT++))
MSG_EN[$MSG_PACKAGE_UP_TO_DATE]="${MSG_PRF}0041I: $RASPIBACKUP_NAME %1 is already the latest version."
MSG_DE[$MSG_PACKAGE_UP_TO_DATE]="${MSG_PRF}0041I: $RASPIBACKUP_NAME %1 ist bereits die neueste Version."
MSG_FI[$MSG_PACKAGE_UP_TO_DATE]="${MSG_PRF}0041I: $RASPIBACKUP_NAME %1 on jo uusin versio."
MSG_FR[$MSG_PACKAGE_UP_TO_DATE]="${MSG_PRF}0041I: $RASPIBACKUP_NAME %1 est déjà la version la plus récente."
MSG_ZH[$MSG_PACKAGE_UP_TO_DATE]="${MSG_PRF}0041I: $RASPIBACKUP_NAME %1 已是最新版本."
MSG_ES[$MSG_PACKAGE_UP_TO_DATE]="${MSG_PRF}0041I: $RASPIBACKUP_NAME %1 ya es la versión más reciente."
MSG_IT[$MSG_PACKAGE_UP_TO_DATE]="${MSG_PRF}0041I: $RASPIBACKUP_NAME %1 è già la versione più recente."

MSG_PACKAGE_HELD=$((SCNT++))
MSG_EN[$MSG_PACKAGE_HELD]="${MSG_PRF}0042W: $RASPIBACKUP_NAME was reverted to %1 and is kept at this version. Use the update menu or option -U of $MYSELF to update it."
MSG_DE[$MSG_PACKAGE_HELD]="${MSG_PRF}0042W: $RASPIBACKUP_NAME wurde auf %1 zurückgesetzt und bleibt auf dieser Version. Benutze das Update Menü oder die Option -U von $MYSELF um es zu aktualisieren."
MSG_FI[$MSG_PACKAGE_HELD]="${MSG_PRF}0042W: $RASPIBACKUP_NAME palautettiin versioon %1 ja pidetään tässä versiossa. Päivitä se $MYSELF:n versiovalikosta tai valitsimella -U."
MSG_FR[$MSG_PACKAGE_HELD]="${MSG_PRF}0042W: $RASPIBACKUP_NAME a été ramené à %1 et reste à cette version. Utilisez le menu de version ou l'option -U de $MYSELF pour le mettre à jour."
MSG_ZH[$MSG_PACKAGE_HELD]="${MSG_PRF}0042W: $RASPIBACKUP_NAME 已回退到 %1 并保持在此版本. 请使用 $MYSELF 的版本菜单或选项 -U 进行更新."
MSG_ES[$MSG_PACKAGE_HELD]="${MSG_PRF}0042W: $RASPIBACKUP_NAME ha vuelto a %1 y se mantiene en esta versión. Use el menú de actualización o la opción -U de $MYSELF para actualizarlo."
MSG_IT[$MSG_PACKAGE_HELD]="${MSG_PRF}0042W: $RASPIBACKUP_NAME è stato riportato a %1 e viene mantenuto a questa versione. Usare il menu di aggiornamento o l'opzione -U di $MYSELF per aggiornarlo."

MSG_PACKAGE_NOT_AVAILABLE=$((SCNT++))
MSG_EN[$MSG_PACKAGE_NOT_AVAILABLE]="(Not available)"
MSG_DE[$MSG_PACKAGE_NOT_AVAILABLE]="(Nicht verfügbar)"
MSG_FI[$MSG_PACKAGE_NOT_AVAILABLE]="(Ei saatavilla)"
MSG_FR[$MSG_PACKAGE_NOT_AVAILABLE]="(Non disponible)"
MSG_ZH[$MSG_PACKAGE_NOT_AVAILABLE]="(不可用)"
MSG_ES[$MSG_PACKAGE_NOT_AVAILABLE]="(No disponible)"
MSG_IT[$MSG_PACKAGE_NOT_AVAILABLE]="(Non disponibile)"

MSG_PACKAGE_CONFIRM_VERSION=$((SCNT++))
MSG_EN[$MSG_PACKAGE_CONFIRM_VERSION]="Replace $RASPIBACKUP_NAME %1 with %2?"
MSG_DE[$MSG_PACKAGE_CONFIRM_VERSION]="Soll $RASPIBACKUP_NAME %1 durch %2 ersetzt werden?"
MSG_FI[$MSG_PACKAGE_CONFIRM_VERSION]="Korvataanko $RASPIBACKUP_NAME %1 versiolla %2?"
MSG_FR[$MSG_PACKAGE_CONFIRM_VERSION]="Remplacer $RASPIBACKUP_NAME %1 par %2 ?"
MSG_ZH[$MSG_PACKAGE_CONFIRM_VERSION]="是否将 $RASPIBACKUP_NAME %1 替换为 %2?"
MSG_ES[$MSG_PACKAGE_CONFIRM_VERSION]="¿Reemplazar $RASPIBACKUP_NAME %1 por %2?"
MSG_IT[$MSG_PACKAGE_CONFIRM_VERSION]="Sostituire $RASPIBACKUP_NAME %1 con %2?"

MSG_PACKAGE_CONFIRM_PREVIOUS=$((SCNT++))
MSG_EN[$MSG_PACKAGE_CONFIRM_PREVIOUS]="Revert $RASPIBACKUP_NAME %1 to %2?${NL}${NL}Select 'Yes' to revert."
MSG_DE[$MSG_PACKAGE_CONFIRM_PREVIOUS]="Soll $RASPIBACKUP_NAME %1 auf %2 zurückgesetzt werden?${NL}${NL}Wähle 'Ja' zum Zurücksetzen."
MSG_FI[$MSG_PACKAGE_CONFIRM_PREVIOUS]="Palautetaanko $RASPIBACKUP_NAME %1 versioon %2?${NL}${NL}Valitse 'Kyllä' palauttaaksesi."
MSG_FR[$MSG_PACKAGE_CONFIRM_PREVIOUS]="Ramener $RASPIBACKUP_NAME %1 à %2 ?${NL}${NL}Sélectionnez 'Oui' pour revenir en arrière."
MSG_ZH[$MSG_PACKAGE_CONFIRM_PREVIOUS]="是否将 $RASPIBACKUP_NAME %1 回退到 %2?${NL}${NL}选择 'Yes' 进行回退."
MSG_ES[$MSG_PACKAGE_CONFIRM_PREVIOUS]="¿Volver de $RASPIBACKUP_NAME %1 a %2?${NL}${NL}Seleccione 'Sí' para volver."
MSG_IT[$MSG_PACKAGE_CONFIRM_PREVIOUS]="Riportare $RASPIBACKUP_NAME %1 a %2?${NL}${NL}Selezionare 'Sì' per tornare indietro."

MSG_CONFIG_MERGED=$((SCNT++))
MSG_EN[$MSG_CONFIG_MERGED]="${MSG_PRF}0043I: Configuration %1 updated from version %2 to %3. Previous configuration saved in %4."
MSG_DE[$MSG_CONFIG_MERGED]="${MSG_PRF}0043I: Konfiguration %1 von Version %2 auf %3 aktualisiert. Vorherige Konfiguration in %4 gesichert."
MSG_FI[$MSG_CONFIG_MERGED]="${MSG_PRF}0043I: Asetukset %1 päivitetty versiosta %2 versioon %3. Edelliset asetukset tallennettu kohteeseen %4."
MSG_FR[$MSG_CONFIG_MERGED]="${MSG_PRF}0043I: Configuration %1 mise à jour de la version %2 vers %3. Configuration précédente sauvegardée dans %4."
MSG_ZH[$MSG_CONFIG_MERGED]="${MSG_PRF}0043I: 配置 %1 已从版本 %2 更新到 %3. 先前的配置已保存到 %4."
MSG_ES[$MSG_CONFIG_MERGED]="${MSG_PRF}0043I: Configuración %1 actualizada de la versión %2 a la %3. Configuración anterior guardada en %4."
MSG_IT[$MSG_CONFIG_MERGED]="${MSG_PRF}0043I: Configurazione %1 aggiornata dalla versione %2 alla %3. Configurazione precedente salvata in %4."

MSG_CONFIG_OPTION_ADDED=$((SCNT++))
MSG_EN[$MSG_CONFIG_OPTION_ADDED]="${MSG_PRF}0044I: New option %1 added to the configuration."
MSG_DE[$MSG_CONFIG_OPTION_ADDED]="${MSG_PRF}0044I: Neue Option %1 zur Konfiguration hinzugefügt."
MSG_FI[$MSG_CONFIG_OPTION_ADDED]="${MSG_PRF}0044I: Uusi valinta %1 lisätty asetuksiin."
MSG_FR[$MSG_CONFIG_OPTION_ADDED]="${MSG_PRF}0044I: Nouvelle option %1 ajoutée à la configuration."
MSG_ZH[$MSG_CONFIG_OPTION_ADDED]="${MSG_PRF}0044I: 新选项 %1 已添加到配置中."
MSG_ES[$MSG_CONFIG_OPTION_ADDED]="${MSG_PRF}0044I: Nueva opción %1 añadida a la configuración."
MSG_IT[$MSG_CONFIG_OPTION_ADDED]="${MSG_PRF}0044I: Nuova opzione %1 aggiunta alla configurazione."

MSG_CONFIG_OPTION_DELETED=$((SCNT++))
MSG_EN[$MSG_CONFIG_OPTION_DELETED]="${MSG_PRF}0045I: Option %1 is obsolete and was commented out in the configuration."
MSG_DE[$MSG_CONFIG_OPTION_DELETED]="${MSG_PRF}0045I: Option %1 ist veraltet und wurde in der Konfiguration auskommentiert."
MSG_FI[$MSG_CONFIG_OPTION_DELETED]="${MSG_PRF}0045I: Valinta %1 on vanhentunut ja se kommentoitiin pois asetuksista."
MSG_FR[$MSG_CONFIG_OPTION_DELETED]="${MSG_PRF}0045I: L'option %1 est obsolète et a été mise en commentaire dans la configuration."
MSG_ZH[$MSG_CONFIG_OPTION_DELETED]="${MSG_PRF}0045I: 选项 %1 已过时, 已在配置中注释掉."
MSG_ES[$MSG_CONFIG_OPTION_DELETED]="${MSG_PRF}0045I: La opción %1 está obsoleta y se ha comentado en la configuración."
MSG_IT[$MSG_CONFIG_OPTION_DELETED]="${MSG_PRF}0045I: L'opzione %1 è obsoleta ed è stata commentata nella configurazione."

MSG_CONFIG_MERGE_FAILED=$((SCNT++))
MSG_EN[$MSG_CONFIG_MERGE_FAILED]="${MSG_PRF}0046E: Configuration %1 could not be updated with %2."
MSG_DE[$MSG_CONFIG_MERGE_FAILED]="${MSG_PRF}0046E: Konfiguration %1 konnte nicht mit %2 aktualisiert werden."
MSG_FI[$MSG_CONFIG_MERGE_FAILED]="${MSG_PRF}0046E: Asetuksia %1 ei voitu päivittää tiedostolla %2."
MSG_FR[$MSG_CONFIG_MERGE_FAILED]="${MSG_PRF}0046E: La configuration %1 n'a pas pu être mise à jour avec %2."
MSG_ZH[$MSG_CONFIG_MERGE_FAILED]="${MSG_PRF}0046E: 无法使用 %2 更新配置 %1."
MSG_ES[$MSG_CONFIG_MERGE_FAILED]="${MSG_PRF}0046E: No se pudo actualizar la configuración %1 con %2."
MSG_IT[$MSG_CONFIG_MERGE_FAILED]="${MSG_PRF}0046E: Impossibile aggiornare la configurazione %1 con %2."

MSG_CONFIG_MERGE_PENDING=$((SCNT++))
MSG_EN[$MSG_CONFIG_MERGE_PENDING]="${MSG_PRF}0047I: Configuration %1 has version %2 but the installed configuration template has version %3.${NL}${NL}\
Update the configuration now? New options are added, obsolete options are commented out and existing values are kept."
MSG_DE[$MSG_CONFIG_MERGE_PENDING]="${MSG_PRF}0047I: Konfiguration %1 hat Version %2, die installierte Konfigurationsvorlage aber Version %3.${NL}${NL}\
Soll die Konfiguration jetzt aktualisiert werden? Neue Optionen werden hinzugefügt, veraltete Optionen auskommentiert und bestehende Werte bleiben erhalten."
MSG_FI[$MSG_CONFIG_MERGE_PENDING]="${MSG_PRF}0047I: Asetusten %1 versio on %2, mutta asennetun asetuspohjan versio on %3.${NL}${NL}\
Päivitetäänkö asetukset nyt? Uudet valinnat lisätään, vanhentuneet valinnat kommentoidaan pois ja nykyiset arvot säilytetään."
MSG_FR[$MSG_CONFIG_MERGE_PENDING]="${MSG_PRF}0047I: La configuration %1 est en version %2 mais le modèle de configuration installé est en version %3.${NL}${NL}\
Mettre à jour la configuration maintenant ? Les nouvelles options sont ajoutées, les options obsolètes sont mises en commentaire et les valeurs existantes sont conservées."
MSG_ZH[$MSG_CONFIG_MERGE_PENDING]="${MSG_PRF}0047I: 配置 %1 的版本为 %2, 但已安装的配置模板版本为 %3.${NL}${NL}\
现在更新配置吗? 将添加新选项, 注释掉过时的选项, 并保留现有的值."
MSG_ES[$MSG_CONFIG_MERGE_PENDING]="${MSG_PRF}0047I: La configuración %1 tiene la versión %2, pero la plantilla de configuración instalada tiene la versión %3.${NL}${NL}\
¿Actualizar la configuración ahora? Se añaden las opciones nuevas, se comentan las opciones obsoletas y se conservan los valores existentes."
MSG_IT[$MSG_CONFIG_MERGE_PENDING]="${MSG_PRF}0047I: La configurazione %1 ha la versione %2, ma il modello di configurazione installato ha la versione %3.${NL}${NL}\
Aggiornare ora la configurazione? Le nuove opzioni vengono aggiunte, quelle obsolete commentate e i valori esistenti mantenuti."


MSG_PACKAGE_NO_PREVIOUS=$((SCNT++))
MSG_EN[$MSG_PACKAGE_NO_PREVIOUS]="${MSG_PRF}0048E: No previous release of $RASPIBACKUP_NAME %1 available."
MSG_DE[$MSG_PACKAGE_NO_PREVIOUS]="${MSG_PRF}0048E: Kein vorheriges Release von $RASPIBACKUP_NAME %1 verfügbar."
MSG_FI[$MSG_PACKAGE_NO_PREVIOUS]="${MSG_PRF}0048E: $RASPIBACKUP_NAME %1:lle ei ole saatavilla edellistä julkaisua."
MSG_FR[$MSG_PACKAGE_NO_PREVIOUS]="${MSG_PRF}0048E: Aucune version précédente de $RASPIBACKUP_NAME %1 disponible."
MSG_ZH[$MSG_PACKAGE_NO_PREVIOUS]="${MSG_PRF}0048E: $RASPIBACKUP_NAME %1 没有可用的上一个版本."
MSG_ES[$MSG_PACKAGE_NO_PREVIOUS]="${MSG_PRF}0048E: No hay ninguna versión publicada anterior a $RASPIBACKUP_NAME %1."
MSG_IT[$MSG_PACKAGE_NO_PREVIOUS]="${MSG_PRF}0048E: Nessun rilascio precedente di $RASPIBACKUP_NAME %1 disponibile."

MSG_PACKAGE_REQUIRED=$((SCNT++))
MSG_EN[$MSG_PACKAGE_REQUIRED]="${MSG_PRF}0049E: Option %1 requires $RASPIBACKUP_NAME to be installed as Debian package $PACKAGE_NAME."
MSG_DE[$MSG_PACKAGE_REQUIRED]="${MSG_PRF}0049E: Option %1 erfordert, dass $RASPIBACKUP_NAME als Debian Paket $PACKAGE_NAME installiert ist."
MSG_FI[$MSG_PACKAGE_REQUIRED]="${MSG_PRF}0049E: Valinta %1 edellyttää, että $RASPIBACKUP_NAME on asennettu Debian-pakettina $PACKAGE_NAME."
MSG_FR[$MSG_PACKAGE_REQUIRED]="${MSG_PRF}0049E: L'option %1 nécessite que $RASPIBACKUP_NAME soit installé en tant que paquet Debian $PACKAGE_NAME."
MSG_ZH[$MSG_PACKAGE_REQUIRED]="${MSG_PRF}0049E: 选项 %1 要求 $RASPIBACKUP_NAME 以Debian软件包 $PACKAGE_NAME 的形式安装."
MSG_ES[$MSG_PACKAGE_REQUIRED]="${MSG_PRF}0049E: La opción %1 requiere que $RASPIBACKUP_NAME esté instalado como paquete Debian $PACKAGE_NAME."
MSG_IT[$MSG_PACKAGE_REQUIRED]="${MSG_PRF}0049E: L'opzione %1 richiede che $RASPIBACKUP_NAME sia installato come pacchetto Debian $PACKAGE_NAME."

MSG_PACKAGE_HELD_UPDATE=$((SCNT++))
MSG_EN[$MSG_PACKAGE_HELD_UPDATE]="${MSG_PRF}0050W: $RASPIBACKUP_NAME was reverted to %1 and is kept at this version. Update it to %2 anyway?"
MSG_DE[$MSG_PACKAGE_HELD_UPDATE]="${MSG_PRF}0050W: $RASPIBACKUP_NAME wurde auf %1 zurückgesetzt und bleibt auf dieser Version. Soll es trotzdem auf %2 aktualisiert werden?"
MSG_FI[$MSG_PACKAGE_HELD_UPDATE]="${MSG_PRF}0050W: $RASPIBACKUP_NAME palautettiin versioon %1 ja pidetään tässä versiossa. Päivitetäänkö se silti versioon %2?"
MSG_FR[$MSG_PACKAGE_HELD_UPDATE]="${MSG_PRF}0050W: $RASPIBACKUP_NAME a été ramené à %1 et reste à cette version. Le mettre quand même à jour vers %2 ?"
MSG_ZH[$MSG_PACKAGE_HELD_UPDATE]="${MSG_PRF}0050W: $RASPIBACKUP_NAME 已回退到 %1 并保持在此版本. 仍要更新到 %2 吗?"
MSG_ES[$MSG_PACKAGE_HELD_UPDATE]="${MSG_PRF}0050W: $RASPIBACKUP_NAME ha vuelto a %1 y se mantiene en esta versión. ¿Actualizarlo a %2 de todos modos?"
MSG_IT[$MSG_PACKAGE_HELD_UPDATE]="${MSG_PRF}0050W: $RASPIBACKUP_NAME è stato riportato a %1 e viene mantenuto a questa versione. Aggiornarlo comunque a %2?"

MSG_PACKAGE_HELD_REVERT=$((SCNT++))
MSG_EN[$MSG_PACKAGE_HELD_REVERT]="${MSG_PRF}0051W: $RASPIBACKUP_NAME was already reverted to %1 and is kept at this version. Revert it to %2 anyway?"
MSG_DE[$MSG_PACKAGE_HELD_REVERT]="${MSG_PRF}0051W: $RASPIBACKUP_NAME wurde bereits auf %1 zurückgesetzt und bleibt auf dieser Version. Soll es trotzdem auf %2 zurückgesetzt werden?"
MSG_FI[$MSG_PACKAGE_HELD_REVERT]="${MSG_PRF}0051W: $RASPIBACKUP_NAME palautettiin jo versioon %1 ja pidetään tässä versiossa. Palautetaanko se silti versioon %2?"
MSG_FR[$MSG_PACKAGE_HELD_REVERT]="${MSG_PRF}0051W: $RASPIBACKUP_NAME a déjà été ramené à %1 et reste à cette version. Le ramener quand même à %2 ?"
MSG_ZH[$MSG_PACKAGE_HELD_REVERT]="${MSG_PRF}0051W: $RASPIBACKUP_NAME 已回退到 %1 并保持在此版本. 仍要回退到 %2 吗?"
MSG_ES[$MSG_PACKAGE_HELD_REVERT]="${MSG_PRF}0051W: $RASPIBACKUP_NAME ya ha vuelto a %1 y se mantiene en esta versión. ¿Volver a %2 de todos modos?"
MSG_IT[$MSG_PACKAGE_HELD_REVERT]="${MSG_PRF}0051W: $RASPIBACKUP_NAME è già stato riportato a %1 e viene mantenuto a questa versione. Riportarlo comunque a %2?"

MSG_MIGRATE_QUESTION=$((SCNT++))
MSG_EN[$MSG_MIGRATE_QUESTION]="$RASPIBACKUP_NAME is installed without apt and doesn't get any updates.${NL}${NL}Migrate it now to the Debian package $PACKAGE_NAME?${NL}${NL}The configuration, the extensions and the backup timer are kept."
MSG_DE[$MSG_MIGRATE_QUESTION]="$RASPIBACKUP_NAME ist ohne apt installiert und erhält keine Aktualisierungen.${NL}${NL}Soll es jetzt auf das Debian Paket $PACKAGE_NAME umgestellt werden?${NL}${NL}Die Konfiguration, die Erweiterungen und der Backup Timer bleiben erhalten."
MSG_FI[$MSG_MIGRATE_QUESTION]="$RASPIBACKUP_NAME on asennettu ilman apt:ia eikä saa päivityksiä.${NL}${NL}Siirretäänkö se nyt Debian-pakettiin $PACKAGE_NAME?${NL}${NL}Asetukset, laajennukset ja varmuuskopioajastin säilytetään."
MSG_FR[$MSG_MIGRATE_QUESTION]="$RASPIBACKUP_NAME est installé sans apt et ne reçoit aucune mise à jour.${NL}${NL}Le migrer maintenant vers le paquet Debian $PACKAGE_NAME ?${NL}${NL}La configuration, les extensions et le minuteur de sauvegarde sont conservés."
MSG_ZH[$MSG_MIGRATE_QUESTION]="$RASPIBACKUP_NAME 未通过apt安装, 不会获得任何更新.${NL}${NL}现在迁移到Debian软件包 $PACKAGE_NAME 吗?${NL}${NL}配置, 扩展和备份定时器将被保留."
MSG_ES[$MSG_MIGRATE_QUESTION]="$RASPIBACKUP_NAME está instalado sin apt y no recibe actualizaciones.${NL}${NL}¿Migrarlo ahora al paquete Debian $PACKAGE_NAME?${NL}${NL}La configuración, las extensiones y el temporizador de copia de seguridad se conservan."
MSG_IT[$MSG_MIGRATE_QUESTION]="$RASPIBACKUP_NAME è installato senza apt e non riceve aggiornamenti.${NL}${NL}Migrarlo ora al pacchetto Debian $PACKAGE_NAME?${NL}${NL}La configurazione, le estensioni e il timer del backup vengono mantenuti."

MSG_MIGRATION_FINISHED=$((SCNT++))
MSG_EN[$MSG_MIGRATION_FINISHED]="${MSG_PRF}0052I: $RASPIBACKUP_NAME was migrated to Debian package %1. Update it with 'sudo raspiBackupConfig -U' or menu M3 from now on. Revert the migration with 'sudo raspiBackupConfig -M' or menu M3 (P6)."
MSG_DE[$MSG_MIGRATION_FINISHED]="${MSG_PRF}0052I: $RASPIBACKUP_NAME wurde auf das Debian Paket %1 umgestellt. Aktualisiere es ab jetzt mit 'sudo raspiBackupConfig -U' oder Menü M3. Mache die Migration mit 'sudo raspiBackupConfig -M' oder Menü M3 (P6) rückgängig."
MSG_FI[$MSG_MIGRATION_FINISHED]="${MSG_PRF}0052I: $RASPIBACKUP_NAME siirrettiin Debian-pakettiin %1. Päivitä se tästä lähtien komennolla 'sudo raspiBackupConfig -U' tai valikosta M3. Peru siirto komennolla 'sudo raspiBackupConfig -M' tai valikosta M3 (P6)."
MSG_FR[$MSG_MIGRATION_FINISHED]="${MSG_PRF}0052I: $RASPIBACKUP_NAME a été migré vers le paquet Debian %1. Mettez-le à jour désormais avec 'sudo raspiBackupConfig -U' ou le menu M3. Annulez la migration avec 'sudo raspiBackupConfig -M' ou le menu M3 (P6)."
MSG_ZH[$MSG_MIGRATION_FINISHED]="${MSG_PRF}0052I: $RASPIBACKUP_NAME 已迁移到Debian软件包 %1. 今后请使用 'sudo raspiBackupConfig -U' 或菜单 M3 进行更新. 可使用 'sudo raspiBackupConfig -M' 或菜单 M3 (P6) 撤销迁移."
MSG_ES[$MSG_MIGRATION_FINISHED]="${MSG_PRF}0052I: $RASPIBACKUP_NAME se ha migrado al paquete Debian %1. A partir de ahora, actualícelo con 'sudo raspiBackupConfig -U' o el menú M3. Deshaga la migración con 'sudo raspiBackupConfig -M' o el menú M3 (P6)."
MSG_IT[$MSG_MIGRATION_FINISHED]="${MSG_PRF}0052I: $RASPIBACKUP_NAME è stato migrato al pacchetto Debian %1. D'ora in poi aggiornarlo con 'sudo raspiBackupConfig -U' o il menu M3. Annullare la migrazione con 'sudo raspiBackupConfig -M' o il menu M3 (P6)."

MSG_PACKAGE_NO_PRE_RELEASE=$((SCNT++))
MSG_EN[$MSG_PACKAGE_NO_PRE_RELEASE]="${MSG_PRF}0053E: No pre-release of $RASPIBACKUP_NAME newer than %1 available."
MSG_DE[$MSG_PACKAGE_NO_PRE_RELEASE]="${MSG_PRF}0053E: Keine Vorabversion von $RASPIBACKUP_NAME neuer als %1 verfügbar."
MSG_FI[$MSG_PACKAGE_NO_PRE_RELEASE]="${MSG_PRF}0053E: $RASPIBACKUP_NAME:n versiota %1 uudempaa esijulkaisua ei ole saatavilla."
MSG_FR[$MSG_PACKAGE_NO_PRE_RELEASE]="${MSG_PRF}0053E: Aucune préversion de $RASPIBACKUP_NAME plus récente que %1 disponible."
MSG_ZH[$MSG_PACKAGE_NO_PRE_RELEASE]="${MSG_PRF}0053E: 没有比 %1 更新的 $RASPIBACKUP_NAME 预发布版本可用."
MSG_ES[$MSG_PACKAGE_NO_PRE_RELEASE]="${MSG_PRF}0053E: No hay ninguna versión preliminar de $RASPIBACKUP_NAME más reciente que %1."
MSG_IT[$MSG_PACKAGE_NO_PRE_RELEASE]="${MSG_PRF}0053E: Nessuna versione preliminare di $RASPIBACKUP_NAME più recente di %1 disponibile."

MSG_PACKAGE_NO_REVERT_PRE_RELEASE=$((SCNT++))
MSG_EN[$MSG_PACKAGE_NO_REVERT_PRE_RELEASE]="${MSG_PRF}0054E: $RASPIBACKUP_NAME %1 can't be reverted to the current release. Only a pre-release newer than the current release can be reverted."
MSG_DE[$MSG_PACKAGE_NO_REVERT_PRE_RELEASE]="${MSG_PRF}0054E: $RASPIBACKUP_NAME %1 kann nicht auf das aktuelle Release zurückgesetzt werden. Nur eine Vorabversion, die neuer als das aktuelle Release ist, kann zurückgesetzt werden."
MSG_FI[$MSG_PACKAGE_NO_REVERT_PRE_RELEASE]="${MSG_PRF}0054E: $RASPIBACKUP_NAME %1:tä ei voi palauttaa nykyiseen julkaisuun. Vain nykyistä julkaisua uudemman esijulkaisun voi palauttaa."
MSG_FR[$MSG_PACKAGE_NO_REVERT_PRE_RELEASE]="${MSG_PRF}0054E: $RASPIBACKUP_NAME %1 ne peut pas être ramené à la version actuelle. Seule une préversion plus récente que la version actuelle peut être ramenée."
MSG_ZH[$MSG_PACKAGE_NO_REVERT_PRE_RELEASE]="${MSG_PRF}0054E: $RASPIBACKUP_NAME %1 无法回退到当前版本. 只有比当前版本更新的预发布版本才能回退."
MSG_ES[$MSG_PACKAGE_NO_REVERT_PRE_RELEASE]="${MSG_PRF}0054E: $RASPIBACKUP_NAME %1 no puede volver a la versión publicada actual. Solo se puede volver desde una versión preliminar más reciente que la versión publicada actual."
MSG_IT[$MSG_PACKAGE_NO_REVERT_PRE_RELEASE]="${MSG_PRF}0054E: $RASPIBACKUP_NAME %1 non può essere riportato al rilascio attuale. Solo una versione preliminare più recente del rilascio attuale può essere riportata indietro."

MSG_UNINSTALL_ALSO_DELETED=$((SCNT++))
MSG_EN[$MSG_UNINSTALL_ALSO_DELETED]="${MSG_PRF}0055I: Uninstall deletes the configuration, the timer and also: %1"
MSG_DE[$MSG_UNINSTALL_ALSO_DELETED]="${MSG_PRF}0055I: Die Deinstallation löscht die Konfiguration, den Timer und außerdem: %1"
MSG_FI[$MSG_UNINSTALL_ALSO_DELETED]="${MSG_PRF}0055I: Poisto poistaa asetukset, ajastimen ja lisäksi: %1"
MSG_FR[$MSG_UNINSTALL_ALSO_DELETED]="${MSG_PRF}0055I: La désinstallation supprime la configuration, le minuteur et aussi : %1"
MSG_ZH[$MSG_UNINSTALL_ALSO_DELETED]="${MSG_PRF}0055I: 卸载将删除配置, 定时器以及: %1"
MSG_ES[$MSG_UNINSTALL_ALSO_DELETED]="${MSG_PRF}0055I: La desinstalación borra la configuración, el temporizador y además: %1"
MSG_IT[$MSG_UNINSTALL_ALSO_DELETED]="${MSG_PRF}0055I: La disinstallazione elimina la configurazione, il timer e inoltre: %1"

MSG_FIX_INVALID_BRANCH=$((SCNT++))
MSG_EN[$MSG_FIX_INVALID_BRANCH]="${MSG_PRF}0056E: %1 isn't a fix branch like m_972."
MSG_DE[$MSG_FIX_INVALID_BRANCH]="${MSG_PRF}0056E: %1 ist kein Fixbranch wie m_972."
MSG_FI[$MSG_FIX_INVALID_BRANCH]="${MSG_PRF}0056E: %1 ei ole korjaushaara kuten m_972."
MSG_FR[$MSG_FIX_INVALID_BRANCH]="${MSG_PRF}0056E: %1 n'est pas une branche de correctif comme m_972."
MSG_ZH[$MSG_FIX_INVALID_BRANCH]="${MSG_PRF}0056E: %1 不是像 m_972 这样的修复分支."
MSG_ES[$MSG_FIX_INVALID_BRANCH]="${MSG_PRF}0056E: %1 no es una rama de corrección como m_972."
MSG_IT[$MSG_FIX_INVALID_BRANCH]="${MSG_PRF}0056E: %1 non è un branch di correzione come m_972."

MSG_FIX_NOT_FOUND=$((SCNT++))
MSG_EN[$MSG_FIX_NOT_FOUND]="${MSG_PRF}0057E: No fix of branch %1 found in %2."
MSG_DE[$MSG_FIX_NOT_FOUND]="${MSG_PRF}0057E: Kein Fix des Branches %1 in %2 gefunden."
MSG_FI[$MSG_FIX_NOT_FOUND]="${MSG_PRF}0057E: Haaran %1 korjausta ei löytynyt kohteesta %2."
MSG_FR[$MSG_FIX_NOT_FOUND]="${MSG_PRF}0057E: Aucun correctif de la branche %1 trouvé dans %2."
MSG_ZH[$MSG_FIX_NOT_FOUND]="${MSG_PRF}0057E: 在 %2 中未找到分支 %1 的修复."
MSG_ES[$MSG_FIX_NOT_FOUND]="${MSG_PRF}0057E: No se encontró ninguna corrección de la rama %1 en %2."
MSG_IT[$MSG_FIX_NOT_FOUND]="${MSG_PRF}0057E: Nessuna correzione del branch %1 trovata in %2."

MSG_FIX_INVALID=$((SCNT++))
MSG_EN[$MSG_FIX_INVALID]="${MSG_PRF}0058E: %1 isn't a fix of branch %2 signed with the key of the repository. It's not installed."
MSG_DE[$MSG_FIX_INVALID]="${MSG_PRF}0058E: %1 ist kein mit dem Schlüssel des Repositories signierter Fix des Branches %2. Er wird nicht installiert."
MSG_FI[$MSG_FIX_INVALID]="${MSG_PRF}0058E: %1 ei ole haaran %2 korjaus, joka on allekirjoitettu pakettivaraston avaimella. Sitä ei asenneta."
MSG_FR[$MSG_FIX_INVALID]="${MSG_PRF}0058E: %1 n'est pas un correctif de la branche %2 signé avec la clé du dépôt. Il n'est pas installé."
MSG_ZH[$MSG_FIX_INVALID]="${MSG_PRF}0058E: %1 不是使用软件源密钥签名的分支 %2 的修复. 不会安装."
MSG_ES[$MSG_FIX_INVALID]="${MSG_PRF}0058E: %1 no es una corrección de la rama %2 firmada con la clave del repositorio. No se instala."
MSG_IT[$MSG_FIX_INVALID]="${MSG_PRF}0058E: %1 non è una correzione del branch %2 firmata con la chiave del repository. Non viene installata."

MSG_FIX_INSTALLED=$((SCNT++))
MSG_EN[$MSG_FIX_INSTALLED]="${MSG_PRF}0059I: Fix %1 of branch %2 installed and kept at this version. Back to the release: raspiBackupConfig -R. After the fix is released: raspiBackupConfig -U."
MSG_DE[$MSG_FIX_INSTALLED]="${MSG_PRF}0059I: Fix %1 des Branches %2 installiert, er bleibt auf dieser Version. Zurück zum Release: raspiBackupConfig -R. Wenn der Fix veröffentlicht ist: raspiBackupConfig -U."
MSG_FI[$MSG_FIX_INSTALLED]="${MSG_PRF}0059I: Haaran %2 korjaus %1 asennettu ja se pidetään tässä versiossa. Takaisin julkaisuun: raspiBackupConfig -R. Kun korjaus on julkaistu: raspiBackupConfig -U."
MSG_FR[$MSG_FIX_INSTALLED]="${MSG_PRF}0059I: Correctif %1 de la branche %2 installé et conservé dans cette version. Retour à la version publiée: raspiBackupConfig -R. Une fois le correctif publié: raspiBackupConfig -U."
MSG_ZH[$MSG_FIX_INSTALLED]="${MSG_PRF}0059I: 已安装分支 %2 的修复 %1, 并将保持在此版本. 返回正式版本: raspiBackupConfig -R. 修复发布后: raspiBackupConfig -U."
MSG_ES[$MSG_FIX_INSTALLED]="${MSG_PRF}0059I: Corrección %1 de la rama %2 instalada y mantenida en esta versión. Volver a la versión publicada: raspiBackupConfig -R. Cuando se publique la corrección: raspiBackupConfig -U."
MSG_IT[$MSG_FIX_INSTALLED]="${MSG_PRF}0059I: Correzione %1 del branch %2 installata e mantenuta a questa versione. Ritorno al rilascio: raspiBackupConfig -R. Dopo il rilascio della correzione: raspiBackupConfig -U."

MSG_FIX_REPLACE=$((SCNT++))
MSG_EN[$MSG_FIX_REPLACE]="${MSG_PRF}0060W: Fix %1 of a branch is installed and kept at this version. Replace it by %2?"
MSG_DE[$MSG_FIX_REPLACE]="${MSG_PRF}0060W: Fix %1 eines Branches ist installiert und bleibt auf dieser Version. Soll er durch %2 ersetzt werden?"
MSG_FI[$MSG_FIX_REPLACE]="${MSG_PRF}0060W: Haaran korjaus %1 on asennettu ja se pidetään tässä versiossa. Korvataanko se versiolla %2?"
MSG_FR[$MSG_FIX_REPLACE]="${MSG_PRF}0060W: Le correctif %1 d'une branche est installé et conservé dans cette version. Le remplacer par %2?"
MSG_ZH[$MSG_FIX_REPLACE]="${MSG_PRF}0060W: 已安装某分支的修复 %1, 并保持在此版本. 是否用 %2 替换?"
MSG_ES[$MSG_FIX_REPLACE]="${MSG_PRF}0060W: La corrección %1 de una rama está instalada y se mantiene en esta versión. ¿Reemplazarla por %2?"
MSG_IT[$MSG_FIX_REPLACE]="${MSG_PRF}0060W: La correzione %1 di un branch è installata e mantenuta a questa versione. Sostituirla con %2?"

MSG_FIX_DOWNGRADE=$((SCNT++))
MSG_EN[$MSG_FIX_DOWNGRADE]="${MSG_PRF}0061W: The installed version %1 is newer than fix %2, maybe the fix is released already. Install the fix anyway?"
MSG_DE[$MSG_FIX_DOWNGRADE]="${MSG_PRF}0061W: Die installierte Version %1 ist neuer als Fix %2, vielleicht ist der Fix schon veröffentlicht. Soll der Fix trotzdem installiert werden?"
MSG_FI[$MSG_FIX_DOWNGRADE]="${MSG_PRF}0061W: Asennettu versio %1 on uudempi kuin korjaus %2, ehkä korjaus on jo julkaistu. Asennetaanko korjaus silti?"
MSG_FR[$MSG_FIX_DOWNGRADE]="${MSG_PRF}0061W: La version installée %1 est plus récente que le correctif %2, le correctif est peut-être déjà publié. Installer le correctif quand même?"
MSG_ZH[$MSG_FIX_DOWNGRADE]="${MSG_PRF}0061W: 已安装的版本 %1 比修复 %2 更新, 该修复可能已经发布. 仍然安装此修复?"
MSG_ES[$MSG_FIX_DOWNGRADE]="${MSG_PRF}0061W: La versión instalada %1 es más reciente que la corrección %2, quizás la corrección ya se ha publicado. ¿Instalar la corrección de todos modos?"
MSG_IT[$MSG_FIX_DOWNGRADE]="${MSG_PRF}0061W: La versione installata %1 è più recente della correzione %2, forse la correzione è già stata rilasciata. Installare comunque la correzione?"

MSG_FIX_ALREADY_INSTALLED=$((SCNT++))
MSG_EN[$MSG_FIX_ALREADY_INSTALLED]="${MSG_PRF}0062I: Fix %1 is already installed."
MSG_DE[$MSG_FIX_ALREADY_INSTALLED]="${MSG_PRF}0062I: Fix %1 ist bereits installiert."
MSG_FI[$MSG_FIX_ALREADY_INSTALLED]="${MSG_PRF}0062I: Korjaus %1 on jo asennettu."
MSG_FR[$MSG_FIX_ALREADY_INSTALLED]="${MSG_PRF}0062I: Le correctif %1 est déjà installé."
MSG_ZH[$MSG_FIX_ALREADY_INSTALLED]="${MSG_PRF}0062I: 修复 %1 已经安装."
MSG_ES[$MSG_FIX_ALREADY_INSTALLED]="${MSG_PRF}0062I: La corrección %1 ya está instalada."
MSG_IT[$MSG_FIX_ALREADY_INSTALLED]="${MSG_PRF}0062I: La correzione %1 è già installata."

DESCRIPTION_FIX=$((SCNT++))	# menu P7, like option -F
MSG_EN[$DESCRIPTION_FIX]="Enter the fix branch the developer asked you to test, e.g. m_972. The newest fix of the branch is installed and kept at this version: P2 reverts it to the release, P1 updates to the release after the fix is released."
MSG_DE[$DESCRIPTION_FIX]="Gib den Fix-Branch ein, den der Entwickler dich testen lässt, z.B. m_972. Der neueste Fix des Branches wird installiert und auf dieser Version gehalten: P2 kehrt zum Release zurück, P1 aktualisiert auf das Release, sobald der Fix veröffentlicht ist."
MSG_FI[$DESCRIPTION_FIX]="Anna korjaushaara, jota kehittäjä pyysi sinua testaamaan, esim. m_972. Haaran uusin korjaus asennetaan ja pidetään tässä versiossa: P2 palauttaa julkaisuun, P1 päivittää julkaisuun, kun korjaus on julkaistu."
MSG_FR[$DESCRIPTION_FIX]="Saisissez la branche du correctif que le développeur vous a demandé de tester, par ex. m_972. Le correctif le plus récent de la branche est installé et conservé à cette version : P2 revient à la version publiée, P1 met à jour vers la version publiée une fois le correctif publié."
MSG_ZH[$DESCRIPTION_FIX]="输入开发者请你测试的修复分支, 例如 m_972. 将安装该分支最新的修复并保持在此版本: P2 恢复到正式版本, 修复发布后 P1 更新到正式版本."
MSG_ES[$DESCRIPTION_FIX]="Introduzca la rama de la corrección que el desarrollador le pidió probar, p. ej. m_972. Se instala la corrección más reciente de la rama y se mantiene en esta versión: P2 vuelve a la versión publicada, P1 actualiza a la versión publicada cuando se publique la corrección."
MSG_IT[$DESCRIPTION_FIX]="Inserire il branch della correzione che lo sviluppatore ha chiesto di testare, ad es. m_972. Viene installata la correzione più recente del branch e mantenuta a questa versione: P2 torna alla release, P1 aggiorna alla release dopo che la correzione è stata pubblicata."

MSG_PRESS_ENTER=$((SCNT++))	# after console output of a menu action
MSG_EN[$MSG_PRESS_ENTER]="Press Enter to continue"
MSG_DE[$MSG_PRESS_ENTER]="Weiter mit der Eingabetaste"
MSG_FI[$MSG_PRESS_ENTER]="Jatka painamalla Enter"
MSG_FR[$MSG_PRESS_ENTER]="Appuyez sur Entrée pour continuer"
MSG_ZH[$MSG_PRESS_ENTER]="按回车键继续"
MSG_ES[$MSG_PRESS_ENTER]="Pulse Intro para continuar"
MSG_IT[$MSG_PRESS_ENTER]="Premere Invio per continuare"
MSG_APT_LOCK_WAIT=$((SCNT++))
MSG_EN[$MSG_APT_LOCK_WAIT]="${MSG_PRF}0063W: apt is in use by process %1 (%2). Retrying in %3 seconds (waited %4 of at most %5 seconds)."
MSG_DE[$MSG_APT_LOCK_WAIT]="${MSG_PRF}0063W: apt wird vom Prozess %1 (%2) benutzt. Neuer Versuch in %3 Sekunden (%4 von höchstens %5 Sekunden gewartet)."
MSG_FI[$MSG_APT_LOCK_WAIT]="${MSG_PRF}0063W: Prosessi %1 (%2) käyttää apt:ia. Uusi yritys %3 sekunnin kuluttua (odotettu %4 / enintään %5 sekuntia)."
MSG_FR[$MSG_APT_LOCK_WAIT]="${MSG_PRF}0063W: apt est utilisé par le processus %1 (%2). Nouvel essai dans %3 secondes (attendu %4 sur %5 secondes au maximum)."
MSG_ZH[$MSG_APT_LOCK_WAIT]="${MSG_PRF}0063W: apt 正被进程 %1 (%2) 使用. %3 秒后重试 (已等待 %4 秒, 最多 %5 秒)."
MSG_ES[$MSG_APT_LOCK_WAIT]="${MSG_PRF}0063W: apt está siendo usado por el proceso %1 (%2). Nuevo intento en %3 segundos (esperados %4 de un máximo de %5 segundos)."
MSG_IT[$MSG_APT_LOCK_WAIT]="${MSG_PRF}0063W: apt è in uso dal processo %1 (%2). Nuovo tentativo tra %3 secondi (attesi %4 di al massimo %5 secondi)."
MSG_APT_LOCK_TIMEOUT=$((SCNT++))
MSG_EN[$MSG_APT_LOCK_TIMEOUT]="${MSG_PRF}0064E: apt is still in use by process %1 (%2) after %3 seconds. Try again later."
MSG_DE[$MSG_APT_LOCK_TIMEOUT]="${MSG_PRF}0064E: apt wird nach %3 Sekunden immer noch vom Prozess %1 (%2) benutzt. Versuche es später noch einmal."
MSG_FI[$MSG_APT_LOCK_TIMEOUT]="${MSG_PRF}0064E: Prosessi %1 (%2) käyttää apt:ia yhä %3 sekunnin jälkeen. Yritä myöhemmin uudelleen."
MSG_FR[$MSG_APT_LOCK_TIMEOUT]="${MSG_PRF}0064E: apt est toujours utilisé par le processus %1 (%2) après %3 secondes. Réessayez plus tard."
MSG_ZH[$MSG_APT_LOCK_TIMEOUT]="${MSG_PRF}0064E: %3 秒后 apt 仍被进程 %1 (%2) 使用. 请稍后再试."
MSG_ES[$MSG_APT_LOCK_TIMEOUT]="${MSG_PRF}0064E: apt sigue siendo usado por el proceso %1 (%2) después de %3 segundos. Inténtelo de nuevo más tarde."
MSG_IT[$MSG_APT_LOCK_TIMEOUT]="${MSG_PRF}0064E: apt è ancora in uso dal processo %1 (%2) dopo %3 secondi. Riprovare più tardi."

MSG_QUERY_CHARS_YES_NO=$((SCNT++))
MSG_EN[$MSG_QUERY_CHARS_YES_NO]="(y/N)"
MSG_DE[$MSG_QUERY_CHARS_YES_NO]="(j/N)"
MSG_FI[$MSG_QUERY_CHARS_YES_NO]="(k/E)"
MSG_FR[$MSG_QUERY_CHARS_YES_NO]="(o/N)"
MSG_ZH[$MSG_QUERY_CHARS_YES_NO]="(y/N)"
MSG_ES[$MSG_QUERY_CHARS_YES_NO]="(s/N)"
MSG_IT[$MSG_QUERY_CHARS_YES_NO]="(s/N)"

MSG_ANSWER_CHARS_YES=$((SCNT++))
MSG_EN[$MSG_ANSWER_CHARS_YES]="Yy"
# shellcheck disable=SC2034 # used by name in getMessageText, keep in front of the last message
MSG_DE[$MSG_ANSWER_CHARS_YES]="JjYy"
# shellcheck disable=SC2034 # used by name in getMessageText, keep in front of the last message
MSG_FI[$MSG_ANSWER_CHARS_YES]="KkYy"
# shellcheck disable=SC2034 # used by name in getMessageText, keep in front of the last message
MSG_FR[$MSG_ANSWER_CHARS_YES]="OoYy"
# shellcheck disable=SC2034 # used by name in getMessageText, keep in front of the last message
MSG_ZH[$MSG_ANSWER_CHARS_YES]="Yy"
# shellcheck disable=SC2034 # used by name in getMessageText, keep in front of the last message
MSG_ES[$MSG_ANSWER_CHARS_YES]="SsYy"
# shellcheck disable=SC2034 # used by name in getMessageText, keep in front of the last message
MSG_IT[$MSG_ANSWER_CHARS_YES]="SsYy"


declare -A MENU_EN
declare -A MENU_DE
declare -A MENU_FI
declare -A MENU_FR
declare -A MENU_ZH
declare -A MENU_ES
declare -A MENU_IT

MCNT=0
MENU_UNDEFINED=$((MCNT++))
MENU_EN[$MENU_UNDEFINED]="Undefined menuid."
MENU_DE[$MENU_UNDEFINED]="Unbekannte menuid."
MENU_FI[$MENU_UNDEFINED]="Määrittämätön valikon id."
MENU_FR[$MENU_UNDEFINED]="Id du menu inconnu."
MENU_ZH[$MENU_UNDEFINED]="未定义的菜单id."
MENU_ES[$MENU_UNDEFINED]="ID de menú no definido."
MENU_IT[$MENU_UNDEFINED]="ID menu non definito."

MENU_LANGUAGE=$((MCNT++))
MENU_EN[$MENU_LANGUAGE]='"M1" "Language"'
MENU_DE[$MENU_LANGUAGE]='"M1" "Sprache"'
MENU_FI[$MENU_LANGUAGE]='"M1" "Kieli"'
MENU_FR[$MENU_LANGUAGE]='"M1" "Choisir la langue"'
MENU_ZH[$MENU_LANGUAGE]='"M1" "语言"'
MENU_ES[$MENU_LANGUAGE]='"M1" "Idioma"'
MENU_IT[$MENU_LANGUAGE]='"M1" "Lingua"'

MENU_CONFIGURE=$((MCNT++))
MENU_EN[$MENU_CONFIGURE]='"M2" "Configure major options"'
MENU_DE[$MENU_CONFIGURE]='"M2" "Konfiguriere die wichtigsten Optionen"'
MENU_FI[$MENU_CONFIGURE]='"M2" "Määritä pääasetukset"'
MENU_FR[$MENU_CONFIGURE]='"M2" "Configurer les options importantes"'
MENU_ZH[$MENU_CONFIGURE]='"M2" "设置主要选项"'
MENU_ES[$MENU_CONFIGURE]='"M2" "Configurar las opciones principales"'
MENU_IT[$MENU_CONFIGURE]='"M2" "Configura le opzioni principali"'

MENU_UNINSTALL=$((MCNT++))
MENU_EN[$MENU_UNINSTALL]='"M4" "Uninstall $RASPIBACKUP_NAME"'
MENU_DE[$MENU_UNINSTALL]='"M4" "Lösche $RASPIBACKUP_NAME"'
MENU_FI[$MENU_UNINSTALL]='"M4" "Poista $RASPIBACKUP_NAME -asennus"'
MENU_FR[$MENU_UNINSTALL]='"M4" "Supprimer $RASPIBACKUP_NAME"'
MENU_ZH[$MENU_UNINSTALL]='"M4" "卸载 $RASPIBACKUP_NAME"'
MENU_ES[$MENU_UNINSTALL]='"M4" "Desinstalar $RASPIBACKUP_NAME"'
MENU_IT[$MENU_UNINSTALL]='"M4" "Disinstalla $RASPIBACKUP_NAME"'

MENU_UPDATE=$((MCNT++))
MENU_EN[$MENU_UPDATE]='"M3" "Manage versions"'
MENU_DE[$MENU_UPDATE]='"M3" "Versionen verwalten"'
MENU_FI[$MENU_UPDATE]='"M3" "Hallitse versioita"'
MENU_FR[$MENU_UPDATE]='"M3" "Gérer les versions"'
MENU_ZH[$MENU_UPDATE]='"M3" "管理版本"'
MENU_ES[$MENU_UPDATE]='"M3" "Gestionar versiones"'
MENU_IT[$MENU_UPDATE]='"M3" "Gestisci versioni"'

MENU_ABOUT=$((MCNT++))
MENU_EN[$MENU_ABOUT]='"M9" "About and useful links"'
MENU_DE[$MENU_ABOUT]='"M9" "About und hilfreiche Links"'
MENU_FI[$MENU_ABOUT]='"M9" "Tietoja ja hyödyllisiä linkkejä"'
MENU_FR[$MENU_ABOUT]='"M9" "À propos et liens utiles"'
MENU_ZH[$MENU_ABOUT]='"M9" "关于&链接"'
MENU_ES[$MENU_ABOUT]='"M9" "Acerca de y enlaces útiles"'
MENU_IT[$MENU_ABOUT]='"M9" "Informazioni e link utili"'

MENU_REGULARBACKUP_ENABLE=$((MCNT++))
MENU_EN[$MENU_REGULARBACKUP_ENABLE]='"R1" "Enable regular backup"'
MENU_DE[$MENU_REGULARBACKUP_ENABLE]='"R1" "Regelmäßiges Backup einschalten"'
MENU_FI[$MENU_REGULARBACKUP_ENABLE]='"R1" "Ota käyttöön säännöllinen varmuuskopiointi"'
MENU_FR[$MENU_REGULARBACKUP_ENABLE]='"R1" "Activer une sauvegarde régulière"'
MENU_ZH[$MENU_REGULARBACKUP_ENABLE]='"R1" "开启定期备份"'
MENU_ES[$MENU_REGULARBACKUP_ENABLE]='"R1" "Activar la copia de seguridad periódica"'
MENU_IT[$MENU_REGULARBACKUP_ENABLE]='"R1" "Attiva il backup periodico"'

MENU_REGULARBACKUP_DISABLE=$((MCNT++))
MENU_EN[$MENU_REGULARBACKUP_DISABLE]='"R1" "Disable regular backup"'
MENU_DE[$MENU_REGULARBACKUP_DISABLE]='"R1" "Regelmäßiges Backup auschalten"'
MENU_FI[$MENU_REGULARBACKUP_DISABLE]='"R1" "Poista säännöllinen varmuuskopiointi käytöstä"'
MENU_FR[$MENU_REGULARBACKUP_DISABLE]='"R1" "Désactiver la sauvegarde régulière"'
MENU_ZH[$MENU_REGULARBACKUP_DISABLE]='"R1" "禁用定期备份"'
MENU_ES[$MENU_REGULARBACKUP_DISABLE]='"R1" "Desactivar la copia de seguridad periódica"'
MENU_IT[$MENU_REGULARBACKUP_DISABLE]='"R1" "Disattiva il backup periodico"'

MENU_CONFIG_DAY=$((MCNT++))
MENU_EN[$MENU_CONFIG_DAY]='"R2" "Weekday of regular backup"'
MENU_DE[$MENU_CONFIG_DAY]='"R2" "Wochentag des regelmäßigen Backups"'
MENU_FI[$MENU_CONFIG_DAY]='"R2" "Säännöllisen varmuuskopioinnin viikonpäivä"'
MENU_FR[$MENU_CONFIG_DAY]='"R2" "Choisir le jour de la semaine de la sauvegarde"'
MENU_ZH[$MENU_CONFIG_DAY]='"R2" "定期备份的星期"'
MENU_ES[$MENU_CONFIG_DAY]='"R2" "Día de la semana de la copia periódica"'
MENU_IT[$MENU_CONFIG_DAY]='"R2" "Giorno della settimana del backup periodico"'

MENU_CONFIG_TIME=$((MCNT++))
MENU_EN[$MENU_CONFIG_TIME]='"R3" "Time of regular backup"'
MENU_DE[$MENU_CONFIG_TIME]='"R3" "Zeit des regelmäßigen Backups"'
MENU_FI[$MENU_CONFIG_TIME]='"R3" "Säännöllisen varmuuskopioinnin kellonaika"'
MENU_FR[$MENU_CONFIG_TIME]='"R3" "Choisir une heure pour la sauvegarde"'
MENU_ZH[$MENU_CONFIG_TIME]='"R3" "定期备份的时间"'
MENU_ES[$MENU_CONFIG_TIME]='"R3" "Hora de la copia periódica"'
MENU_IT[$MENU_CONFIG_TIME]='"R3" "Ora del backup periodico"'

MENU_CONFIG_LANGUAGE_EN=$((MCNT++))
MENU_EN[$MENU_CONFIG_LANGUAGE_EN]='"EN" "English"'
MENU_DE[$MENU_CONFIG_LANGUAGE_EN]='"EN" "Englisch"'
MENU_FI[$MENU_CONFIG_LANGUAGE_EN]='"EN" "englanti"'
MENU_FR[$MENU_CONFIG_LANGUAGE_EN]='"EN" "Anglais"'
MENU_ZH[$MENU_CONFIG_LANGUAGE_EN]='"EN" "英语"'
MENU_ES[$MENU_CONFIG_LANGUAGE_EN]='"EN" "Inglés"'
MENU_IT[$MENU_CONFIG_LANGUAGE_EN]='"EN" "Inglese"'

MENU_CONFIG_LANGUAGE_DE=$((MCNT++))
MENU_EN[$MENU_CONFIG_LANGUAGE_DE]='"DE" "German"'
MENU_DE[$MENU_CONFIG_LANGUAGE_DE]='"DE" "Deutsch"'
MENU_FI[$MENU_CONFIG_LANGUAGE_DE]='"DE" "saksa"'
MENU_FR[$MENU_CONFIG_LANGUAGE_DE]='"DE" "Allemand"'
MENU_ZH[$MENU_CONFIG_LANGUAGE_DE]='"DE" "德语"'
MENU_ES[$MENU_CONFIG_LANGUAGE_DE]='"DE" "Alemán"'
MENU_IT[$MENU_CONFIG_LANGUAGE_DE]='"DE" "Tedesco"'

MENU_CONFIG_LANGUAGE_FI=$((MCNT++))
MENU_EN[$MENU_CONFIG_LANGUAGE_FI]='"FI" "Finnish"'
MENU_DE[$MENU_CONFIG_LANGUAGE_FI]='"FI" "Finnisch"'
MENU_FI[$MENU_CONFIG_LANGUAGE_FI]='"FI" "suomi"'
MENU_FR[$MENU_CONFIG_LANGUAGE_FI]='"FI" "Finnois"'
MENU_ZH[$MENU_CONFIG_LANGUAGE_FI]='"FI" "芬兰语"'
MENU_ES[$MENU_CONFIG_LANGUAGE_FI]='"FI" "Finés"'
MENU_IT[$MENU_CONFIG_LANGUAGE_FI]='"FI" "Finlandese"'

MENU_CONFIG_LANGUAGE_FR=$((MCNT++))
MENU_EN[$MENU_CONFIG_LANGUAGE_FR]='"FR" "French"'
MENU_DE[$MENU_CONFIG_LANGUAGE_FR]='"FR" "Französisch"'
MENU_FI[$MENU_CONFIG_LANGUAGE_FR]='"FR" "ranska"'
MENU_FR[$MENU_CONFIG_LANGUAGE_FR]='"FR" "Français"'
MENU_ZH[$MENU_CONFIG_LANGUAGE_FR]='"FR" "法语"'
MENU_ES[$MENU_CONFIG_LANGUAGE_FR]='"FR" "Francés"'
MENU_IT[$MENU_CONFIG_LANGUAGE_FR]='"FR" "Francese"'

MENU_CONFIG_LANGUAGE_ZH=$((MCNT++))
MENU_EN[$MENU_CONFIG_LANGUAGE_ZH]='"ZH" "Chinese"'
MENU_DE[$MENU_CONFIG_LANGUAGE_ZH]='"ZH" "Chinesisch"'
MENU_FI[$MENU_CONFIG_LANGUAGE_ZH]='"ZH" "kiina"'
MENU_FR[$MENU_CONFIG_LANGUAGE_ZH]='"ZH" "Chinois"'
MENU_ZH[$MENU_CONFIG_LANGUAGE_ZH]='"ZH" "中文"'
MENU_ES[$MENU_CONFIG_LANGUAGE_ZH]='"ZH" "Chino"'
MENU_IT[$MENU_CONFIG_LANGUAGE_ZH]='"ZH" "Cinese"'

MENU_CONFIG_LANGUAGE_ES=$((MCNT++))
MENU_EN[$MENU_CONFIG_LANGUAGE_ES]='"ES" "Spanish"'
MENU_DE[$MENU_CONFIG_LANGUAGE_ES]='"ES" "Spanisch"'
MENU_FI[$MENU_CONFIG_LANGUAGE_ES]='"ES" "espanja"'
MENU_FR[$MENU_CONFIG_LANGUAGE_ES]='"ES" "Espagnol"'
MENU_ZH[$MENU_CONFIG_LANGUAGE_ES]='"ES" "西班牙语"'
MENU_ES[$MENU_CONFIG_LANGUAGE_ES]='"ES" "Español"'
MENU_IT[$MENU_CONFIG_LANGUAGE_ES]='"ES" "Spagnolo"'

MENU_CONFIG_LANGUAGE_IT=$((MCNT++))
MENU_EN[$MENU_CONFIG_LANGUAGE_IT]='"IT" "Italian"'
MENU_DE[$MENU_CONFIG_LANGUAGE_IT]='"IT" "Italienisch"'
MENU_FI[$MENU_CONFIG_LANGUAGE_IT]='"IT" "italia"'
MENU_FR[$MENU_CONFIG_LANGUAGE_IT]='"IT" "Italien"'
MENU_ZH[$MENU_CONFIG_LANGUAGE_IT]='"IT" "意大利语"'
MENU_ES[$MENU_CONFIG_LANGUAGE_IT]='"IT" "Italiano"'
MENU_IT[$MENU_CONFIG_LANGUAGE_IT]='"IT" "Italiano"'



MENU_CONFIG_MESSAGE_N=$((MCNT++))
MENU_EN[$MENU_CONFIG_MESSAGE_N]='"Normal" "Display important messages only"'
MENU_DE[$MENU_CONFIG_MESSAGE_N]='"Normal" "Nur wichtige Meldungen anzeigen"'
MENU_FI[$MENU_CONFIG_MESSAGE_N]='"Normaali" "Näytä vain tärkeät viestit"'
MENU_FR[$MENU_CONFIG_MESSAGE_N]='"Normal" "Afficher uniquement les messages importants"'
MENU_ZH[$MENU_CONFIG_MESSAGE_N]='"一般" "仅显示重要信息"'
MENU_ES[$MENU_CONFIG_MESSAGE_N]='"Normal" "Mostrar solo los mensajes importantes"'
MENU_IT[$MENU_CONFIG_MESSAGE_N]='"Normale" "Mostra solo i messaggi importanti"'

MENU_CONFIG_MESSAGE_V=$((MCNT++))
MENU_EN[$MENU_CONFIG_MESSAGE_V]='"Verbose" "Display all messages"'
MENU_DE[$MENU_CONFIG_MESSAGE_V]='"Detailiert" "Alle Meldungen anzeigen"'
MENU_FI[$MENU_CONFIG_MESSAGE_V]='"Tarkka" "Näytä kaikki viestit"'
MENU_FR[$MENU_CONFIG_MESSAGE_V]='"Complet" "Afficher tous les messages"'
MENU_ZH[$MENU_CONFIG_MESSAGE_V]='"详细" "显示所有信息"'
MENU_ES[$MENU_CONFIG_MESSAGE_V]='"Detallado" "Mostrar todos los mensajes"'
MENU_IT[$MENU_CONFIG_MESSAGE_V]='"Dettagliato" "Mostra tutti i messaggi"'

MENU_CONFIG_BACKUPPATH=$((MCNT++))
MENU_EN[$MENU_CONFIG_BACKUPPATH]='"C2" "Backup path"'
MENU_DE[$MENU_CONFIG_BACKUPPATH]='"C2" "Backupverzeichnispfad"'
MENU_FI[$MENU_CONFIG_BACKUPPATH]='"C2" "Varmuuskopioiden sijainti"'
MENU_FR[$MENU_CONFIG_BACKUPPATH]='"C2" "Choisir le répertoire de sauvegarde"'
MENU_ZH[$MENU_CONFIG_BACKUPPATH]='"C2" "备份路径"'
MENU_ES[$MENU_CONFIG_BACKUPPATH]='"C2" "Ruta de copia de seguridad"'
MENU_IT[$MENU_CONFIG_BACKUPPATH]='"C2" "Percorso di backup"'

MENU_CONFIG_BACKUPS=$((MCNT++))
MENU_EN[$MENU_CONFIG_BACKUPS]='"C3" "Backup versions"'
MENU_DE[$MENU_CONFIG_BACKUPS]='"C3" "Backupversionen"'
MENU_FI[$MENU_CONFIG_BACKUPS]='"C3" "Varmuuskopioiden versioiden säilytys"'
MENU_FR[$MENU_CONFIG_BACKUPS]='"C3" "Versions de sauvegarde"'
MENU_ZH[$MENU_CONFIG_BACKUPS]='"C3" "备份版本"'
MENU_ES[$MENU_CONFIG_BACKUPS]='"C3" "Versiones de copia de seguridad"'
MENU_IT[$MENU_CONFIG_BACKUPS]='"C3" "Versioni di backup"'

MENU_CONFIG_TYPE=$((MCNT++))
MENU_EN[$MENU_CONFIG_TYPE]='"C4" "Backup type"'
MENU_DE[$MENU_CONFIG_TYPE]='"C4" "Backup Typ"'
MENU_FI[$MENU_CONFIG_TYPE]='"C4" "Varmuuskopiotyyppi"'
MENU_FR[$MENU_CONFIG_TYPE]='"C4" "Type de sauvegarde"'
MENU_ZH[$MENU_CONFIG_TYPE]='"C4" "备份类型"'
MENU_ES[$MENU_CONFIG_TYPE]='"C4" "Tipo de copia de seguridad"'
MENU_IT[$MENU_CONFIG_TYPE]='"C4" "Tipo di backup"'

MENU_CONFIG_TAR_COMPRESSION_TOOL=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL]='"C4" "TAR compression tool"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL]='"C4" "TAR Kompressiontool"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL]='"C4" "TAR-pakkaustyökalu"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL]='"C4" "Outil de compression TAR"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL]='"C4" "TAR压缩工具"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL]='"C4" "Herramienta de compresión de TAR"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL]='"C4" "Strumento di compressione TAR"'

MENU_CONFIG_MODE=$((MCNT++))
MENU_EN[$MENU_CONFIG_MODE]='"C5" "Backup mode"'
MENU_DE[$MENU_CONFIG_MODE]='"C5" "Backup Modus"'
MENU_FI[$MENU_CONFIG_MODE]='"C5" "Varmuuskopiointitila"'
MENU_FR[$MENU_CONFIG_MODE]='"C5" "Mode de sauvegarde"'
MENU_ZH[$MENU_CONFIG_MODE]='"C5" "备份模式"'
MENU_ES[$MENU_CONFIG_MODE]='"C5" "Modo de copia de seguridad"'
MENU_IT[$MENU_CONFIG_MODE]='"C5" "Modalità di backup"'

MENU_CONFIG_SERVICES=$((MCNT++))
MENU_EN[$MENU_CONFIG_SERVICES]='"C6" "Services to stop and start"'
MENU_DE[$MENU_CONFIG_SERVICES]='"C6" "Zu stoppende und startende Services"'
MENU_FI[$MENU_CONFIG_SERVICES]='"C6" "Palveluiden pysäyttäminen ja uudelleenkäynnistäminen"'
MENU_FR[$MENU_CONFIG_SERVICES]='"C6" "Services à arrêter et à démarrer"'
MENU_ZH[$MENU_CONFIG_SERVICES]='"C6" "需要停止和启动的服务"'
MENU_ES[$MENU_CONFIG_SERVICES]='"C6" "Servicios a detener e iniciar"'
MENU_IT[$MENU_CONFIG_SERVICES]='"C6" "Servizi da arrestare e avviare"'

MENU_CONFIG_MESSAGE=$((MCNT++))
MENU_EN[$MENU_CONFIG_MESSAGE]='"C7" "Message verbosity"'
MENU_DE[$MENU_CONFIG_MESSAGE]='"C7" "Meldungsgenauigkeit"'
MENU_FI[$MENU_CONFIG_MESSAGE]='"C7" "Viestien yksityiskohtaisuus"'
MENU_FR[$MENU_CONFIG_MESSAGE]='"C7" "Affichage des messages"'
MENU_ZH[$MENU_CONFIG_MESSAGE]='"C7" "信息详细程度"'
MENU_ES[$MENU_CONFIG_MESSAGE]='"C7" "Nivel de detalle de los mensajes"'
MENU_IT[$MENU_CONFIG_MESSAGE]='"C7" "Livello di dettaglio dei messaggi"'

MENU_CONFIG_EMAIL=$((MCNT++))
MENU_EN[$MENU_CONFIG_EMAIL]='"C8" "eMail notification"'
MENU_DE[$MENU_CONFIG_EMAIL]='"C8" "eMail Benachrichtigung"'
MENU_FI[$MENU_CONFIG_EMAIL]='"C8" "Sähköposti-ilmoitus"'
MENU_FR[$MENU_CONFIG_EMAIL]='"C8" "Notification par courrier électronique"'
MENU_ZH[$MENU_CONFIG_EMAIL]='"C8" "邮件通知"'
MENU_ES[$MENU_CONFIG_EMAIL]='"C8" "Notificación por correo electrónico"'
MENU_IT[$MENU_CONFIG_EMAIL]='"C8" "Notifica via eMail"'

MENU_CONFIG_REGULAR=$((MCNT++))
MENU_EN[$MENU_CONFIG_REGULAR]='"C9" "Regular backup"'
MENU_DE[$MENU_CONFIG_REGULAR]='"C9" "Regelmäßiges Backup"'
MENU_FI[$MENU_CONFIG_REGULAR]='"C9" "Säännöllinen varmuuskopiointi"'
MENU_FR[$MENU_CONFIG_REGULAR]='"C9" "Sauvegardes régulières"'
MENU_ZH[$MENU_CONFIG_REGULAR]='"C9" "定期备份"'
MENU_ES[$MENU_CONFIG_REGULAR]='"C9" "Copia de seguridad periódica"'
MENU_IT[$MENU_CONFIG_REGULAR]='"C9" "Backup periodico"'

MENU_CONFIG_CLONE=$((MCNT++))
MENU_EN[$MENU_CONFIG_CLONE]='"C10" "Backup clone"'
MENU_DE[$MENU_CONFIG_CLONE]='"C10" "Backup Clone"'
MENU_FI[$MENU_CONFIG_CLONE]='"C10" "Varmuuskopion kloonaus"'
MENU_FR[$MENU_CONFIG_CLONE]='"C10" "Clonage de la sauvegarde"'
MENU_ZH[$MENU_CONFIG_CLONE]='"C10" "备份克隆"'
MENU_ES[$MENU_CONFIG_CLONE]='"C10" "Clonación de la copia de seguridad"'
MENU_IT[$MENU_CONFIG_CLONE]='"C10" "Clonazione del backup"'

MENU_CONFIG_ZIP=$((MCNT++))
MENU_EN[$MENU_CONFIG_ZIP]='"C11" "Compression with $CONFIG_BACKUPTYPE"'
MENU_DE[$MENU_CONFIG_ZIP]='"C11" "Komprimierung bei $CONFIG_BACKUPTYPE"'
MENU_FI[$MENU_CONFIG_ZIP]='"C11" "Pakkaus $CONFIG_BACKUPTYPE-varmuuskopiossa"'
MENU_FR[$MENU_CONFIG_ZIP]='"C11" "Compression avec $CONFIG_BACKUPTYPE"'
MENU_ZH[$MENU_CONFIG_ZIP]='"C11" "$CONFIG_BACKUPTYPE 压缩"'
MENU_ES[$MENU_CONFIG_ZIP]='"C11" "Compresión con $CONFIG_BACKUPTYPE"'
MENU_IT[$MENU_CONFIG_ZIP]='"C11" "Compressione con $CONFIG_BACKUPTYPE"'

MENU_CONFIG_ZIP_NA=$((MCNT++))
MENU_EN[$MENU_CONFIG_ZIP_NA]='" " " "'
MENU_DE[$MENU_CONFIG_ZIP_NA]='" " " "'
MENU_FI[$MENU_CONFIG_ZIP_NA]='" " " "'
MENU_FR[$MENU_CONFIG_ZIP_NA]='" " " "'
MENU_ZH[$MENU_CONFIG_ZIP_NA]='" " " "'
MENU_ES[$MENU_CONFIG_ZIP_NA]='" " " "'
MENU_IT[$MENU_CONFIG_ZIP_NA]='" " " "'

MENU_CONFIG_MODE_KEEP=$((MCNT++))
MENU_EN[$MENU_CONFIG_MODE_KEEP]='"Simple" "Keep a maximum number of backups"'
MENU_DE[$MENU_CONFIG_MODE_KEEP]='"Einfach" "Eine maximale Anzahl von Backups vorhalten"'
MENU_FI[$MENU_CONFIG_MODE_KEEP]='"Yksinkertainen" "Säilytä valitsemasi lukumäärän verran varmuuskopioita"'
MENU_FR[$MENU_CONFIG_MODE_KEEP]='"Simple" "En choisissant un nombre maximum de sauvegardes"'
MENU_ZH[$MENU_CONFIG_MODE_KEEP]='"简单" "保留最大数量的备份文件"'
MENU_ES[$MENU_CONFIG_MODE_KEEP]='"Simple" "Conservar un número máximo de copias de seguridad"'
MENU_IT[$MENU_CONFIG_MODE_KEEP]='"Semplice" "Conserva un numero massimo di backup"'

MENU_CONFIG_MODE_SMART=$((MCNT++))
MENU_EN[$MENU_CONFIG_MODE_SMART]='"Smart" "Smart backup strategy"'
MENU_DE[$MENU_CONFIG_MODE_SMART]='"Intelligent" "Intelligente Backupstrategie "'
MENU_FI[$MENU_CONFIG_MODE_SMART]='"Älykäs" "Älykäs varmuuskopiointistrategia"'
MENU_FR[$MENU_CONFIG_MODE_SMART]='"Intelligente" "Avec la stratégie intelligente"'
MENU_ZH[$MENU_CONFIG_MODE_SMART]='"智能" "智能备份策略"'
MENU_ES[$MENU_CONFIG_MODE_SMART]='"Inteligente" "Estrategia inteligente de copias de seguridad"'
MENU_IT[$MENU_CONFIG_MODE_SMART]='"Intelligente" "Strategia di backup intelligente"'

MENU_CONFIG_MODE_NORMAL=$((MCNT++))
MENU_EN[$MENU_CONFIG_MODE_NORMAL]='"Standard" "Backup the two standard partitions"'
MENU_DE[$MENU_CONFIG_MODE_NORMAL]='"Standard" "Sichere die zwei Standardpartitionen "'
MENU_FI[$MENU_CONFIG_MODE_NORMAL]='"Standardi" "Varmuuskopioi kaksi standardiosiota"'
MENU_FR[$MENU_CONFIG_MODE_NORMAL]='"Standard" "Sauvegarde des deux partitions standards"'
MENU_ZH[$MENU_CONFIG_MODE_NORMAL]='"标准" "备份2个标准分区"'
MENU_ES[$MENU_CONFIG_MODE_NORMAL]='"Estándar" "Copia de seguridad de las dos particiones estándar"'
MENU_IT[$MENU_CONFIG_MODE_NORMAL]='"Standard" "Backup delle due partizioni standard"'

MENU_CONFIG_MODE_PARTITION=$((MCNT++))
MENU_EN[$MENU_CONFIG_MODE_PARTITION]='"Extended" "Backup more than two partitions"'
MENU_DE[$MENU_CONFIG_MODE_PARTITION]='"Erweitert" "Sichere mehr als zwei Partitionen"'
MENU_FI[$MENU_CONFIG_MODE_PARTITION]='"Laajennettu" "Varmuuskopioi enemmän kuin kaksi osiota"'
MENU_FR[$MENU_CONFIG_MODE_PARTITION]='"Étendu" "Sauvegarde de plus de deux partitions"'
MENU_ZH[$MENU_CONFIG_MODE_PARTITION]='"扩展" "备份多于2个分区"'
MENU_ES[$MENU_CONFIG_MODE_PARTITION]='"Ampliado" "Copia de seguridad de más de dos particiones"'
MENU_IT[$MENU_CONFIG_MODE_PARTITION]='"Esteso" "Backup di più di due partizioni"'



MENU_CONFIG_MAIL_MAIL=$((MCNT++))
MENU_EN[$MENU_CONFIG_MAIL_MAIL]='"mail" ""'
MENU_DE[$MENU_CONFIG_MAIL_MAIL]='"mail" ""'
MENU_FI[$MENU_CONFIG_MAIL_MAIL]='"mail" ""'
MENU_FR[$MENU_CONFIG_MAIL_MAIL]='"mail" ""'
MENU_ZH[$MENU_CONFIG_MAIL_MAIL]='"mail" ""'
MENU_ES[$MENU_CONFIG_MAIL_MAIL]='"mail" ""'
MENU_IT[$MENU_CONFIG_MAIL_MAIL]='"mail" ""'

MENU_CONFIG_MAIL_SSMTP=$((MCNT++))
MENU_EN[$MENU_CONFIG_MAIL_SSMTP]='"ssmtp" ""'
MENU_DE[$MENU_CONFIG_MAIL_SSMTP]='"ssmtp" ""'
MENU_FI[$MENU_CONFIG_MAIL_SSMTP]='"ssmtp" ""'
MENU_FR[$MENU_CONFIG_MAIL_SSMTP]='"ssmtp" ""'
MENU_ZH[$MENU_CONFIG_MAIL_SSMTP]='"ssmtp" ""'
MENU_ES[$MENU_CONFIG_MAIL_SSMTP]='"ssmtp" ""'
MENU_IT[$MENU_CONFIG_MAIL_SSMTP]='"ssmtp" ""'

MENU_CONFIG_MAIL_MSMTP=$((MCNT++))
MENU_EN[$MENU_CONFIG_MAIL_MSMTP]='"msmtp" ""'
MENU_DE[$MENU_CONFIG_MAIL_MSMTP]='"msmtp" ""'
MENU_FI[$MENU_CONFIG_MAIL_MSMTP]='"msmtp" ""'
MENU_FR[$MENU_CONFIG_MAIL_MSMTP]='"msmtp" ""'
MENU_ZH[$MENU_CONFIG_MAIL_MSMTP]='"msmtp" ""'
MENU_ES[$MENU_CONFIG_MAIL_MSMTP]='"msmtp" ""'
MENU_IT[$MENU_CONFIG_MAIL_MSMTP]='"msmtp" ""'

MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD]='"zstd" "ZSTD (suggested)"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD]='"zstd" "ZSTD (empfohlen)"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD]='"zstd" "ZSTD (suositeltu)"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD]='"zstd" "ZSTD (recommandé)"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD]='"zstd" "ZSTD (推荐)"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD]='"zstd" "ZSTD (recomendado)"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD]='"zstd" "ZSTD (consigliato)"'

MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ]='"xz" "XZ"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ]='"xz" "XZ"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ]='"xz" "XZ"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ]='"xz" "XZ"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ]='"xz" "XZ"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ]='"xz" "XZ"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ]='"xz" "XZ"'

MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP]='"lzop" "LZOP"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP]='"lzop" "LZOP"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP]='"lzop" "LZOP"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP]='"lzop" "LZOP"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP]='"lzop" "LZOP"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP]='"lzop" "LZOP"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP]='"lzop" "LZOP"'

MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA]='"lzma" "LZMA"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA]='"lzma" "LZMA"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA]='"lzma" "LZMA"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA]='"lzma" "LZMA"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA]='"lzma" "LZMA"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA]='"lzma" "LZMA"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA]='"lzma" "LZMA"'

MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP]='"lzip" "LZIP"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP]='"lzip" "LZIP"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP]='"lzip" "LZIP"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP]='"lzip" "LZIP"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP]='"lzip" "LZIP"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP]='"lzip" "LZIP"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP]='"lzip" "LZIP"'

MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP]='"gzip" "GZIP (tar default)"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP]='"gzip" "GZIP (tar Standard)"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP]='"gzip" "GZIP (tar-oletus)"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP]='"gzip" "GZIP (par défaut pour tar)"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP]='"gzip" "GZIP (tar默认)"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP]='"gzip" "GZIP (predeterminado de tar)"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP]='"gzip" "GZIP (predefinito di tar)"'

MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2]='"bzip2" "BZIP2"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2]='"bzip2" "BZIP2"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2]='"bzip2" "BZIP2"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2]='"bzip2" "BZIP2"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2]='"bzip2" "BZIP2"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2]='"bzip2" "BZIP2"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2]='"bzip2" "BZIP2"'

MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4=$((MCNT++))
MENU_EN[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4]='"lz4" "LZ4"'
MENU_DE[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4]='"lz4" "LZ4"'
MENU_FI[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4]='"lz4" "LZ4"'
MENU_FR[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4]='"lz4" "LZ4"'
MENU_ZH[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4]='"lz4" "LZ4"'
MENU_ES[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4]='"lz4" "LZ4"'
MENU_IT[$MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4]='"lz4" "LZ4"'

MENU_CONFIG_TYPE_DD=$((MCNT++))
MENU_EN[$MENU_CONFIG_TYPE_DD]='"dd" "Backup with dd and a restore on Windows is also possible"'
MENU_DE[$MENU_CONFIG_TYPE_DD]='"dd" "Sichere mit dd und eine Wiederherstellung unter Windows ist auch möglich"'
MENU_FI[$MENU_CONFIG_TYPE_DD]='"dd" "dd-varmuuskopio, mahdollistaa palautuksen Windowsissa"'
MENU_FR[$MENU_CONFIG_TYPE_DD]='"dd" "Sauvegarde avec dd, restauration sous Windows également possible"'
MENU_ZH[$MENU_CONFIG_TYPE_DD]='"dd" "使用dd备份, 也可以在Windows上恢复"'
MENU_ES[$MENU_CONFIG_TYPE_DD]='"dd" "Copia de seguridad con dd; también se puede restaurar en Windows"'
MENU_IT[$MENU_CONFIG_TYPE_DD]='"dd" "Backup con dd; è possibile anche un ripristino su Windows"'

MENU_CONFIG_TYPE_TAR=$((MCNT++))
MENU_EN[$MENU_CONFIG_TYPE_TAR]='"tar" "Backup with tar"'
MENU_DE[$MENU_CONFIG_TYPE_TAR]='"tar" "Sichere mit tar"'
MENU_FI[$MENU_CONFIG_TYPE_TAR]='"tar" "tar-varmuuskopio"'
MENU_FR[$MENU_CONFIG_TYPE_TAR]='"tar" "Sauvegarde avec tar"'
MENU_ZH[$MENU_CONFIG_TYPE_TAR]='"tar" "使用tar备份"'
MENU_ES[$MENU_CONFIG_TYPE_TAR]='"tar" "Copia de seguridad con tar"'
MENU_IT[$MENU_CONFIG_TYPE_TAR]='"tar" "Backup con tar"'

MENU_CONFIG_TYPE_RSYNC=$((MCNT++))
MENU_EN[$MENU_CONFIG_TYPE_RSYNC]='"rsync" "Backup with rsync and use hardlinks"'
MENU_DE[$MENU_CONFIG_TYPE_RSYNC]='"rsync" "Sichere mit rsync und benutze Hardlinks"'
MENU_FI[$MENU_CONFIG_TYPE_RSYNC]='"rsync" "rsync-varmuuskopio kovilla linkeillä"'
MENU_FR[$MENU_CONFIG_TYPE_RSYNC]='"rsync" "Sauvegarde avec rsync et liens physiques"'
MENU_ZH[$MENU_CONFIG_TYPE_RSYNC]='"rsync" "使用rsync和硬链接备份"'
MENU_ES[$MENU_CONFIG_TYPE_RSYNC]='"rsync" "Copia de seguridad con rsync usando enlaces duros"'
MENU_IT[$MENU_CONFIG_TYPE_RSYNC]='"rsync" "Backup con rsync usando hardlink"'



MENU_CONFIG_TYPE_DD_NA=$((MCNT++))
MENU_EN[$MENU_CONFIG_TYPE_DD_NA]='"" "Backup with dd not possible with this mode"'
MENU_DE[$MENU_CONFIG_TYPE_DD_NA]='"" "Sichern mit dd nicht möglich bei diesem Modus"'
MENU_FI[$MENU_CONFIG_TYPE_DD_NA]='"" "DD-varmuuskopio ei ole mahdollista tässä tilassa"'
MENU_FR[$MENU_CONFIG_TYPE_DD_NA]='"" "Un enregistrement avec dd ne peut se faire dans ce mode"'
MENU_ZH[$MENU_CONFIG_TYPE_DD_NA]='"" "此模式不可使用dd备份"'
MENU_ES[$MENU_CONFIG_TYPE_DD_NA]='"" "La copia de seguridad con dd no es posible en este modo"'
MENU_IT[$MENU_CONFIG_TYPE_DD_NA]='"" "Backup con dd non possibile in questa modalità"'

MENU_CONFIG_COMPRESS_OFF=$((MCNT++))
MENU_EN[$MENU_CONFIG_COMPRESS_OFF]='"off" "No compression"'
MENU_DE[$MENU_CONFIG_COMPRESS_OFF]='"aus" "Keine Komprimierung"'
MENU_FI[$MENU_CONFIG_COMPRESS_OFF]='"off" "Ei pakkausta"'
MENU_FR[$MENU_CONFIG_COMPRESS_OFF]='"off" "Pas de compression"'
MENU_ZH[$MENU_CONFIG_COMPRESS_OFF]='"off" "不压缩"'
MENU_ES[$MENU_CONFIG_COMPRESS_OFF]='"off" "Sin compresión"'
MENU_IT[$MENU_CONFIG_COMPRESS_OFF]='"off" "Nessuna compressione"'

MENU_CONFIG_COMPRESS_ON=$((MCNT++))
MENU_EN[$MENU_CONFIG_COMPRESS_ON]='"on" "$COMPRESSION_TYPE compression"'
MENU_DE[$MENU_CONFIG_COMPRESS_ON]='"an" "$COMPRESSION_TYPE Kompression"'
MENU_FI[$MENU_CONFIG_COMPRESS_ON]='"on" "$COMPRESSION_TYPE-pakkaus"'
MENU_FR[$MENU_CONFIG_COMPRESS_ON]='"on" "Compression $COMPRESSION_TYPE"'
MENU_ZH[$MENU_CONFIG_COMPRESS_ON]='"on" "$COMPRESSION_TYPE 压缩"'
MENU_ES[$MENU_CONFIG_COMPRESS_ON]='"on" "Compresión $COMPRESSION_TYPE"'
MENU_IT[$MENU_CONFIG_COMPRESS_ON]='"on" "Compressione $COMPRESSION_TYPE"'

MENU_DAYS_SHORT=$((MCNT++))
MENU_EN[$MENU_DAYS_SHORT]='"Daily" "Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat"'
MENU_DE[$MENU_DAYS_SHORT]='"Täglich" "So" "Mo" "Di" "Mi" "Do" "Fr" "Sa"'
MENU_FI[$MENU_DAYS_SHORT]='"Päivittäin" "Su" "Ma" "Ti" "Ke" "To" "Pe" "La"'
MENU_FR[$MENU_DAYS_SHORT]='"Journalier" "Di" "Lu" "Ma" "Me" "Je" "Ve" "Sa"'
MENU_ZH[$MENU_DAYS_SHORT]='"每天" "周日" "周一" "周二" "周三" "周四" "周五" "周六"'
MENU_ES[$MENU_DAYS_SHORT]='"Diario" "Dom" "Lun" "Mar" "Mié" "Jue" "Vie" "Sáb"'
MENU_IT[$MENU_DAYS_SHORT]='"Giornaliero" "Dom" "Lun" "Mar" "Mer" "Gio" "Ven" "Sab"'

MENU_DAYS_LONG=$((MCNT++))
MENU_EN[$MENU_DAYS_LONG]='"Daily" "Sunday" "Monday" "Tuesday" "Wednesday" "Thursday" "Friday" "Saturday"'
MENU_DE[$MENU_DAYS_LONG]='"Täglich" "Sonntag" "Montag" "Dienstag" "Mittwoch" "Donnerstag" "Freitag" "Samstag"'
MENU_FI[$MENU_DAYS_LONG]='"Päivittäin" "Sunnuntai" "Maanantai" "Tiistai" "Keskiviikko" "Torstai" "Perjantai" "Lauantai"'
MENU_FR[$MENU_DAYS_LONG]='"Journalier" "Dimanche" "Lundi" "Mardi" "Mercredi" "Jeudi" "Vendredi" "Samedi"'
MENU_ZH[$MENU_DAYS_LONG]='"每天" "星期日" "星期一" "星期二" "星期三" "星期四" "星期五" "星期六"'
MENU_ES[$MENU_DAYS_LONG]='"Diario" "Domingo" "Lunes" "Martes" "Miércoles" "Jueves" "Viernes" "Sábado"'
MENU_IT[$MENU_DAYS_LONG]='"Giornaliero" "Domenica" "Lunedì" "Martedì" "Mercoledì" "Giovedì" "Venerdì" "Sabato"'

MENU_PACKAGE_UPDATE=$((MCNT++))
MENU_EN[$MENU_PACKAGE_UPDATE]='"P1" "Update current release"'
MENU_DE[$MENU_PACKAGE_UPDATE]='"P1" "Aktualisiere aktuelles Release"'
MENU_FI[$MENU_PACKAGE_UPDATE]='"P1" "Päivitä nykyinen julkaisu"'
MENU_FR[$MENU_PACKAGE_UPDATE]='"P1" "Mettre à jour la version actuelle"'
MENU_ZH[$MENU_PACKAGE_UPDATE]='"P1" "更新当前版本"'
MENU_ES[$MENU_PACKAGE_UPDATE]='"P1" "Actualizar la versión publicada actual"'
MENU_IT[$MENU_PACKAGE_UPDATE]='"P1" "Aggiorna il rilascio attuale"'

MENU_PACKAGE_PREVIOUS=$((MCNT++))
MENU_EN[$MENU_PACKAGE_PREVIOUS]='"P2" "Revert to previous release"'
MENU_DE[$MENU_PACKAGE_PREVIOUS]='"P2" "Zurück zum vorherigen Release"'
MENU_FI[$MENU_PACKAGE_PREVIOUS]='"P2" "Palaa edelliseen julkaisuun"'
MENU_FR[$MENU_PACKAGE_PREVIOUS]='"P2" "Revenir à la version précédente"'
MENU_ZH[$MENU_PACKAGE_PREVIOUS]='"P2" "回退到上一个版本"'
MENU_ES[$MENU_PACKAGE_PREVIOUS]='"P2" "Volver a la versión publicada anterior"'
MENU_IT[$MENU_PACKAGE_PREVIOUS]='"P2" "Torna al rilascio precedente"'

MENU_PACKAGE_PRE_RELEASE=$((MCNT++))
MENU_EN[$MENU_PACKAGE_PRE_RELEASE]='"P3" "Install or update pre-release"'
MENU_DE[$MENU_PACKAGE_PRE_RELEASE]='"P3" "Installiere oder aktualisiere Vorabversion"'
MENU_FI[$MENU_PACKAGE_PRE_RELEASE]='"P3" "Asenna tai päivitä esijulkaisu"'
MENU_FR[$MENU_PACKAGE_PRE_RELEASE]='"P3" "Installer ou mettre à jour une préversion"'
MENU_ZH[$MENU_PACKAGE_PRE_RELEASE]='"P3" "安装或更新预发布版本"'
MENU_ES[$MENU_PACKAGE_PRE_RELEASE]='"P3" "Instalar o actualizar una versión preliminar"'
MENU_IT[$MENU_PACKAGE_PRE_RELEASE]='"P3" "Installa o aggiorna una versione preliminare"'

MENU_PACKAGE_REVERT_PRE_RELEASE=$((MCNT++))
MENU_EN[$MENU_PACKAGE_REVERT_PRE_RELEASE]='"P4" "Revert from pre-release to current release"'
MENU_DE[$MENU_PACKAGE_REVERT_PRE_RELEASE]='"P4" "Von Vorabversion zurück zum aktuellen Release"'
MENU_FI[$MENU_PACKAGE_REVERT_PRE_RELEASE]='"P4" "Palaa esijulkaisusta nykyiseen julkaisuun"'
MENU_FR[$MENU_PACKAGE_REVERT_PRE_RELEASE]='"P4" "Revenir de la préversion à la version actuelle"'
MENU_ZH[$MENU_PACKAGE_REVERT_PRE_RELEASE]='"P4" "从预发布版本回退到当前版本"'
MENU_ES[$MENU_PACKAGE_REVERT_PRE_RELEASE]='"P4" "Volver de la versión preliminar a la actual"'
MENU_IT[$MENU_PACKAGE_REVERT_PRE_RELEASE]='"P4" "Torna dalla versione preliminare all'\''attuale"'

MENU_PACKAGE_OTHER=$((MCNT++))
MENU_EN[$MENU_PACKAGE_OTHER]='"P5" "Install another version"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_DE[$MENU_PACKAGE_OTHER]='"P5" "Andere Version installieren"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_FI[$MENU_PACKAGE_OTHER]='"P5" "Asenna toinen versio"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_FR[$MENU_PACKAGE_OTHER]='"P5" "Installer une autre version"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_ZH[$MENU_PACKAGE_OTHER]='"P5" "安装其他版本"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_ES[$MENU_PACKAGE_OTHER]='"P5" "Instalar otra versión"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_IT[$MENU_PACKAGE_OTHER]='"P5" "Installa un'\''altra versione"'

MENU_PACKAGE_REVERT_MIGRATION=$((MCNT++))	# only shown after a migration of an installation without apt
MENU_EN[$MENU_PACKAGE_REVERT_MIGRATION]='"P6" "Revert the migration to the installation without apt"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_DE[$MENU_PACKAGE_REVERT_MIGRATION]='"P6" "Migration zur Installation ohne apt rückgängig machen"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_FI[$MENU_PACKAGE_REVERT_MIGRATION]='"P6" "Peru siirto ilman apt:ia tehtyyn asennukseen"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_FR[$MENU_PACKAGE_REVERT_MIGRATION]='"P6" "Annuler la migration vers l'\''installation sans apt"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_ZH[$MENU_PACKAGE_REVERT_MIGRATION]='"P6" "撤销迁移, 恢复未通过 apt 的安装"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_ES[$MENU_PACKAGE_REVERT_MIGRATION]='"P6" "Deshacer la migración a la instalación sin apt"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_IT[$MENU_PACKAGE_REVERT_MIGRATION]='"P6" "Annullare la migrazione all'\''installazione senza apt"'

MENU_PACKAGE_FIX=$((MCNT++))	# like option -F
MENU_EN[$MENU_PACKAGE_FIX]='"P7" "Install a fix for testing"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_DE[$MENU_PACKAGE_FIX]='"P7" "Fix zum Testen installieren"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_FI[$MENU_PACKAGE_FIX]='"P7" "Asenna korjaus testattavaksi"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_FR[$MENU_PACKAGE_FIX]='"P7" "Installer un correctif pour le tester"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_ZH[$MENU_PACKAGE_FIX]='"P7" "安装用于测试的修复"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_ES[$MENU_PACKAGE_FIX]='"P7" "Instalar una corrección para probarla"'
# shellcheck disable=SC2034 # used by name in getMenuText, keep in front of the last menu entry
MENU_IT[$MENU_PACKAGE_FIX]='"P7" "Installare una correzione da testare"'

declare -A MSG_HEADER=(['I']="---" ['W']="!!!" ['E']="???")

INSTALLATION_SUCCESSFULL=0
INSTALLATION_STARTED=0
CONFIG_INSTALLED=0
SCRIPT_INSTALLED=0
CRON_INSTALLED=0
SYSTEMD_INSTALLED=0
PROGRESSBAR_DO=0

CRONTAB_ENABLED="undefined"
SYSTEMD_ENABLED="undefined"

function findUser() {

	local u

	if [[ -n "$SUDO_USER" ]]; then
		u="$SUDO_USER"
	else
		u="$USER"
	fi

	echo "$u"

}

function checkRequiredDirectories() {

	local dirs=( "$BIN_DIR" "$ETC_DIR" "$CRON_DIR")

	for d in "${dirs[@]}"; do
		logItem "Checking for $d"
		if [[ ! -d $d ]]; then
			unrecoverableError $MSG_MISSING_DIRECTORY "$d"
			return
		fi
	done
}

# Create message and substitute parameters

function getMessageText() { # messagenumber parm1 parm2 ...

	local msg p i s

	msgVar="MSG_${CONFIG_LANGUAGE}"

	if [[ -n ${SUPPORTED_LANGUAGES[$CONFIG_LANGUAGE]} ]]; then
		msgVar="${msgVar}[$1]"
		msg=${!msgVar}
		if [[ -z $msg ]]; then # no translation found
			msg="${MSG_EN[$1]}" # fallback into english
		fi
	else
		msg="${MSG_EN[$1]}" # fallback into english
	fi

	shift

	for ((i = 1; $i <= $#; i++)); do # substitute all message parameters
		p=${!i}
		let s=$i
		s="%$s"
		msg="$(sed "s|$s|$p|" <<<"$msg" 2>/dev/null)" # have to use explicit command name
	done

	msg="$(sed "s/%[0-9]+//g" <<<"$msg" 2>/dev/null)" # delete trailing %n definitions

	local msgPref=${msg:0:3}
	if [[ $msgPref == "RBK" ]]; then # RBK0001E
		local severity=${msg:7:1}
		if [[ "$severity" =~ [EWI] ]]; then
			local msgHeader=${MSG_HEADER[$severity]}
			echo "$msgHeader $msg"
		else
			echo "$msg"
		fi
	else
		echo "$msg"
	fi

}

function getMenuText() { # menutextnumber varname

	local menu varname

	local menuVar="MENU_${CONFIG_LANGUAGE}"
	# shellcheck disable=SC2034 # assigned with eval below
	declare -n varname=$2

	if [[ -n ${SUPPORTED_LANGUAGES[$CONFIG_LANGUAGE]} ]]; then
		menuVar="${menuVar}[$1]"
		menu="${!menuVar}"
		if [[ -z $menu ]]; then # no translation found
			menu="${MENU_EN[$1]}" # fallback into english
		fi
	else
		menu="${MENU_EN[$1]}" # fallback into english
	fi

   eval "varname=( $menu )"

}

function writeToConsole() {
	local msg; msg="$(getMessageText "$@")"
	echo "MSG: $msg" >>"$LOG_FILE"
	if (( $MODE_UNATTENDED )); then
		echo "$msg"
	fi
}

function log() { # logtype message

	local lineno=${BASH_LINENO[1]}
	local dte; dte=$(date +%Y%m%d-%H%M%S)
	local indent; indent=$(printf '%*s' "$LOG_INDENT" "")
	printf "%s: DBG: %04d - %s %s\n" "$dte" "$lineno" "$indent" "$@" >> "$LOG_FILE"

}

function logItem() { # message
	log "$@"
}

function executeApt() { # command and arguments - logs command, complete stdout and stderr and rc of apt-get and apt-mark
	local output rc line
	case "$1" in
		apt-get|apt-mark)
			waitForAptLocks || return 1
			# the short time between the check and apt locking, apt-get update doesn't wait for its lock though
			set -- "$1" -o DPkg::Lock::Timeout=$APT_LOCK_RETRY "${@:2}"
			;;
	esac
	log "Executing: $*"
	output="$(DEBIAN_FRONTEND=noninteractive "$@" 2>&1)"
	rc=$?
	while IFS= read -r line; do
		log "   $line"
	done <<< "$output"
	log "RC: $rc"
	return $rc
}

function aptLockHolder() { # writes the pid of a process holding a lock of apt or dpkg, false if none is held
	# /proc/locks: '1: POSIX  ADVISORY  WRITE <pid> <major>:<minor>:<inode> 0 EOF', waiting processes have '->' as 2nd field
	local f dev ino
	for f in /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock; do
		read -r dev ino < <(stat -c '%d %i' "$f" 2>/dev/null) || continue
		awk -v id="$(printf '%02x:%02x:%d' $(( (dev >> 8) & 0xfff )) $(( (dev & 0xff) | ((dev >> 12) & 0xfff00) )) "$ino")" \
			'$2 != "->" && $6 == id { print $5; found=1; exit } END { exit !found }' /proc/locks && return 0
	done
	return 1
}

function showAptLock() { # message number and parameters - in the gauge of the progressbar, on the console or in an infobox
	local m
	m="$(getMessageText "$@")"
	log "$m"
	if (( PROGRESSBAR_DO )) && [[ -n "${GAUGE_FD:-}" ]]; then
		printf 'XXX\n%s\n%s\nXXX\n' "${counter:-0}" "$m" >&"$GAUGE_FD"
	elif (( MODE_UNATTENDED )); then
		echo "$m"
	else
		whiptail --infobox "$m" 10 70
	fi
}

function waitForAptLocks() { # waits up to APT_LOCK_TIMEOUT seconds until no process holds a lock of apt or dpkg, e.g. apt-daily or unattended-upgrades
	# apt-get update doesn't wait for its lock at all, the others only with DPkg::Lock::Timeout and then report each second
	local pid name waited=0
	while pid="$(aptLockHolder)"; do
		name="$(cat "/proc/$pid/comm" 2>/dev/null || echo "?")"
		if (( waited >= APT_LOCK_TIMEOUT )); then
			showAptLock $MSG_APT_LOCK_TIMEOUT "$pid" "$name" "$waited"
			return 1
		fi
		showAptLock $MSG_APT_LOCK_WAIT "$pid" "$name" "$APT_LOCK_RETRY" "$waited" "$APT_LOCK_TIMEOUT"
		sleep "$APT_LOCK_RETRY"
		(( waited += APT_LOCK_RETRY ))
	done
	return 0
}

function downloadURL() { # fileName
	logEntry "$1"
	local u="$MYHOMEURL$URLTARGET/$1"
	echo "$u"
	logExit "$u"
}

function check4InternetAvailable() {
	if (( ! RASPIBACKUP_INSTALL_DEBUG )); then
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_CHECK_INTERNET_CONNECTION
		isInternetAvailable
		if (( $? != 0 )); then
			writeToConsole $MSG_LEVEL_MINIMAL $MSG_NO_INTERNET_CONNECTION_FOUND
			exit
		fi
	fi
}

function isInternetAvailable() {

	logEntry

	wget -q --spider -t 1 -T 3 $GITHUB_URL
    local rc=$?
	logExit $rc
    return $rc
}

function logEntry() {
	log "-> ${FUNCNAME[1]} $*"
	(( LOG_INDENT+=3 ))
}

function logExit() {
	(( LOG_INDENT-=3 ))
	log "<- ${FUNCNAME[1]} $*"
}

function finished() {
	:
}

function charWidth() { # <char> - sets CHAR_WIDTH to the columns of the character on the screen: 2 for Chinese, 0 for combining characters
	local c="$1" cp
	if [[ "$c" == [\ -~] ]]; then
		CHAR_WIDTH=1
		return
	fi
	printf -v cp '%d' "'$c"
	if (( (cp >= 0x1100 && cp <= 0x115F) || (cp >= 0x2E80 && cp <= 0xA4CF && cp != 0x303F) || (cp >= 0xAC00 && cp <= 0xD7A3) \
		|| (cp >= 0xF900 && cp <= 0xFAFF) || (cp >= 0xFE30 && cp <= 0xFE4F) || (cp >= 0xFF00 && cp <= 0xFF60) \
		|| (cp >= 0xFFE0 && cp <= 0xFFE6) || (cp >= 0x1F300 && cp <= 0x1F64F) || (cp >= 0x1F900 && cp <= 0x1F9FF) \
		|| (cp >= 0x20000 && cp <= 0x3FFFD) )); then
		CHAR_WIDTH=2
	elif (( (cp >= 0x0300 && cp <= 0x036F) || (cp >= 0x200B && cp <= 0x200F) )); then
		CHAR_WIDTH=0
	else
		CHAR_WIDTH=1
	fi
}

# Centers every line of the text in a whiptail window. Lines which are too long are wrapped before, otherwise whiptail
# wraps them and the following lines start at the left border. Lines are wrapped at blanks and between Chinese characters,
# but not before punctuation, e.g. 失败.
function center() { # <columns of the window> <text>
	local columns=$(( $1 - 4 )) # whiptail uses 2 columns on each side for border and margin
	local line c i cur curWidth brk brkWidth prevWide rest out isNoLineStart
	local -a lines
	local noLineStart='[.,;:!?)%，。、；：！？）》」』】]'
	shift 1

	while IFS= read -r line; do
		line="${line#"${line%%[! ]*}"}" # leading blanks
		line="${line%"${line##*[! ]}"}" # trailing blanks
		lines=() cur="" curWidth=0 brk=0 brkWidth=0 prevWide=0
		for (( i = 0; i < ${#line}; i++ )); do
			c="${line:i:1}"
			charWidth "$c"
			isNoLineStart=0
			# shellcheck disable=SC2053 # noLineStart is a pattern
			[[ "$c" == $noLineStart ]] && isNoLineStart=1
			if [[ "$c" == " " ]]; then
				(( curWidth == 0 )) && continue # no blank at the begin of a wrapped line
				brk=${#cur} brkWidth=$curWidth prevWide=0
			elif (( (CHAR_WIDTH == 2 || prevWide) && curWidth > 0 && ! isNoLineStart )); then
				brk=${#cur} brkWidth=$curWidth
			fi
			if (( curWidth > 0 && curWidth + CHAR_WIDTH > columns )); then
				if (( brk > 0 )); then
					out="${cur:0:brk}"
					rest="${cur:brk}"
					lines+=("${out%"${out##*[! ]}"}")
					cur="${rest#"${rest%%[! ]*}"}"
					curWidth=$(( curWidth - brkWidth - (${#rest} - ${#cur}) ))
				else # no place to wrap: cut it
					lines+=("$cur")
					cur="" curWidth=0
				fi
				brk=0 brkWidth=0
				[[ "$c" == " " ]] && continue
			fi
			cur+="$c"
			(( curWidth += CHAR_WIDTH ))
			(( prevWide = CHAR_WIDTH == 2 ))
		done
		lines+=("$cur")

		for out in "${lines[@]}"; do
			if [[ -z "$out" ]]; then
				echo
				continue
			fi
			curWidth=0
			for (( i = 0; i < ${#out}; i++ )); do
				charWidth "${out:i:1}"
				(( curWidth += CHAR_WIDTH ))
			done
			printf '%*s%s\n' $(( curWidth < columns ? (columns - curWidth) / 2 : 0 )) "" "$out"
		done
	done <<< "$*"
}

function displayWidth() { # <text> - sets DISPLAY_WIDTH to the columns of the text on the screen
	local i
	DISPLAY_WIDTH=0
	for (( i = 0; i < ${#1}; i++ )); do
		charWidth "${1:i:1}"
		(( DISPLAY_WIDTH += CHAR_WIDTH ))
	done
}

function keyList() { # <columns of the window> <text> - lines "key: description" as a block centered in the window
	# The keys are aligned in one column, wrapped descriptions are indented below the description.
	# Descriptions are wrapped by center, so the same line breaking rules apply, e.g. for Chinese.
	local columns=$(( $1 - 4 )) # whiptail uses 2 columns on each side for border and margin
	local line key desc keyColumns=0 blockWidth=0 margin out i n
	local -a keys descs wrapped
	shift 1

	while IFS= read -r line; do
		if [[ "$line" == *:* ]]; then
			key="${line%%:*}:"
			desc="${line#*:}"
		else
			key="" desc="$line"
		fi
		desc="${desc#"${desc%%[! ]*}"}"
		keys+=("$key")
		descs+=("$desc")
		displayWidth "$key"
		(( DISPLAY_WIDTH + 1 > keyColumns )) && keyColumns=$(( DISPLAY_WIDTH + 1 ))
	done <<< "$*"

	if (( keyColumns > columns / 2 )); then # keys too long for a column
		center $(( columns + 4 )) "$*"
		return
	fi

	# wrap the descriptions and get the width of the block
	for (( n = 0; n < ${#descs[@]}; n++ )); do
		wrapped[n]="$(center $(( columns - keyColumns + 4 )) "${descs[n]}" | sed 's/^ *//')"
		while IFS= read -r out; do
			displayWidth "$out"
			(( keyColumns + DISPLAY_WIDTH > blockWidth )) && blockWidth=$(( keyColumns + DISPLAY_WIDTH ))
		done <<< "${wrapped[n]}"
	done
	margin=$(( (columns - blockWidth) / 2 ))

	for (( n = 0; n < ${#descs[@]}; n++ )); do
		if [[ -z "${keys[n]}" && -z "${descs[n]}" ]]; then
			echo
			continue
		fi
		displayWidth "${keys[n]}"
		i=0
		while IFS= read -r out; do
			if (( i++ == 0 )); then
				printf '%*s%s%*s%s\n' $margin "" "${keys[n]}" $(( keyColumns - DISPLAY_WIDTH )) "" "$out"
			else
				printf '%*s%s\n' $(( margin + keyColumns )) "" "$out"
			fi
		done <<< "${wrapped[n]}"
	done
}

function isTimerEnabled() {
	logEntry
	local rc
	if (( $USE_SYSTEMD )); then
		isSystemdEnabled
	else
		isCrontabEnabled
	fi
	rc=$?
	logExit $rc
	return $rc
}

function isCrontabEnabled() {
	logEntry $CRONTAB_ENABLED
	if [[ "$CRONTAB_ENABLED" == "undefined" ]]; then
		if isCrontabConfigInstalled; then
			local l; l="$(tail -n 1 < $CRON_ABS_FILE)"
			logItem "$l"
			[[ ${l:0:1} != "#" ]]
			CRONTAB_ENABLED=$?
		else
			CRONTAB_ENABLED=0
		fi
	fi
	logExit $CRONTAB_ENABLED
	return $CRONTAB_ENABLED
}

function isSystemdEnabled() {
	logEntry $SYSTEMD_ENABLED
	if [[ "$SYSTEMD_ENABLED" == "undefined" ]]; then
		if isSystemdConfigInstalled; then
			local state; state="$(systemctl show --no-pager $SYSTEMD_TIMER_FILE_NAME | grep -i "ActiveState" | cut -f 2 -d '=')"
			logItem "Current systemd state: $state"
			[[ $state == "active" ]]
			SYSTEMD_ENABLED=$?
		else
			SYSTEMD_ENABLED=0
		fi
	fi
	logExit $SYSTEMD_ENABLED
	return $SYSTEMD_ENABLED
}

function isCrontabConfigInstalled() {
	logEntry
	local rc
	[[ -f $CRON_ABS_FILE ]]
	rc=$?
	logExit $rc
	return $rc
}

function isSystemdConfigInstalled() {
	logEntry
	local rc
	[[ -f $SYSTEMD_SERVICE_ABS_FILE && -f $SYSTEMD_TIMER_ABS_FILE ]]
	rc=$?
	logExit $rc
	return $rc
}

function isConfigInstalled() {
	[[ -f $CONFIG_ABS_FILE ]]
	return
}

function isExtensionInstalled() {
	ls $FILE_TO_INSTALL_ABS_PATH/${RASPIBACKUP_NAME}_*.sh &>>"$LOG_FILE"
	return
}

function isRaspiBackupInstalled() {
	(( PACKAGE_MODE )) || [[ -f $FILE_TO_INSTALL_ABS_FILE ]]
	return
}

function isPackageInstalled() { # apt manages code, config template, extensions and uninstall
	# a held package has the status "hold ok installed"
	[[ "$(dpkg-query -W -f '${Status}' "$PACKAGE_NAME" 2>/dev/null)" =~ ^(install|hold)\ ok\ installed$ ]]
	return
}

function isPackageConfiguring() { # called by postinst of the package, dpkg reports it as half-configured and not as installed then
	[[ "${DPKG_MAINTSCRIPT_PACKAGE:-}" == "$PACKAGE_NAME" && "${DPKG_MAINTSCRIPT_NAME:-}" == "postinst" ]]
}

function isLegacyInstalled() { # raspiBackup was installed without apt, e.g. by raspiBackupInstallUI.sh, and has to be migrated to the package
	! isPackageInstalled && [[ -f $FILE_TO_INSTALL_ABS_FILE ]]
	return
}

function packageManagedMsgbox() { # messagenumber
	local m; m="$(getMessageText $1)"
	local tt; tt="$(getMessageText $TITLE_INFORMATION)"
	whiptail --msgbox "$m" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
}

function isStartStopDefined() {
	[[ ! -z $CONFIG_STOPSERVICES  ]] && [[ "$CONFIG_STOPSERVICES" != "$IGNORE_START_STOP_CHAR" ]]
	return
}

function createSymLink() { # create link from /usr/local/bin/<filename> to /usr/local/bin/<filename>.sh
	local fileName="$1"
	local linkName="${fileName%.*}"
	rm -f $linkName &>/dev/null
	if ! ln -s $fileName $linkName; then
		unrecoverableError $MSG_MOVE_FAILED "$linkName"
		return 1
	fi
}

function deleteSymLink() { # delete link from /usr/local/bin/<filename> to /usr/local/bin/<filename>.sh
	local fileName="$1"
	local linkName="${fileName%.*}"
	rm -f $linkName &>/dev/null
}

function repository_add_execute() { # add the signed raspiBackup apt repository, same as raspiBackupInstall.sh

	logEntry

	if [[ -f "$REPO_SOURCES" && -f "$REPO_KEYRING" ]]; then
		logItem "Repository already defined in $REPO_SOURCES"
		logExit
		return
	fi

	local keyName="${REPO_KEYRING##*/}"
	local gnupgHome; gnupgHome="$(mktemp -d)"

	writeToConsole $MSG_DOWNLOADING "$keyName"

	downloadFile "$REPO_URL/$keyName" "$gnupgHome/$keyName"
	local rc=$?
	if (( rc )); then
		rm -rf "$gnupgHome" &>>"$LOG_FILE"
		unrecoverableError $MSG_DOWNLOAD_FAILED "$REPO_URL/$keyName" "$rc"
		logExit
		return
	fi

	# accept the key only if it has the expected fingerprint and is valid, the keyring of root isn't touched.
	# The fingerprint has to be the one of the primary key (the fpr record right after pub), and no other key may contain it:
	# a key of somebody else with the public key as subkey has the same fingerprint, and the export would contain that key too
	gpg --homedir "$gnupgHome" --batch --quiet --import "$gnupgHome/$keyName" &>>"$LOG_FILE"
	local validity; validity="$(gpg --homedir "$gnupgHome" --batch --with-colons --list-keys "$REPO_OWNER_GPG_FINGERPRINT" 2>>"$LOG_FILE" \
		| awk -F: -v fpr="$REPO_OWNER_GPG_FINGERPRINT" '$1 == "pub" { keys++; v = $2; primary = 1; next }
			$1 == "fpr" && primary && $10 == fpr { valid = v } { primary = 0 } END { if (keys == 1) print valid }')"
	logItem "Key validity: $validity"
	if [[ -z "$validity" || "$validity" =~ [rei] ]] \
		|| ! gpg --homedir "$gnupgHome" --batch --export "$REPO_OWNER_GPG_FINGERPRINT" > "$gnupgHome/keyring.gpg" 2>>"$LOG_FILE" \
		|| ! install -m 644 -D "$gnupgHome/keyring.gpg" "$REPO_KEYRING" &>>"$LOG_FILE"; then
		gpgconf --homedir "$gnupgHome" --kill all &>>"$LOG_FILE"
		rm -rf "$gnupgHome" &>>"$LOG_FILE"
		unrecoverableError $MSG_REPOSITORY_ADD_FAILED "$REPO_URL"
		logExit
		return
	fi
	gpgconf --homedir "$gnupgHome" --kill all &>>"$LOG_FILE"
	rm -rf "$gnupgHome" &>>"$LOG_FILE"

	writeToConsole $MSG_CODE_INSTALLED "$REPO_KEYRING"

	cat > "$REPO_SOURCES" <<EOF
Types: deb
URIs: $REPO_URL
Suites: $REPO_SUITE $REPO_PRE_RELEASE_SUITE
Components: $REPO_COMPONENT
Signed-By: $REPO_KEYRING
EOF
	chmod 644 "$REPO_SOURCES" &>>"$LOG_FILE"

	writeToConsole $MSG_CODE_INSTALLED "$REPO_SOURCES"

	logExit

}

function repository_remove_execute() {

	logEntry

	local f
	for f in "$REPO_SOURCES" "$REPO_KEYRING"; do
		if [[ -e "$f" ]]; then
			writeToConsole $MSG_DELETE_FILE "$f"
			if ! rm -f "$f" &>>"$LOG_FILE"; then
				unrecoverableError $MSG_UNINSTALL_FAILED "$f"
				logExit
				return
			fi
		fi
	done

	logExit

}

function package_install_execute() { # apt installs code, installer, config template and sample extensions

	logEntry

	local configExists=0
	[[ -f "$CONFIG_ABS_FILE" ]] && configExists=1

	writeToConsole $MSG_DOWNLOADING "$RASPIBACKUP_NAME"

	# dependencies come from the system repositories which might be outdated
	package_index_refresh all
	if ! executeApt apt-get install -y "$PACKAGE_NAME"; then
		unrecoverableError $MSG_PACKAGE_INSTALL_FAILED "$PACKAGE_NAME"
		logExit
		return
	fi

	SCRIPT_INSTALLED=1

	writeToConsole $MSG_CODE_INSTALLED "$RASPIBACKUP_NAME $(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"

	# postinst creates the config according to LANG, use the template of the selected language instead
	if (( ! configExists )); then
		local template="$PACKAGE_TEMPLATES_DIR/${CONFIG_DOWNLOAD_FILE["EN"]}"
		[[ $CONFIG_LANGUAGE == "DE" ]] && template="$PACKAGE_TEMPLATES_DIR/${CONFIG_DOWNLOAD_FILE["DE"]}"
		if ! install -m 600 "$template" "$CONFIG_ABS_FILE" &>>"$LOG_FILE"; then
			unrecoverableError $MSG_MOVE_FAILED "$CONFIG_ABS_FILE"
			logExit
			return
		fi
		CONFIG_INSTALLED=1
		writeToConsole $MSG_CODE_INSTALLED "$CONFIG_ABS_FILE"
	else
		config_merge_package_execute	# config of a former installation may miss new options
	fi

	logExit

}

function package_uninstall_execute() { # apt deletes code, installer, config, extension links and timers

	logEntry

	if isPackageInstalled; then
		writeToConsole $MSG_DELETE_FILE "$RASPIBACKUP_NAME"
		# apt-get -y refuses to remove a held package, e.g. after -R, -V or -F. The hold is released, so a later
		# installation starts without it
		if isPackageHeld && ! executeApt apt-mark unhold "$PACKAGE_NAME"; then
			unrecoverableError $MSG_PACKAGE_UNINSTALL_FAILED "$PACKAGE_NAME"
			logExit
			return
		fi
		if ! executeApt apt-get purge -y "$PACKAGE_NAME"; then
			unrecoverableError $MSG_PACKAGE_UNINSTALL_FAILED "$PACKAGE_NAME"
			logExit
			return
		fi
	fi

	logExit

}

function package_index_update_execute() { # apt-get update to get the versions available in the repository

	logEntry

	# installations made before the pre-release suite existed don't know any pre-release
	if [[ -f "$REPO_SOURCES" ]] && ! grep -Eq "^Suites:.* $REPO_PRE_RELEASE_SUITE( |$)" "$REPO_SOURCES"; then
		logItem "Adding suite $REPO_PRE_RELEASE_SUITE to $REPO_SOURCES"
		sed -i -E "s/^(Suites:.*)$/\1 $REPO_PRE_RELEASE_SUITE/" "$REPO_SOURCES" &>>"$LOG_FILE"
	fi

	if ! package_index_refresh; then
		unrecoverableError $MSG_PACKAGE_INDEX_UPDATE_FAILED
		logExit
		return
	fi

	logExit

}

function package_index_refresh() { # [all] - apt-get update of the raspiBackup repository only, once per invocation. all: of all repositories

	logEntry "$1"

	# Only the raspiBackup repository: that's one small InRelease and, if nothing changed, answered with
	# 304 Not Modified. So new versions are seen immediately without updating the system repositories
	# every time, which takes long on a Raspberry. List-Cleanup=0 keeps the lists of the other repositories.
	local -a options=(-o Dir::Etc::sourcelist="$REPO_SOURCES" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0)

	if [[ "$1" == all || ! -f "$REPO_SOURCES" ]]; then
		options=()
	elif (( PACKAGE_INDEX_REFRESHED )); then
		logItem "Package index of the repository already updated"
		logExit
		return 0
	fi

	writeToConsole $MSG_PACKAGE_INDEX_UPDATING	# can take a while, the menu shows a progress bar instead
	if ! executeApt apt-get update "${options[@]}"; then
		logExit 1
		return 1
	fi
	# apt rebuilds its cache of all repositories with the first apt-cache call after an update, that takes
	# seconds on a Raspberry. Do it here, the menu shows the progress bar, and not when the versions are read
	executeApt apt-cache gencaches

	PACKAGE_INDEX_REFRESHED=1

	logExit
	return 0

}

function packageInstall() { # apt-get install arguments - a held package can't be changed: the hold is released for the install
	# and set again if the install fails, otherwise apt upgrade would replace a version the user kept on purpose, e.g. with -R
	local held=0 rc

	if isPackageHeld; then
		held=1
		executeApt apt-mark unhold "$PACKAGE_NAME" || return 1
	fi

	executeApt apt-get install "$@"
	rc=$?

	if (( rc && held )); then
		logItem "Install failed, holding $PACKAGE_NAME again"
		executeApt apt-mark hold "$PACKAGE_NAME"
	fi

	return $rc
}

function package_version_execute() { # installs PACKAGE_TARGET_VERSION, holds it if PACKAGE_TARGET_HOLD is set

	logEntry "$PACKAGE_TARGET_VERSION hold: $PACKAGE_TARGET_HOLD"

	if ! packageInstall -y --allow-downgrades "$PACKAGE_NAME=$PACKAGE_TARGET_VERSION"; then
		unrecoverableError $MSG_PACKAGE_INSTALL_FAILED "$PACKAGE_NAME=$PACKAGE_TARGET_VERSION"
		logExit
		return
	fi

	if (( PACKAGE_TARGET_HOLD )) && ! executeApt apt-mark hold "$PACKAGE_NAME"; then
		unrecoverableError $MSG_PACKAGE_HOLD_FAILED "$PACKAGE_NAME"
		logExit
		return
	fi

	writeToConsole $MSG_CODE_INSTALLED "$RASPIBACKUP_NAME $PACKAGE_TARGET_VERSION"

	logExit

}

function isFixVersion() { # debianVersion - fix of a branch built with makePackage.sh --fix for one tester, e.g. 0.7.5-m1+m972.1
	[[ "$1" =~ \+m[0-9]+\.[0-9]+$ ]]
}

function repositoryUrl() { # URL of the raspiBackup repository in the apt sources, REPO_URL if there is none
	local url
	url="$(awk '$1 == "URIs:" { print $2; exit }' "$REPO_SOURCES" 2>>"$LOG_FILE")"
	echo "${url:-$REPO_URL}"
}

function package_fix_execute() { # branch - installs the newest fix of the branch and holds it, used by option -F

	logEntry "$1"

	local branch="$1" url dir latest version installed signer

	if [[ ! "$branch" =~ ^m_[0-9]+$ ]]; then
		writeToConsole $MSG_FIX_INVALID_BRANCH "$branch"
		logExit
		exit 1
	fi

	# the fixes are published next to the repository, but in no suite: apt never offers them to anybody
	url="$(repositoryUrl)/$REPO_FIXES_DIR/$branch"
	dir="$(mktemp -d)"
	chmod 755 "$dir" &>>"$LOG_FILE"	# apt reads the package as user _apt

	# 'latest' contains the file name of the newest fix
	if ! downloadFile "$url/latest" "$dir/latest"; then
		rm -rf "$dir" &>>"$LOG_FILE"
		writeToConsole $MSG_FIX_NOT_FOUND "$branch" "$url"
		logExit
		exit 1
	fi
	latest="$(head -n 1 "$dir/latest")"
	logItem "Latest fix: $latest"
	if [[ ! "$latest" =~ ^${PACKAGE_NAME}_[A-Za-z0-9.+~-]+_all\.deb$ ]] \
		|| ! downloadFile "$url/$latest" "$dir/$latest" || ! downloadFile "$url/$latest.sig" "$dir/$latest.sig"; then
		rm -rf "$dir" &>>"$LOG_FILE"
		writeToConsole $MSG_FIX_NOT_FOUND "$branch" "$url"
		logExit
		exit 1
	fi
	chmod 644 "$dir/$latest" &>>"$LOG_FILE"

	# signed with the key apt trusts for the repository, raspiBackupInstall.sh accepted it by its fingerprint
	signer="$(gpgv --keyring "$REPO_KEYRING" --status-fd 1 "$dir/$latest.sig" "$dir/$latest" 2>>"$LOG_FILE" | awk '$2 == "VALIDSIG" { print $NF }')"
	version="$(dpkg-deb -f "$dir/$latest" Version 2>>"$LOG_FILE")"
	logItem "Signer: $signer version: $version"
	if [[ -z "$signer" || "$(dpkg-deb -f "$dir/$latest" Package 2>>"$LOG_FILE")" != "$PACKAGE_NAME" ]] \
		|| ! isFixVersion "$version" || [[ "$version" != *"+m${branch#m_}."* ]]; then
		rm -rf "$dir" &>>"$LOG_FILE"
		writeToConsole $MSG_FIX_INVALID "$latest" "$branch"
		logExit
		exit 1
	fi

	installed="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	if [[ "$installed" == "$version" ]]; then
		rm -rf "$dir" &>>"$LOG_FILE"
		writeToConsole $MSG_FIX_ALREADY_INSTALLED "$version"
		logExit
		return
	fi
	if dpkg --compare-versions "$version" lt "$installed" && ! askYesNo $MSG_FIX_DOWNGRADE "$installed" "$version"; then
		rm -rf "$dir" &>>"$LOG_FILE"
		logExit
		exit 1
	fi

	if ! packageInstall -y --allow-downgrades "$dir/$latest"; then
		rm -rf "$dir" &>>"$LOG_FILE"
		unrecoverableError $MSG_PACKAGE_INSTALL_FAILED "$latest"
		logExit
		return
	fi
	rm -rf "$dir" &>>"$LOG_FILE"

	# nothing replaces the fix until the tester reverts it with -R or updates with -U, not even a beta or another hotfix
	if ! executeApt apt-mark hold "$PACKAGE_NAME"; then
		unrecoverableError $MSG_PACKAGE_HOLD_FAILED "$PACKAGE_NAME"
		logExit
		return
	fi

	writeToConsole $MSG_FIX_INSTALLED "$version" "$branch"

	logExit

}

function package_revert_execute() { # installs the previous release and holds it, used by option -R

	logEntry

	package_index_update_execute
	parsePackageVersions

	if [[ -z "$PACKAGE_VERSION_PREVIOUS" ]]; then
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_PACKAGE_NO_PREVIOUS "$PACKAGE_VERSION_INSTALLED"
		logExit
		exit 1
	fi

	package_change_execute "$PACKAGE_VERSION_PREVIOUS" 1 $MSG_PACKAGE_HELD_REVERT
	writeToConsole $MSG_PACKAGE_HELD "$PACKAGE_TARGET_VERSION"

	logExit

}

function isMigrationRevertible() { # the package replaced an installation without apt, which revertMigration.sh restores
	(( PACKAGE_MODE )) && [[ -x "$REVERT_MIGRATION_SCRIPT" && -f "$LEGACY_DIRECTORY/files$BIN_DIR/raspiBackup.sh" ]]
}

function legacyVersion() { # version of raspiBackup installed without apt, saved by the migration
	grep -m1 -oP '^VERSION="\K[^"]*' "$LEGACY_DIRECTORY/files$BIN_DIR/raspiBackup.sh" 2>>"$LOG_FILE" || echo "?"
}

function migration_revert_option_execute() { # option -M: asks, then restores the installation without apt

	logEntry

	if ! isMigrationRevertible; then
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_MIGRATION_NOT_REVERTIBLE
		logExit
		exit 1
	fi
	if ! askYesNo $MSG_MIGRATION_REVERT_CONFIRM "$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")" "$(legacyVersion)"; then
		logExit
		exit 1
	fi
	migration_revert_execute

}

function migration_revert_do() { # menu P6: asks, then restores the installation without apt

	logEntry

	local m; m="$(getMessageText $MSG_MIGRATION_REVERT_CONFIRM "$PACKAGE_VERSION_INSTALLED" "$(legacyVersion)")"
	local y; y="$(getMessageText $BUTTON_YES)"
	local n; n="$(getMessageText $BUTTON_NO)"
	local tt; tt="$(getMessageText $TITLE_CONFIRM)"

	if ! whiptail --yesno "$m" --title "$tt" --yes-button "$y" --no-button "$n" --defaultno $ROWS_MSGBOX $WINDOW_COLS 2; then
		logExit
		return
	fi
	clear
	migration_revert_execute

}

function migration_revert_execute() { # runs revertMigration.sh created by preinst of the package and exits

	logEntry

	# raspiBackupConfig is removed with the package: this process keeps running, but there is no menu to return to
	logItem "$REVERT_MIGRATION_SCRIPT -y"
	"$REVERT_MIGRATION_SCRIPT" -y 2>&1 | tee -a "$LOG_FILE"
	local rc=${PIPESTATUS[0]}
	logItem "rc: $rc"
	if (( rc )); then
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_MIGRATION_REVERT_FAILED "$rc"
	fi

	logExit
	exit $rc

}

function packageDebianVersion() { # version - VERSION of raspiBackup or Debian version -> Debian version: 0.7.5-beta1 -> 0.7.5~beta1
	sed -E -e 's/_/-/g' -e 's/-(alpha|beta|rc)/~\L\1/I' <<< "$1"
}

function sortedVersions() { # versions read from stdin, newest first
	local v i
	local -a sorted=()
	while read -r v; do
		[[ -z "$v" ]] && continue
		for (( i = 0; i < ${#sorted[@]}; i++ )); do
			dpkg --compare-versions "$v" gt "${sorted[$i]}" && break
		done
		sorted=( "${sorted[@]:0:$i}" "$v" "${sorted[@]:$i}" )
	done
	(( ${#sorted[@]} )) && printf '%s\n' "${sorted[@]}"
}

function packageOtherVersions() { # versions which can be installed instead of the installed one, newest first, see parsePackageVersions
	{ packageVersions "$REPO_SUITE"; packageVersions "$REPO_PRE_RELEASE_SUITE"; } | withoutDeprecatedVersions \
		| grep -vxF -- "$PACKAGE_VERSION_INSTALLED" | sortedVersions
}

function packageHoldFor() { # version - 1 if the version has to be held, see parsePackageVersions
	# the latest release and the latest beta aren't held, like -U, -p and -S, any other version is held like -R.
	# A beta older than the latest release is held too, apt upgrade would replace it by the release
	if [[ "$1" == "$PACKAGE_VERSION_STABLE" ]]; then
		echo 0
	elif [[ "$1" == "$PACKAGE_VERSION_PRE_RELEASE" ]] \
		&& { [[ -z "$PACKAGE_VERSION_STABLE" ]] || dpkg --compare-versions "$1" gt "$PACKAGE_VERSION_STABLE"; }; then
		echo 0
	else
		echo 1
	fi
}

function package_version_option_execute() { # version - installs a version of the repository, used by option -V like update menu P5

	logEntry "$1"

	package_index_update_execute
	parsePackageVersions

	local version installed="$PACKAGE_VERSION_INSTALLED" hold question=$MSG_PACKAGE_HELD_UPDATE
	version="$(packageDebianVersion "$1")"

	if [[ "$version" == "$installed" ]]; then
		writeToConsole $MSG_PACKAGE_VERSION_INSTALLED "$version"
		logExit
		exit 0
	fi
	if ! { packageVersions "$REPO_SUITE"; packageVersions "$REPO_PRE_RELEASE_SUITE"; } | grep -qxF -- "$version"; then
		writeToConsole $MSG_PACKAGE_VERSION_UNKNOWN "$1" "$(packageOtherVersions | paste -sd ' ')"
		logExit
		exit 1
	fi
	if isPackageVersionDeprecated "$version"; then
		writeToConsole $MSG_PACKAGE_VERSION_DEPRECATED "$version"
		logExit
		exit 1
	fi

	hold="$(packageHoldFor "$version")"
	dpkg --compare-versions "$version" lt "$installed" && question=$MSG_PACKAGE_HELD_REVERT
	package_change_execute "$version" "$hold" $question
	if (( hold )); then
		writeToConsole $MSG_PACKAGE_VERSION_KEPT "$version"
	else
		writeToConsole $MSG_PACKAGE_UPGRADED "$installed" "$version"
	fi

	logExit

}

function package_other_version_menu() { # update menu P5: select a version of the repository and install it

	logEntry

	local -a versions=() items=()
	local v note
	mapfile -t versions <<< "$PACKAGE_OTHER_VERSIONS"	# not empty, otherwise P5 isn't available
	for v in "${versions[@]}"; do
		if [[ "$v" == "$PACKAGE_VERSION_STABLE" ]]; then
			note="latest release"
		elif [[ "$v" == "$PACKAGE_VERSION_PRE_RELEASE" ]]; then
			note="latest pre-release"
		elif [[ -n "$(preReleaseKind "$v")" ]]; then
			note="$(preReleaseName "$v")"
		elif [[ "$v" =~ -m[0-9]+$ ]]; then
			note="hotfix"
		elif [[ "$v" =~ -[0-9]+$ ]]; then
			note="minor fix"
		else
			note="release"
		fi
		dpkg --compare-versions "$v" lt "$PACKAGE_VERSION_INSTALLED" && note="$note, older"
		items+=("$v" "$note")
	done

	getMenuText $MENU_PACKAGE_OTHER tt
	local b1; b1=$(getMessageText $BUTTON_BACK)
	local o1; o1=$(getMessageText $BUTTON_SELECT)
	local selected
	selected=$(whiptail --title "${tt[1]}" --menu "$PACKAGE_VERSION_INSTALLED" $WT_HEIGHT $WT_WIDTH $WT_MENU_HEIGHT --cancel-button "$b1" --ok-button "$o1" \
		"${items[@]}" 3>&1 1>&2 2>&3)
	if (( $? == 0 )) && [[ -n "$selected" ]]; then
		package_version_do "$selected" "$(packageHoldFor "$selected")"
	fi

	logExit

}

function package_pre_release_execute() { # installs or updates the most current pre-release, used by option -p like update menu P3

	logEntry

	package_index_update_execute
	parsePackageVersions

	if [[ -z "$PACKAGE_OFFER_PRE_RELEASE" ]]; then
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_PACKAGE_NO_PRE_RELEASE "$PACKAGE_PRE_RELEASE_NEWER_THAN"
		logExit
		exit 1
	fi

	package_change_execute "$PACKAGE_OFFER_PRE_RELEASE" "$(packageHoldFor "$PACKAGE_OFFER_PRE_RELEASE")" $MSG_PACKAGE_HELD_UPDATE

	logExit

}

function package_revert_pre_release_execute() { # reverts a beta to the current release, used by option -S like update menu P4

	logEntry

	package_index_update_execute
	parsePackageVersions

	if [[ -z "$PACKAGE_OFFER_REVERT_PRE_RELEASE" ]]; then
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_PACKAGE_NO_REVERT_PRE_RELEASE "$PACKAGE_VERSION_INSTALLED"
		logExit
		exit 1
	fi

	package_change_execute "$PACKAGE_OFFER_REVERT_PRE_RELEASE" 0 $MSG_PACKAGE_HELD_UPDATE

	logExit

}

function package_change_execute() { # version hold heldQuestion - installs the version, asks before a held version is changed

	logEntry "$@"

	if isPackageHeld && ! askYesNo $3 "$PACKAGE_VERSION_INSTALLED" "$1"; then
		writeToConsole $MSG_PACKAGE_HELD "$PACKAGE_VERSION_INSTALLED"
		logExit
		exit 0
	fi

	PACKAGE_TARGET_VERSION="$1"
	PACKAGE_TARGET_HOLD="$2"
	package_version_execute

	logExit

}

function preReleaseKind() { # debianVersion - alpha, beta or rc for a pre-release, empty for a release, same as in raspiBackup
	[[ "$1" =~ ~(alpha|beta|rc) ]] && echo "${BASH_REMATCH[1]}"
}

function newestPreReleases() { # newerThan - newest alpha, beta and rc read from stdin which are newer than newerThan, newest first
	local v kind rest
	local -A newest=()
	while read -r v; do
		kind="$(preReleaseKind "$v")"
		[[ -z "$kind" ]] && continue
		dpkg --compare-versions "$v" gt "$1" || continue
		if [[ -z "${newest[$kind]}" ]] || dpkg --compare-versions "$v" gt "${newest[$kind]}"; then
			newest[$kind]="$v"
		fi
	done
	rest="$(printf '%s\n' "${newest[@]}")"
	while [[ -n "$rest" ]]; do
		v="$(highestVersion <<< "$rest")"
		echo "$v"
		rest="$(grep -vxF -- "$v" <<< "$rest")"
	done
}

function preReleaseName() { # debianVersion - alpha, beta or release candidate, used in the list of P5
	local kind
	kind="$(preReleaseKind "$1")"
	[[ "$kind" == rc ]] && kind="release candidate"
	echo "$kind"
}

function isPreReleaseVersion() { # debianVersion - pre-releases 0.7.5~alpha1, 0.7.5~beta1 and 0.7.5~rc1 are in suite beta, a fix of a branch like 0.7.5-m1+m972.1 isn't
	[[ "$1" =~ ~(alpha|beta|rc) ]]
}

function isPackageHeld() {
	apt-mark showhold "$PACKAGE_NAME" 2>>"$LOG_FILE" | grep -qx "$PACKAGE_NAME"
}

function packageCandidate() { # version apt-get installs, a hold doesn't change it, for an installed beta it's the latest beta or the release which follows it
	local candidate; candidate="$(apt-cache policy "$PACKAGE_NAME" 2>>"$LOG_FILE" | awk '$1 == "Candidate:" { print $2 }')"
	[[ "$candidate" == "(none)" ]] && candidate=""
	echo "$candidate"
}

function packageVersions() { # suite - versions of the package available in the suite, madison lists them once per architecture, e.g. arm64 and armhf
	apt-cache madison "$PACKAGE_NAME" 2>>"$LOG_FILE" \
		| awk -F'|' -v suite="$1" '{ gsub(/ /, "", $2); split($3, a, " "); split(a[2], s, "/"); if (s[1] == suite && !seen[$2]++) print $2 }'
}

# Versions marked as deprecated in the signed apt repository: field 'Deprecated: yes' of the package index,
# set by build/buildRepo.sh for DEPRECATED of build/build.conf. They are never offered.
function deprecatedPackageVersions() {
	apt-cache show "$PACKAGE_NAME" 2>>"$LOG_FILE" \
		| awk 'BEGIN { RS = "" } { v = ""; d = 0; n = split($0, line, "\n")
			for (i = 1; i <= n; i++) { if (line[i] ~ /^Version: /) v = substr(line[i], 10); if (line[i] ~ /^Deprecated: *yes *$/) d = 1 }
			if (d && v != "") print v }' | sort -u
}

function isPackageVersionDeprecated() { # version - true if marked as deprecated in the apt repository, read by parsePackageVersions
	[[ -n "$1" ]] && grep -qxF -- "$1" <<< "$PACKAGE_VERSIONS_DEPRECATED"
}

function withoutDeprecatedVersions() { # versions read from stdin which aren't marked as deprecated in the apt repository
	local v
	while read -r v; do
		[[ -z "$v" ]] && continue
		isPackageVersionDeprecated "$v" && continue
		echo "$v"
	done
}

function highestVersion() { # [lowerThan] - highest version read from stdin, optionally only versions lower than lowerThan
	local v max=""
	while read -r v; do
		[[ -n "$1" ]] && ! dpkg --compare-versions "$v" lt "$1" && continue
		if [[ -z "$max" ]] || dpkg --compare-versions "$v" gt "$max"; then
			max="$v"
		fi
	done
	echo "$max"
}

function parsePackageVersions() { # sets the installed version and the versions the update menu offers

	logEntry

	PACKAGE_VERSION_INSTALLED="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	PACKAGE_VERSION_CANDIDATE="$(packageCandidate)"
	PACKAGE_VERSIONS_DEPRECATED="$(deprecatedPackageVersions)"	# never offered
	PACKAGE_VERSION_STABLE="$(packageVersions "$REPO_SUITE" | withoutDeprecatedVersions | highestVersion)"
	PACKAGE_VERSION_PRE_RELEASE="$(packageVersions "$REPO_PRE_RELEASE_SUITE" | withoutDeprecatedVersions | highestVersion)"
	PACKAGE_VERSION_PREVIOUS=""
	if ! isPreReleaseVersion "$PACKAGE_VERSION_INSTALLED"; then	# for a beta the previous release is the current release
		PACKAGE_VERSION_PREVIOUS="$(packageVersions "$REPO_SUITE" | withoutDeprecatedVersions | highestVersion "$PACKAGE_VERSION_INSTALLED")"
	fi

	# versions offered by the update menu P1-P4 and options -U, -R, -p and -S, empty if not available
	local i="$PACKAGE_VERSION_INSTALLED"
	PACKAGE_OFFER_UPDATE="" PACKAGE_OFFER_PRE_RELEASE="" PACKAGE_OFFER_REVERT_PRE_RELEASE=""
	if [[ -n "$PACKAGE_VERSION_CANDIDATE" ]] && dpkg --compare-versions "$PACKAGE_VERSION_CANDIDATE" gt "$i"; then
		PACKAGE_OFFER_UPDATE="$PACKAGE_VERSION_CANDIDATE"
	fi
	# apt would install a deprecated version: offer the newest one which isn't deprecated, for a beta also the betas
	if isPackageVersionDeprecated "$PACKAGE_OFFER_UPDATE"; then
		PACKAGE_OFFER_UPDATE="$( { packageVersions "$REPO_SUITE"; isPreReleaseVersion "$i" && packageVersions "$REPO_PRE_RELEASE_SUITE"; } \
			| withoutDeprecatedVersions | highestVersion)"
		if [[ -n "$PACKAGE_OFFER_UPDATE" ]] && ! dpkg --compare-versions "$PACKAGE_OFFER_UPDATE" gt "$i"; then
			PACKAGE_OFFER_UPDATE=""
		fi
	fi
	# a fix of a branch is installed from a file, so the candidate of apt can be a beta: offer the newest release
	if isFixVersion "$i"; then
		PACKAGE_OFFER_UPDATE=""
		if [[ -n "$PACKAGE_VERSION_STABLE" ]] && dpkg --compare-versions "$PACKAGE_VERSION_STABLE" gt "$i"; then
			PACKAGE_OFFER_UPDATE="$PACKAGE_VERSION_STABLE"
		fi
	fi
	# P3 and -p offer the most current pre-release newer than the installed version and the latest release (rc > beta >
	# alpha of the same version). Pre-releases older than the latest release, even a deprecated one, are outdated like
	# in raspiBackup
	local latestRelease
	PACKAGE_PRE_RELEASE_NEWER_THAN="$i"	# the installed version or the latest release, reported by -p without a pre-release
	latestRelease="$(packageVersions "$REPO_SUITE" | highestVersion)"
	if [[ -n "$latestRelease" ]] && dpkg --compare-versions "$latestRelease" gt "$i"; then
		PACKAGE_PRE_RELEASE_NEWER_THAN="$latestRelease"
	fi
	PACKAGE_OFFER_PRE_RELEASE="$(packageVersions "$REPO_PRE_RELEASE_SUITE" | withoutDeprecatedVersions | newestPreReleases "$PACKAGE_PRE_RELEASE_NEWER_THAN" | head -n 1)"
	if isPreReleaseVersion "$i" && [[ -n "$PACKAGE_VERSION_STABLE" ]] && dpkg --compare-versions "$PACKAGE_VERSION_STABLE" lt "$i"; then
		PACKAGE_OFFER_REVERT_PRE_RELEASE="$PACKAGE_VERSION_STABLE"
	fi

	logItem "installed: $PACKAGE_VERSION_INSTALLED candidate: $PACKAGE_VERSION_CANDIDATE stable: $PACKAGE_VERSION_STABLE previous: $PACKAGE_VERSION_PREVIOUS pre-release: $PACKAGE_VERSION_PRE_RELEASE"
	logItem "offered update: $PACKAGE_OFFER_UPDATE pre-release: $PACKAGE_OFFER_PRE_RELEASE revert pre-release: $PACKAGE_OFFER_REVERT_PRE_RELEASE deprecated: ${PACKAGE_VERSIONS_DEPRECATED//$'\n'/ }"

	logExit

}

function downloadFile() { # url, targetFileName
		logEntry "URL: $1, file: $2"
		local url="$1"
		local file="$2"
		local f; f=$(mktemp)
		local httpCode rc
		httpCode=$(curl -sSL -o "$f" -m $DOWNLOAD_TIMEOUT -w '%{http_code}' -L "$url" 2>>$LOG_FILE)
		rc=$?	# of curl, not of local
		logItem "httpCode: $httpCode RC: $rc"
		# a file:// URL has no HTTP code (000), e.g. the repository of the package test
		if [[ $rc != 0 || ( ${httpCode:0:1} != "2" && ! ( "$url" == file://* && "$httpCode" == "000" ) ) ]]; then
			rm $f &>>$LOG_FILE
			logExit $httpCode
			# errors of curl have no HTTP code either, 000 would be return code 0
			[[ "$httpCode" =~ ^[1-9][0-9]*$ ]] && return $httpCode
			return 1
		fi

		if head -n 1 "$f" | grep -q "^<!DOCTYPE html>"; then						# Download plugin doesn't return 404 if file not found but a HTML doc
			rm $f &>>$LOG_FILE
			logExit 404
			return 1	# callers only check for an error, the HTTP code is logged
		fi
		mv $f $file &>>$LOG_FILE
		logExit 0
		return 0
}

function extensions_uninstall_execute() {

	logEntry


	if ls $FILE_TO_INSTALL_ABS_PATH/${RASPIBACKUP_NAME}_*.sh >&/dev/null; then
		if ! rm -f $FILE_TO_INSTALL_ABS_PATH/${RASPIBACKUP_NAME}_*.sh &>>"$LOG_FILE"; then
			unrecoverableError $MSG_SAMPLEEXTENSION_UNINSTALL_FAILED "rm extensions"
			return
		fi
		writeToConsole $MSG_SAMPLEEXTENSION_UNINSTALL_SUCCESS
	fi

	if [[ -f "$CONFIG_ABS_FILE" ]]; then
		sed -i -E "s/DEFAULT_EXTENSIONS=.*\$/DEFAULT_EXTENSIONS=\"\"/" "$CONFIG_ABS_FILE"
	fi

	logExit

}

function getActiveServices() {
	logEntry

	logItem "$EXCLUDE_SERVICES_REGEX"
	local as=""
	while 	IFS=" " read s _; do
		if [[ $s == *".service" ]]; then
			as+=" $(sed 's/\.service$//' <<< "$s")"
		fi
	done < <(systemctl list-units --type=service --state=active | grep "active running" | grep -v "$EXCLUDE_SERVICES_REGEX" | awk '{print $1}' )
	echo "$as"
	logExit "$as"
}

function getPartitionNumbers() { # device, e.g. /dev/mmcblk0

#	/dev/sda1 256M c W95
#	/dev/sda2 14.3G 83 Linux
#	/dev/sda5 265G 83 Linux

	logEntry $1
	local ap=""
	ap="$(LANG=C fdisk -l $1 | grep ^/dev | awk '{ print $1,$5,$6,$7,$8,$9,$10}' | grep -v -E " 8?5 " | sed -E "s@${1}p?@@" )"
#	"1 256M c W95"
#	"2 14.3G 83 Linux"
#	"5 265G 83 Linux"
	logItem "Partitions: $ap"
# now remove partition type info
	local apr; apr="$(cut -d ' ' -f 1-2,4- <<< "$ap")"
#	"1 256M W95"
#	"2 14.3G Linux"
#	"5 265G Linux"
	echo "$apr"
	logExit "$apr"

}

function isPathMounted() { # dir

	logEntry "$1"

	local path
	local rc=1
	path=$1

	while [[ "$path" != "" ]]; do
		logItem "Path: $path"
		if mountpoint -q "$path"; then
			rc=0
			break
		fi
		path=${path%/*}
	done

	logExit "$rc"

	return $rc
}

function getStartStopCommands() { # listOfServicesToStop pcommandvarname scommandvarname

	logEntry "$1"

	local startServices
	IFS=" "
	read -r -a startServices <<< "$1"
	logItem "Number of entries: ${#startServices[@]}"

	local sc="" pc="" and=""

	for s in "${startServices[@]}"; do
		logItem "Processing $s"
		pc="$pc $and systemctl stop \\'$s\\'"
		sc="systemctl start \\'$s\\' $and $sc"
		[[ -z $and ]] && and="&&"
	done

	#pc="systemctl stop $1"
	#sc="systemctl start $1"

	pc=$(sed -e 's/ \+/ /g' <<< "$pc" | xargs)
	sc=$(sed -e 's/ \+/ /g' <<< "$sc" | xargs)

	printf -v "${2}" "%s" "$pc"
	printf -v "${3}" "%s" "$sc"

	logItem "$2: $pc"
	logItem "$3: $sc"

	logExit
}

function parseConfig() {
	logEntry $CONFIG_PARSED

	if (( ! $CONFIG_PARSED )); then

		matches=$(grep -E "DEFAULT_(MSG_LEVEL|KEEPBACKUPS|BACKUPPATH|BACKUPTYPE|ZIP_BACKUP|PARTITIONBASED_BACKUP|PARTITIONS_TO_BACKUP|LANGUAGE|STARTSERVICES|STOPSERVICES|EMAIL|MAIL_PROGRAM|SMART_RECYCLE|SMART_RECYCLE_DRYRUN|SMART_RECYCLE_OPTIONS|RESIZE_FS|TAR_COMPRESSION_TOOL|CLONE_DEVICE|CLONE_PARTUUID)=" "$CONFIG_ABS_FILE")
		while IFS="=" read key value; do
			key=${key//\"/}
			key=${key/DEFAULT/CONFIG}
			value=${value//\"/}
			if [[ $key =~ .*SERVICES.* ]]; then
				if [[ "$value" == "$IGNORE_START_STOP_CHAR" ]]; then
					value=""
				else
					value=$(sed -e 's/start//g' -e 's/stop//g' -e 's/systemctl//g' -e 's/\&\&//g' -e 's/ \+/ /g' <<< "$value"  | xargs )
				fi
			fi
			logItem "$key=$value"
			eval "$key=\"$value\""
			if [[ $key == "CONFIG_LANGUAGE" ]]; then
				[[ -z "$value"  ]] && CONFIG_LANGUAGE="${LANG_SYSTEM^^}"
			fi

		done <<< "$matches"
		CONFIG_PARSED=1
	fi
	logExit $CONFIG_PARSED
}

function config_update_execute() {

	logEntry

	writeToConsole $MSG_UPDATING_CONFIG "$CONFIG_ABS_FILE"

	logItem "Language: $CONFIG_LANGUAGE"
	logItem "Mode: $CONFIG_PARTITIONBASED_BACKUP"
	logItem "Partitions: $CONFIG_PARTITIONS_TO_BACKUP"
	logItem "Type: $CONFIG_BACKUPTYPE"
	logItem "Zip: $CONFIG_ZIP_BACKUP"
	logItem "Tar compression tool: $CONFIG_TAR_COMPRESSION_TOOL"
	logItem "Keep: $CONFIG_KEEPBACKUPS"
	logItem "Recycle: $CONFIG_SMART_RECYCLE"
	logItem "Recycleoptions: $CONFIG_SMART_RECYCLE_OPTIONS"
	logItem "Dryrun: $CONFIG_SMART_RECYCLE_DRYRUN"
	logItem "Msglevel: $CONFIG_MSG_LEVEL"
	logItem "CloneDevice: $CONFIG_CLONE_DEVICE"
	logItem "ClonePartuuid: $CONFIG_CLONE_PARTUUID"
	logItem "Backuppath: $CONFIG_BACKUPPATH"
	logItem "Stop: $CONFIG_STOPSERVICES"
	logItem "Start: $CONFIG_STARTSERVICES"
	logItem "eMail: $CONFIG_EMAIL"
	logItem "mailProgram: $CONFIG_MAIL_PROGRAM"
	logItem "Resize: $CONFIG_RESIZE_ROOTFS"

	sed -i -E "s/^(#?\s?)?DEFAULT_LANGUAGE=.*\$/DEFAULT_LANGUAGE=\"$CONFIG_LANGUAGE\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_PARTITIONBASED_BACKUP=.*\$/DEFAULT_PARTITIONBASED_BACKUP=\"$CONFIG_PARTITIONBASED_BACKUP\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_PARTITIONS_TO_BACKUP=.*\$/DEFAULT_PARTITIONS_TO_BACKUP=\"$CONFIG_PARTITIONS_TO_BACKUP\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_BACKUPTYPE=.*\$/DEFAULT_BACKUPTYPE=\"$CONFIG_BACKUPTYPE\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_ZIP_BACKUP=.*\$/DEFAULT_ZIP_BACKUP=\"$CONFIG_ZIP_BACKUP\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_TAR_COMPRESSION_TOOL=.*\$/DEFAULT_TAR_COMPRESSION_TOOL=\"$CONFIG_TAR_COMPRESSION_TOOL\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_KEEPBACKUPS=.*$/DEFAULT_KEEPBACKUPS=\"$CONFIG_KEEPBACKUPS\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_SMART_RECYCLE=.*$/DEFAULT_SMART_RECYCLE=\"$CONFIG_SMART_RECYCLE\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_SMART_RECYCLE_OPTIONS=.*$/DEFAULT_SMART_RECYCLE_OPTIONS=\"$CONFIG_SMART_RECYCLE_OPTIONS\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_SMART_RECYCLE_DRYRUN=.*$/DEFAULT_SMART_RECYCLE_DRYRUN=\"$CONFIG_SMART_RECYCLE_DRYRUN\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_MSG_LEVEL=.*$/DEFAULT_MSG_LEVEL=\"$CONFIG_MSG_LEVEL\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_EMAIL=.*$/DEFAULT_EMAIL=\"$CONFIG_EMAIL\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_MAIL_PROGRAM=.*$/DEFAULT_MAIL_PROGRAM=\"$CONFIG_MAIL_PROGRAM\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_CLONE_PARTUUID=.*$/DEFAULT_CLONE_PARTUUID=\"$CONFIG_CLONE_PARTUUID\"/" "$CONFIG_ABS_FILE"
	local c; c=$(sed 's_/_\\/_g' <<< "$CONFIG_CLONE_DEVICE")
	sed -i -E "s/^(#?\s?)?DEFAULT_CLONE_DEVICE=.*$/DEFAULT_CLONE_DEVICE=\"$c\"/" "$CONFIG_ABS_FILE"
	local f; f=$(sed 's_/_\\/_g' <<< "$CONFIG_BACKUPPATH")
	sed -i -E "s/^(#?\s?)?DEFAULT_BACKUPPATH=.*$/DEFAULT_BACKUPPATH=\"$f\"/" "$CONFIG_ABS_FILE"

	local pline sline
	if [[ "$CONFIG_STOPSERVICES" != "$IGNORE_START_STOP_CHAR" && -n "$CONFIG_STOPSERVICES" ]]; then
		getStartStopCommands "$CONFIG_STOPSERVICES" "pline" "sline"
		pline=$(sed 's/\&/\\\&/g' <<< "$pline")
		sline=$(sed 's/\&/\\\&/g' <<< "$sline")
	else
		pline="$IGNORE_START_STOP_CHAR"
		sline="$IGNORE_START_STOP_CHAR"
	fi

	logItem "pline: $pline"
	logItem "sline: $sline"

	sed -i -E "s/^(#?\s?)?DEFAULT_STOPSERVICES=.*$/DEFAULT_STOPSERVICES=\"$pline\"/" "$CONFIG_ABS_FILE"
	sed -i -E "s/^(#?\s?)?DEFAULT_STARTSERVICES=.*$/DEFAULT_STARTSERVICES=\"$sline\"/" "$CONFIG_ABS_FILE"

	logExit

}

CONFIG_VERSION_VARNAME="VERSION_.*CONF.*"						# used to lookup VERSION_CONFIG in config files

function configTemplateName() { # - name of the config template matching the language of the current config
	local lang
	lang="$(grep -E "^DEFAULT_LANGUAGE=" "$CONFIG_ABS_FILE" 2>/dev/null | cut -d= -f2 | sed -e 's/[[:space:]]*#.*$//' -e 's/"//g')"
	[[ -z "$lang" ]] && lang="$LANG_SYSTEM"
	if [[ "${lang^^}" == "DE" ]]; then
		echo "${CONFIG_DOWNLOAD_FILE["DE"]}"
	else
		echo "${CONFIG_DOWNLOAD_FILE["EN"]}"
	fi
}

function isConfigTemplateNewer() { # template - true if the template has a newer config version than the config, a downgrade keeps the newer config

	logEntry "$1"

	local oldVersion newVersion rc=1
	if [[ -f "$CONFIG_ABS_FILE" && -f "$1" ]]; then
		oldVersion="$(extractVersionFromFile "$CONFIG_ABS_FILE" "$CONFIG_VERSION_VARNAME")"
		newVersion="$(extractVersionFromFile "$1" "$CONFIG_VERSION_VARNAME")"
		logItem "Config version: $oldVersion - template version: $newVersion"
		(( $(compareVersions "$oldVersion" "$newVersion") < 0 )) && rc=0
	fi

	logExit $rc
	return $rc

}

function config_merge_execute() { # template - adds new options of the template to the config and comments out deleted options

	logEntry "$1"

	local template="$1"
	local merged="$CONFIG_ABS_FILE.merged"

	if [[ ! -f "$CONFIG_ABS_FILE" || ! -f "$template" ]]; then
		logExit "Config or template missing"
		return
	fi

	local oldVersion newVersion
	oldVersion="$(extractVersionFromFile "$CONFIG_ABS_FILE" "$CONFIG_VERSION_VARNAME")"
	newVersion="$(extractVersionFromFile "$template" "$CONFIG_VERSION_VARNAME")"

	if ! isConfigTemplateNewer "$template"; then
		logExit "Config is up to date"
		return
	fi

	local line kw oldLine added=0 deleted=0
	rm -f "$merged" &>>"$LOG_FILE"

	# stdout goes to the merged config, messages to the console with fd 3
	{
		# options of the template, existing options keep their current value
		while IFS= read -r line; do
			if [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]]; then
				echo "$line"
				continue
			fi
			kw="${line%%=*}"
			if [[ "$kw" =~ $CONFIG_VERSION_VARNAME ]]; then
				echo "$line"
				continue
			fi
			if oldLine="$(grep -m 1 "^$kw=" "$CONFIG_ABS_FILE")"; then
				echo "$oldLine"
			else
				printf "# >>>>> NEW OPTION added in config version %s <<<<< \n" "$newVersion"
				echo "$line"
				writeToConsole $MSG_CONFIG_OPTION_ADDED "$kw" >&3
				(( added++ ))
			fi
		done < "$template"

		# options which no longer exist are kept as comment
		while IFS= read -r line; do
			if [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]]; then
				continue
			fi
			kw="${line%%=*}"
			if [[ "$kw" =~ $CONFIG_VERSION_VARNAME || "$kw" == "UUID" ]]; then
				continue
			fi
			if ! grep -q "^$kw=" "$template"; then
				echo ""
				printf "# >>>>> OPTION DELETED in config version %s <<<<< \n" "$newVersion"
				echo "# $line"
				writeToConsole $MSG_CONFIG_OPTION_DELETED "$kw" >&3
				(( deleted++ ))
			fi
		done < "$CONFIG_ABS_FILE"
	} 3>&1 > "$merged" 2>>"$LOG_FILE"

	logItem "Added: $added - deleted: $deleted"

	# config may contain pwds, keys et al
	local saved="$CONFIG_ABS_FILE.v$oldVersion"
	if ! cp -a "$CONFIG_ABS_FILE" "$saved" &>>"$LOG_FILE" \
		|| ! chmod 600 "$merged" &>>"$LOG_FILE" \
		|| ! mv "$merged" "$CONFIG_ABS_FILE" &>>"$LOG_FILE"; then
		rm -f "$merged" &>>"$LOG_FILE"
		unrecoverableError $MSG_CONFIG_MERGE_FAILED "$CONFIG_ABS_FILE" "$template"
		logExit
		return
	fi

	CONFIG_PARSED=0
	writeToConsole $MSG_CONFIG_MERGED "$CONFIG_ABS_FILE" "$oldVersion" "$newVersion" "$saved"

	logExit

}

function config_merge_package_execute() { # merges the config template installed by the package into the config

	logEntry

	config_merge_execute "$PACKAGE_TEMPLATES_DIR/$(configTemplateName)"

	logExit

}

function config_merge_check_do() { # offers to merge the config template of the package if it is newer than the config, e.g. after apt upgrade

	logEntry

	local template; template="$PACKAGE_TEMPLATES_DIR/$(configTemplateName)"

	if (( ! PACKAGE_MODE )) || ! isConfigTemplateNewer "$template"; then
		logExit
		return
	fi

	local oldVersion newVersion
	oldVersion="$(extractVersionFromFile "$CONFIG_ABS_FILE" "$CONFIG_VERSION_VARNAME")"
	newVersion="$(extractVersionFromFile "$template" "$CONFIG_VERSION_VARNAME")"

	local m; m="$(getMessageText $MSG_CONFIG_MERGE_PENDING "$CONFIG_ABS_FILE" "$oldVersion" "$newVersion")"
	local y; y="$(getMessageText $BUTTON_YES)"
	local n; n="$(getMessageText $BUTTON_NO)"
	local tt; tt="$(getMessageText $TITLE_CONFIRM)"

	if ! whiptail --yesno "$m" --title "$tt" --yes-button "$y" --no-button "$n" $ROWS_MSGBOX $WINDOW_COLS 2; then
		logExit
		return
	fi

	config_merge_execute "$template"	# exits on error
	parseConfig

	m="$(getMessageText $MSG_CONFIG_MERGED "$CONFIG_ABS_FILE" "$oldVersion" "$newVersion" "$CONFIG_ABS_FILE.v$oldVersion")"
	tt="$(getMessageText $TITLE_INFORMATION)"
	whiptail --msgbox "$m" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 1

	logExit

}

function config_merge_download_execute() { # downloads the config template and merges it into the config

	logEntry

	if [[ ! -f "$CONFIG_ABS_FILE" ]]; then
		logExit "No config"
		return
	fi

	local name template httpCode
	name="$(configTemplateName)"
	template="/tmp/$name"
	if ! httpCode="$(downloadFile "$(downloadURL "$name")" "$template")"; then
		unrecoverableError $MSG_DOWNLOAD_FAILED "$(downloadURL "$name")" "$httpCode"
		logExit
		return
	fi

	config_merge_execute "$template"
	rm -f "$template" &>>"$LOG_FILE"

	logExit

}

function cron_update_execute() {

	logEntry

	writeToConsole $MSG_UPDATING_CRON "$CRON_ABS_FILE"

	logItem "cron: $CONFIG_CRON_DAY $CONFIG_CRON_HOUR $CONFIG_CRON_MINUTE"

	local l; l="$(tail -n 1 < $CRON_ABS_FILE)"
	local disabled=""
	if ! isCrontabEnabled; then
		disabled="#"
	fi
	local cron_day; cron_day="$(daynum_to_config_string "$CONFIG_CRON_DAY")"
	local v; v=$(awk -v disabled=$disabled -v minute=$CONFIG_CRON_MINUTE -v hour=$CONFIG_CRON_HOUR -v day=$cron_day ' {print disabled minute, hour, $3, $4, day, $6, $7, $8}' <<< "$l")
	logItem "cron update: $v"
	local t; t=$(mktemp)
	head -n -1 "$CRON_ABS_FILE" > $t
	echo "$v" >> $t
	mv $t $CRON_ABS_FILE
	rm $t 2>/dev/null

	logExit
}

function systemd_timer_execute() {
	logEntry

	logItem "Reload systemd daemon"
	systemctl daemon-reload &>>$LOG_FILE

	local enable=""
	if isSystemdEnabled; then
		enable="enable"
		logItem "Starting $SYSTEMD_TIMER_FILE_NAME"
		systemctl start $SYSTEMD_TIMER_FILE_NAME &>>$LOG_FILE
		writeToConsole $MSG_SYSTEMD_ENABLED
	else
		enable="disable"
		logItem "Stoping $SYSTEMD_TIMER_FILE_NAME"
		systemctl stop $SYSTEMD_TIMER_FILE_NAME &>>$LOG_FILE
		writeToConsole $MSG_SYSTEMD_DISABLED
	fi

	logItem "$enable $SYSTEMD_TIMER_FILE_NAME"
	systemctl $enable $SYSTEMD_TIMER_FILE_NAME &>>$LOG_FILE

	systemctl status $SYSTEMD_TIMER_FILE_NAME &>>$LOG_FILE

	logExit
}

function systemd_update_execute() {

	logEntry

	writeToConsole $MSG_UPDATING_SYSTEMD "$SYSTEMD_TIMER_ABS_FILE"

	logItem "$(cat $SYSTEMD_TIMER_ABS_FILE)"

	logItem "systemd: $CONFIG_SYSTEMD_DAY $CONFIG_SYSTEMD_HOUR $CONFIG_SYSTEMD_MINUTE"

#	OnCalendar=Sun *-*-* 05:00:42 # on sunday
#	OnCalendar=*-*-* 05:00:42     # daily
	local l; l="$(grep "^OnCalendar" $SYSTEMD_TIMER_ABS_FILE)"

	local systemd_day; systemd_day="$(daynum_to_config_string "$CONFIG_SYSTEMD_DAY")"

	logItem "Day: -${systemd_day}-"
	if [[ -z $systemd_day ]]; then
		local v="OnCalendar=*-*-* ${CONFIG_SYSTEMD_HOUR}:${CONFIG_SYSTEMD_MINUTE}:42"
	else
		local v="OnCalendar=${systemd_day} *-*-* ${CONFIG_SYSTEMD_HOUR}:${CONFIG_SYSTEMD_MINUTE}:42"
	fi

	logItem "systemd update: $v"
	sed -i "/^OnCalendar/c$v" "$SYSTEMD_TIMER_ABS_FILE"

	logItem "$(cat $SYSTEMD_TIMER_ABS_FILE)"

	logExit
}

function cron_install_execute() {

	logEntry

	writeToConsole $MSG_INSTALLING_CRON_TEMPLATE "$CRON_ABS_FILE"
	echo "$CRON_CONTENTS" >"$CRON_ABS_FILE"
	if ! chmod 644 $CRON_ABS_FILE &>>$LOG_FILE; then
		unrecoverableError $MSG_CHMOD_FAILED "$CRON_ABS_FILE"
		logExit
		return
	fi

	CRON_INSTALLED=1

	if (( $MODE_FORCE_TIMER )); then
		systemd_uninstall_execute
	fi

	logExit

}

function systemd_install_execute() {

	logEntry

	writeToConsole $MSG_INSTALLING_SYSTEMD_TEMPLATE "$SYSTEMD_SERVICE_ABS_FILE"
	echo "$SYSTEMD_SERVICE" >"$SYSTEMD_SERVICE_ABS_FILE"
	if ! chmod 644 $SYSTEMD_SERVICE_ABS_FILE &>>$LOG_FILE; then
		unrecoverableError $MSG_CHMOD_FAILED "$SYSTEMD_SERVICE_ABS_FILE"
		logExit
		return
	fi
	writeToConsole $MSG_INSTALLING_SYSTEMD_TEMPLATE "$SYSTEMD_TIMER_ABS_FILE"
	echo "$SYSTEMD_TIMER" >"$SYSTEMD_TIMER_ABS_FILE"
	if ! chmod 644 $SYSTEMD_TIMER_ABS_FILE &>>$LOG_FILE; then
		unrecoverableError $MSG_CHMOD_FAILED "$SYSTEMD_TIMER_ABS_FILE"
		logExit
		return
	fi
	SYSTEMD_INSTALLED=1

	systemctl disable $SYSTEMD_TIMER_FILE_NAME &>>$LOG_FILE

	systemctl status $SYSTEMD_TIMER_FILE_NAME &>>$LOG_FILE

	if (( $MODE_FORCE_TIMER )); then
		cron_uninstall_execute
	fi

	logExit

}

function timer_uninstall_execute() {

	logEntry

	cron_uninstall_execute
	systemd_uninstall_execute

	logExit

}

function cron_uninstall_execute() {

	logEntry

	if [[ -e "$CRON_ABS_FILE" ]]; then
		writeToConsole $MSG_UNINSTALLING_CRON_TEMPLATE "$CRON_ABS_FILE"
		if ! rm -f "$CRON_ABS_FILE" 2>>"$LOG_FILE"; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$CRON_ABS_FILE"
			return
		fi
	fi
	CRON_INSTALLED=0
	logExit

}

function systemd_uninstall_execute() {

	logEntry

	local foundConfig
	if [[ -e "$SYSTEMD_SERVICE_ABS_FILE" ]]; then
		foundConfig=1
		writeToConsole $MSG_UNINSTALLING_SYSTEMD_TEMPLATE "$SYSTEMD_SERVICE_ABS_FILE"
		if ! rm -f "$SYSTEMD_SERVICE_ABS_FILE" 2>>"$LOG_FILE"; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$SYSTEMD_SERVICE_ABS_FILE"
			return
		fi
	fi
	if [[ -e "$SYSTEMD_TIMER_ABS_FILE" ]]; then
		foundConfig=1
		writeToConsole $MSG_UNINSTALLING_SYSTEMD_TEMPLATE "$SYSTEMD_TIMER_ABS_FILE"
		if ! rm -f "$SYSTEMD_TIMER_ABS_FILE" 2>>"$LOG_FILE"; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$SYSTEMD_TIMER_ABS_FILE"
			return
		fi
	fi

	if (( $foundConfig )); then
		if isSystemdEnabled; then
			writeToConsole $MSG_SYSTEMD_DISABLED
			logItem "Stopping $FILE_TO_INSTALL"
			systemctl stop $FILE_TO_INSTALL &>>$LOG_FILE
			logItem "Disable $FILE_TO_INSTALL"
			systemctl disable $FILE_TO_INSTALL &>>$LOG_FILE
			logItem "Relaod systemd daemon"
			systemctl daemon-reload &>>$LOG_FILE
		fi
	fi


	logExit

}

function config_uninstall_execute() {

	logEntry

	# all config files starting with raspiBackup

	local pre=${CONFIG_ABS_FILE%%.*}
	if ls $pre* &>/dev/null; then
		writeToConsole $MSG_DELETE_FILE "$pre*"
		if ! rm -f $pre* &>>"$LOG_FILE"; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$pre*"
			return
		fi
	fi
	logExit
}

function misc_uninstall_execute() {

	logEntry

	# tmp files
	if ls /tmp/$RASPIBACKUP_NAME* &>/dev/null; then
		writeToConsole $MSG_DELETE_FILE "/tmp/$RASPIBACKUP_NAME*"
		if ! rm -f /tmp/$RASPIBACKUP_NAME* &>>"$LOG_FILE"; then
			unrecoverableError $MSG_UNINSTALL_FAILED "/tmp/$RASPIBACKUP_NAME*"
			return
		fi
	fi

	# reminder status file
	if ls $VAR_LIB_DIRECTORY/* &>/dev/null; then
		writeToConsole $MSG_DELETE_FILE "$VAR_LIB_DIRECTORY/*"
		if ! rm -f $VAR_LIB_DIRECTORY/* &>>"$LOG_FILE"; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$VAR_LIB_DIRECTORY/*"
			return
		fi
		if [[ -d $VAR_LIB_DIRECTORY ]]; then
			writeToConsole $MSG_DELETE_FILE "$VAR_LIB_DIRECTORY"
			if ! rmdir $VAR_LIB_DIRECTORY &>>"$LOG_FILE"; then
				unrecoverableError $MSG_UNINSTALL_FAILED "$VAR_LIB_DIRECTORY"
				return
			fi
		fi
	fi
	logExit
}

function uninstall_script_execute() {

	logEntry

	pre=${FILE_TO_INSTALL_ABS_FILE%%.*}
	post=${FILE_TO_INSTALL_ABS_FILE##*.}

	if ls $pre.$post* &>/dev/null; then
		writeToConsole $MSG_DELETE_FILE "$pre.$post*"
		if ! rm -f $pre.$post* 2>>"$LOG_FILE"; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$pre.$post*"
			return
		fi
	fi
	if [[ -e "$FILE_TO_INSTALL_ABS_FILE" ]]; then
		writeToConsole $MSG_DELETE_FILE "$FILE_TO_INSTALL_ABS_FILE"
		if ! rm -f "$FILE_TO_INSTALL_ABS_FILE" 2>>$LOG_FILE; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$FILE_TO_INSTALL_ABS_FILE"
			return
		fi
	fi

	deleteSymLink "$FILE_TO_INSTALL_ABS_FILE"

	INSTALLATION_SUCCESSFULL=0
	logExit
}

function uninstallAdditionalFiles() { # files -u deletes in addition to apt-get purge, e.g. own extensions, as comma separated list
	local f files=()
	for f in $FILE_TO_INSTALL_ABS_PATH/${RASPIBACKUP_NAME}*.* $CONFIG_FILE_ABS_PATH/${RASPIBACKUP_NAME}*; do
		[[ -f "$f" && ! -L "$f" ]] || continue			# links of the package are deleted by apt
		[[ "$f" == "$CONFIG_ABS_FILE" || "$f" == "$CONFIG_ABS_FILE~" ]] && continue	# the configuration is mentioned anyway
		[[ "$f" == "$CONFIG_ABS_FILE".v* ]] && continue	# copies saved by the merge are deleted by apt-get purge
		files+=("$f")
	done
	local IFS=","
	sed 's/,/, /g' <<< "${files[*]}"
}

function uninstall_execute() {

	logEntry

	if [[ -e "$FILE_TO_INSTALL_ABS_PATH/$MYSELF" ]]; then
		writeToConsole $MSG_DELETE_FILE "$FILE_TO_INSTALL_ABS_PATH/$MYSELF"
		if ! rm -f "$FILE_TO_INSTALL_ABS_PATH/$MYSELF" 2>>$LOG_FILE; then
			unrecoverableError $MSG_UNINSTALL_FAILED "$FILE_TO_INSTALL_ABS_PATH/$MYSELF"
			return
		fi
		deleteSymLink "$FILE_TO_INSTALL_ABS_PATH/$MYSELF"

		rm /tmp/${RASPIBACKUP_NAME}*.* 2>>$LOG_FILE
		rm /${FILE_TO_INSTALL_ABS_PATH}/${RASPIBACKUP_NAME}*.* 2>>$LOG_FILE

		writeToConsole $MSG_UNINSTALL_FINISHED "$RASPIBACKUP_NAME"
	elif (( PACKAGE_MODE )); then # apt purge already deleted the installer
		writeToConsole $MSG_UNINSTALL_FINISHED "$RASPIBACKUP_NAME"
	else
		writeToConsole $MSG_NOT_INSTALLED "$RASPIBACKUP_NAME"
	fi

	INSTALLATION_SUCCESSFULL=0
	logExit

}

# NOTE: make sure to return just after calling this function in order to terminate when first error occurs
function unrecoverableError() { # messagenumber messageparms

	logEntry "$@"

	if (( $PROGRESSBAR_DO )); then
		logItem "Progressbar error occured $*"
		echo "$@"
		return
	fi

	clear
	calc_wt_size

	logStack
	local tt; tt="$(getMessageText $TITLE_ERROR)"
	local d; d="$(getMessageText $DESCRIPTION_ERROR)"

	local id="$1"
	shift

	logItem "Id: $id"
	logItem "Msg: $*"

	if (( $MODE_UNATTENDED )); then
		echo
		# shellcheck disable=SC2068 # split again: an error of a progressbar step is passed as one parameter
		d="$(getMessageText $id $@ )${NL}${NL}$d"
		logItem "$d"
		echo "$d"
	else
		# shellcheck disable=SC2068 # split again: an error of a progressbar step is passed as one parameter
		local m
		# shellcheck disable=SC2068 # split again: an error of a progressbar step is passed as one parameter
		m="$(getMessageText $id $@ )${NL}${NL}$d"
		logItem "$m"
		local t; t=$(center $WINDOW_COLS_WIDE "$m")
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS_WIDE 1
	fi
	logExit

	exit 1
}

function calc_wt_size() {

	# NOTE: it's tempting to redirect stderr to /dev/null, so supress error
	# output from tput. However in this case, tput detects neither stdout or
	# stderr is a tty and so only gives default 80, 24 values
	WT_HEIGHT=20
	WT_WIDTH=$(tput cols)

	if [ -z "$WT_WIDTH" ] || [ "$WT_WIDTH" -lt 60 ]; then
		WT_WIDTH=80
	fi
	if [ "$WT_WIDTH" -gt 178 ]; then
		WT_WIDTH=120
	fi

	# a window wider than the terminal is cut off and its header isn't centered
	WINDOW_COLS_WIDE=$((WINDOW_COLS * 2))
	if (( WINDOW_COLS_WIDE > WT_WIDTH - 2 )); then
		WINDOW_COLS_WIDE=$((WT_WIDTH - 2))
	fi

	#WT_HEIGHT=0
	#WT_WIDTH=0
	WT_MENU_HEIGHT=$(($WT_HEIGHT - 7))
	#WT_MENU_HEIGHT=13
}

function testIfServicesExist() { # list of services

	logEntry "$1"

	local services
	IFS=" "
	read -r -a services <<< "$1"
	local fails=""
	for s in "${services[@]}"; do
		if ! systemd-analyze verify $s.service &>/dev/null; then
			[[ -n "$fails" ]] && fails+=","
			fails+="$s"
		fi
	done
	echo "$fails"

	logExit "$fails"
}

function extractVersionFromFile() { # fileName type (VERSION|VERSION_CONFIG)
	local v; v="$(grep -E "^$2=" "$1" | cut -f 2 -d = | sed  -e 's/[[:space:]]*#.*$//g' -e 's/\"//g')"
	[[ -z "$v" ]] && v="0.0.0.0"
	echo "$v"
}

function about_do() {

	logEntry

	local version="$GIT_CODEVERSION" details=""	# not installed as package
	if (( PACKAGE_MODE )); then
		# commit the package was built from, makePackage.sh writes it into the package and its date into raspiBackup
		local commit date
		commit="$(dpkg-query -W -f '${Git-Commit}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
		date="$(grep -m 1 "^GIT_DATE=" "$FILE_TO_INSTALL_ABS_FILE" 2>>"$LOG_FILE" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8} [+-][0-9]{4}')"
		# in German time, independent of the timezone and the timezone database of the system
		[[ -n "$date" ]] && date="$(TZ='CET-1CEST,M3.5.0,M10.5.0/3' date -d "$date" '+%Y-%m-%d %H:%M:%S %Z' 2>>"$LOG_FILE")"
		version="$RASPIBACKUP_NAME $(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
		[[ -n "$commit" ]] && details="${NL}${date:+$date, }SHA ${commit:0:7}"
	fi

	local a; a="$(getMessageText $MSG_ABOUT "$version")"
	a="${a/"$version"/"$version$details"}"	# getMessageText doesn't support newlines in parameters
	local t; t=$(center $WINDOW_COLS_WIDE "$a")
	getMenuText $MENU_ABOUT tt
	whiptail --msgbox "$t" --title "${tt[1]}" $ROWS_ABOUT $WINDOW_COLS_WIDE 1
	logExit
}

function navigation_do() { # keys of the menus in the system language, English if it isn't supported (see LANG_SYSTEM)

	local CONFIG_LANGUAGE="$LANG_SYSTEM"	# getMessageText uses it, the configured language isn't known yet on the first invocation
	# the version of the package, e.g. 0.8.1~rc2, VERSION without package
	local version; version="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	local i; i="$(getMessageText $MSG_NAVIGATION_INSTALLED "${version:-$VERSION}")"
	local a; a="$(getMessageText $MSG_NAVIGATION)"
	local t; t="$(center $WINDOW_COLS_WIDE "$i")${NL}${NL}$(keyList $WINDOW_COLS_WIDE "$a")"
	local tt; tt="$(getMessageText $TITLE_NAVIGATION)"
	local rows; rows=$(( $(wc -l <<< "$t") + 7 ))	# as high as the text needs: border, blank lines and button
	(( rows > ROWS_ABOUT )) && rows=$ROWS_ABOUT	# a longer text is scrolled
	whiptail --msgbox "$t" --title "$tt" $rows $WINDOW_COLS_WIDE 1
}

function do_finish() {

	logEntry

	(( RASPIBACKUP_INSTALL_DEBUG )) && exit 0

	if (( ! MODE_SILENT )); then

		if isRaspiBackupInstalled ; then
			if ! isStartStopDefined; then
				local m; m="$(getMessageText $MSG_QUESTION_IGNORE_MISSING_STARTSTOP)"
				local y; y="$(getMessageText $BUTTON_YES)"
				local n; n="$(getMessageText $BUTTON_NO)"
				local t; t=$(center $WINDOW_COLS "$m")
				local tt; tt="$(getMessageText $TITLE_WARNING)"
				if ! whiptail --yesno "$t" --title "$tt" --yes-button "$y" --no-button "$n" --defaultno $ROWS_MSGBOX $WINDOW_COLS 1 3>&1 1>&2 2>&3; then
					return
				fi
			fi

			if (( $INSTALLATION_SUCCESSFULL )); then
				first_steps
			fi

			#help
		fi

		reset
		stty sane
	fi
	logExit

	exit 0
}

function help() {
	local a; a="$(getMessageText $MSG_HELP)"
	local t; t=$(center $WINDOW_COLS_WIDE "$a")
	local tt; tt="$(getMessageText $TITLE_HELP)"
	whiptail --msgbox "$t" --title "$tt" $ROWS_ABOUT $WINDOW_COLS_WIDE 1
}

function trapWithArg() { # function trap1 trap2 ... trapn
	local func="$1"
	shift
	for sig; do
		# shellcheck disable=SC2064 # function and signal are expanded now on purpose
		trap "$func $sig" "$sig"
	done
}

function cleanup() {

	local rc=$?	# has to be the first command, otherwise the exit code is lost

	logEntry

	trap '' SIGINT SIGTERM EXIT

	[[ -n "$PACKAGE_MENU_FILE" ]] && rm -f "$PACKAGE_MENU_FILE"

	local signal="$1"

	logItem "Signal: $signal"
	logItem "rc: $rc"


	if (($INSTALLATION_STARTED)); then
		if ((!$INSTALLATION_SUCCESSFULL)); then
			writeToConsole $MSG_CLEANUP
			(($CONFIG_INSTALLED)) && rm $CONFIG_ABS_FILE &>>"$LOG_FILE" || true
			(($SCRIPT_INSTALLED)) && rm $FILE_TO_INSTALL_ABS_FILE &>>"$LOG_FILE" || true
			(($CRON_INSTALLED)) && rm $CRON_ABS_FILE &>>"$LOG_FILE" || true
			if (($SYSTEMD_INSTALLED)); then
				rm $SYSTEMD_SERVICE_ABS_FILE &>>"$LOG_FILE" || true
				rm $SYSTEMD_TIMER_ABS_FILE &>>"$LOG_FILE" || true
			fi
		fi
	fi

	masqueradeSensitiveInfoInLog # and masquerade sensitive details in log file

	if [[ "$signal" != "EXIT" ]]; then
		writeToConsole $MSG_INSTALLATION_FAILED "$RASPIBACKUP_NAME" "$LOG_FILE"
		logExit
		rc=127
	fi

	chown "$CALLING_USER:$CALLING_USER" "$LOG_FILE" &>> $LOG_FILE

	exit $rc
}

function config_menu() {

	logEntry

	if ! isConfigInstalled; then
		local t; t=$(center $WINDOW_COLS "No $RASPIBACKUP_NAME configuration found.")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return
	fi

	CONFIG_UPDATED=0
	TIMER_UPDATED=0

	if isConfigInstalled; then
		parseConfig
	fi

	if isCrontabConfigInstalled; then
		local l; l="$(tail -n 1 < $CRON_ABS_FILE)"
		logItem "last line: $l"
		local v; v=$(awk ' {print $1, $2, $5}' <<< "$l")
		logItem "parsed $v"
		CONFIG_CRON_MINUTE="$(cut -f 1 -d ' ' <<< $v)"
		[[ ${CONFIG_CRON_MINUTE:0:1} == "#" ]] && CONFIG_CRON_MINUTE="${CONFIG_CRON_MINUTE:1}"
		CONFIG_CRON_HOUR="$(cut -f 2 -d ' ' <<< $v)"
		local day; day=$(cut -f 3 -d ' ' <<< $v)
		CONFIG_CRON_DAY=$(daynum_from_config_string "$day")
		logItem "parsed hour: $CONFIG_CRON_HOUR"
		logItem "parsed minute: $CONFIG_CRON_MINUTE"
		logItem "parsed day: $CONFIG_CRON_DAY"
	elif isSystemdConfigInstalled; then
		#	OnCalendar=Sun *-*-* 05:00:00
		#	OnCalendar=*-*-* 05:00:00
		local l; l="$(grep "^OnCalendar" $SYSTEMD_TIMER_ABS_FILE | cut -f 2 -d "=")"
		logItem "extracted line $l"

		local token
		set -o noglob # *-*-* looks up files in local directory otherwise :-(
		read -r -a token <<< "$l"
		set +o noglob

		logItem "Token1: ${token[0]}"
		logItem "Token2: ${token[1]}"
		logItem "Token3: ${token[2]}"

		if (( ${#token[@]} == 3 )); then
			local day="${token[0]}"
			local time="${token[2]}"
		else
			local day=""
			local time="${token[1]}"
		fi

		logItem "day: $day"
		logItem "time: $time"

		CONFIG_SYSTEMD_DAY="$(daynum_from_config_string "$day")"
		CONFIG_SYSTEMD_HOUR="$(cut -f 1 -d ':' <<< $time)" # 05
		CONFIG_SYSTEMD_MINUTE="$(cut -f 2 -d ':' <<< $time)" # 00
		logItem "parsed hour: $CONFIG_SYSTEMD_HOUR"
		logItem "parsed minute: $CONFIG_SYSTEMD_MINUTE"
		logItem "parsed day: $CONFIG_SYSTEMD_DAY"
	fi

	while :; do

		local b1; b1="$(getMessageText $BUTTON_BACK)"
		local sel1; sel1="$(getMessageText $BUTTON_SELECT)"
		local y; y="$(getMessageText $BUTTON_YES)"
		local n; n="$(getMessageText $BUTTON_NO)"

		getMenuText $MENU_LANGUAGE m1
		getMenuText $MENU_CONFIG_BACKUPPATH m2
		getMenuText $MENU_CONFIG_BACKUPS m3
		getMenuText $MENU_CONFIG_TYPE m4
		getMenuText $MENU_CONFIG_MODE m5
		getMenuText $MENU_CONFIG_SERVICES m6
		getMenuText $MENU_CONFIG_MESSAGE m7
		getMenuText $MENU_CONFIG_EMAIL m8
		getMenuText $MENU_CONFIG_REGULAR m9

		local p="${m1[0]}"
		m1[0]="C${p:1}"

		local s1="${m1[0]}"
		local s2="${m2[0]}"
		# shellcheck disable=SC2154 # set by getMenuText
		local s3="${m3[0]}"
		# shellcheck disable=SC2154 # set by getMenuText
		local s4="${m4[0]}"
		# shellcheck disable=SC2154 # set by getMenuText
		local s5="${m5[0]}"
		# shellcheck disable=SC2154 # set by getMenuText
		local s6="${m6[0]}"
		# shellcheck disable=SC2154 # set by getMenuText
		local s7="${m7[0]}"
		# shellcheck disable=SC2154 # set by getMenuText
		local s8="${m8[0]}"
		# shellcheck disable=SC2154 # set by getMenuText
		local s9="${m9[0]}"

		local mx=( 	\
			"${m1[@]}" \
			"${m2[@]}" \
			"${m3[@]}" \
			"${m4[@]}" \
			"${m5[@]}" \
			"${m6[@]}" \
			"${m7[@]}" \
			"${m8[@]}" \
			"${m9[@]}" \
			)

		if [[ $CONFIG_BACKUPTYPE != "dd" ]]; then
			getMenuText $MENU_CONFIG_CLONE mcc
			# shellcheck disable=SC2154 # set by getMenuText
			local scc="${mcc[0]}"
			mx+=("${mcc[@]}")
		else
			local scc=""
		fi

		if [[ $CONFIG_BACKUPTYPE == "dd" || $CONFIG_BACKUPTYPE == "tar" ]]; then
			getMenuText $MENU_CONFIG_ZIP mcp
			# shellcheck disable=SC2154 # set by getMenuText
			local scp="${mcp[0]}"
			mx+=("${mcp[@]}")
		else
			local scp=""
		fi

		getMenuText $MENU_CONFIGURE tt

		FUN=$(whiptail --title "${tt[1]}" --menu "" $WT_HEIGHT $WT_WIDTH $WT_MENU_HEIGHT --cancel-button "$b1" --ok-button "$sel1" \
			"${mx[@]}" \
			3>&1 1>&2 2>&3)
		RET=$?
		if [ $RET -eq 1 ]; then
			if (($CONFIG_UPDATED)); then
				if (( ! MODE_SILENT )); then
					local m; m="$(getMessageText $MSG_QUESTION_UPDATE_CONFIG)"
					local t; t=$(center $WINDOW_COLS "$m")
					local ttm; ttm="$(getMessageText $TITLE_CONFIRM)"
					if whiptail --yesno "$t" --title "$ttm" --yes-button "$y" --no-button "$n" --defaultno $ROWS_MSGBOX $WINDOW_COLS 1 3>&1 1>&2 2>&3; then
						config_update_do
					fi
				else
					config_update_do
				fi
			fi
			if (($TIMER_UPDATED)); then
				if (( ! MODE_SILENT )); then
					local m
					if isCrontabConfigInstalled; then
						m="$(getMessageText $MSG_QUESTION_UPDATE_CRON)"
					else
						m="$(getMessageText $MSG_QUESTION_UPDATE_SYSTEMD)"
					fi
					local t; t=$(center $WINDOW_COLS "$m")
					local ttm; ttm="$(getMessageText $TITLE_CONFIRM)"
					if whiptail --yesno "$t" --title "$ttm" --yes-button "$y" --no-button "$n" --defaultno $ROWS_MSGBOX $WINDOW_COLS 1 3>&1 1>&2 2>&3; then
						timer_update_do
					fi
				else
					timer_update_do
				fi
			fi
			logExit
			return 0
		elif [ $RET -eq 0 ]; then
			logItem "$FUN"
			case "$FUN" in
				"$s1") config_language_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s2") config_backuppath_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s3") config_keep_selection_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s4") config_backuptype_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s5") config_backupmode_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s6") config_services_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s7") config_message_detail_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s8") config_email_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				"$s9") config_timer_menu; TIMER_UPDATED=$? ;;
				"$scc") config_clone_menu; CONFIG_UPDATED=$? ;;
				"$scp") config_compress_do; CONFIG_UPDATED=$(( CONFIG_UPDATED|$? )) ;;
				\ *) : ;;
				*) whiptail --msgbox "Programm error: unrecognized option $FUN" $ROWS_MENU $WINDOW_COLS 1 ;;
			esac || whiptail --msgbox "There was an error running option $FUN" $ROWS_MENU $WINDOW_COLS 1
		fi
	done
	logExit

}
function config_keep_selection_do() {

	logEntry "$CONFIG_SMART_RECYCLE"

	local smart_mode=off
	local keep_mode=off
	local old="$CONFIG_SMART_RECYCLE"
	local rc

	case "$CONFIG_SMART_RECYCLE" in
		0) keep_mode=on ;;
		1) smart_mode=on ;;
		*) whiptail --msgbox "Programm error, unrecognized smart mode $CONFIG_SMART_RECYCLE" $ROWS_MENU $WINDOW_COLS 2
			logExit
			return 1
			;;
	esac

	getMenuText $MENU_CONFIG_MODE_KEEP m1
	getMenuText $MENU_CONFIG_MODE_SMART m2
	local s1="${m1[0]}"
	local s2="${m2[0]}"

	getMenuText $MENU_CONFIG_BACKUPS tt
	local o1; o1="$(getMessageText $BUTTON_OK)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local d; d="$(getMessageText $DESCRIPTION_SMARTMODE)"

	local updated=0

	ANSWER=$(whiptail --notags --radiolist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $ROWS_MENU $WINDOW_COLS 2 \
		"${m1[@]}" $keep_mode \
		"${m2[@]}" $smart_mode \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		case "$ANSWER" in
		"$s1")	logItem "$s1"
				config_keep_do 0
				updated=$?
				;;
		"$s2")	logItem "$s2"
				config_keep_do 1
				updated=$?
				;;
		*) whiptail --msgbox "Programm error, unrecognized smart mode $ANSWER" $ROWS_MENU $WINDOW_COLS 2
			logExit 1
			return 1
			;;
		esac
	fi

	[[ "$old" == "$CONFIG_SMART_RECYCLE" ]] && (( $updated == 0 ))
	rc=$?
	logExit $rc
	return $rc
}

function config_keep_do() { # smartRecycle

	logEntry $1

	local isSmartRecycle=$1
	local current

	while :; do

		local error=0

		if (( $isSmartRecycle )); then
			current="$CONFIG_SMART_RECYCLE_OPTIONS"
		else
			current="$CONFIG_KEEPBACKUPS"
		fi

		getMenuText $MENU_CONFIG_BACKUPS tt
		local c1; c1="$(getMessageText $BUTTON_CANCEL)"
		local o1; o1="$(getMessageText $BUTTON_OK)"

		local d
		if (( $isSmartRecycle )); then
			d="$(getMessageText $DESCRIPTION_SMART)"
		else
			d="$(getMessageText $DESCRIPTION_KEEP)"
		fi

		ANSWER=$(whiptail --inputbox "$d" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS "$current" --ok-button "$o1" --cancel-button "$c1" 3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"

			IFS=$DEFAULT_IFS
			local srNumbers
			read -r -a srNumbers <<< "$ANSWER"
			local srNumberCount=${#srNumbers[@]}
			local n

			if (( $srNumberCount == 4 || $srNumberCount == 1 )); then
				for n in "${srNumbers[@]}"; do
					if [[ ! "$n" =~ ^[0-9]+$ ]]; then
						local m
						if (( $isSmartRecycle )); then
							m="$(getMessageText $MSG_INVALID_SMART "$n")"
						else
							m="$(getMessageText $MSG_INVALID_KEEP "$n")"
						fi
						local t; t=$(center $WINDOW_COLS "$m")
						local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
						whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
						error=1
						break
					fi
				done
			else
				local m
				if (( $isSmartRecycle )); then
					m="$(getMessageText $MSG_INVALID_SMART_NUMBER_COUNT)"
				else
					m="$(getMessageText $MSG_INVALID_KEEP_NUMBER_COUNT)"
				fi
				local t; t=$(center $WINDOW_COLS "$m")
				local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
				whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
				error=1
			fi

			if (( ! $error )); then
				if (( $isSmartRecycle )); then # smart recycle
					local old="$CONFIG_SMART_RECYCLE_OPTIONS"
					CONFIG_SMART_RECYCLE_OPTIONS="$ANSWER"
					CONFIG_SMART_RECYCLE_DRYRUN="0"
					CONFIG_SMART_RECYCLE="1"
					isSmartRecycle=1
				else	# normal keep
					local old="$CONFIG_KEEPBACKUPS"
					CONFIG_KEEPBACKUPS="$ANSWER"
					CONFIG_SMART_RECYCLE_OPTIONS="$DEFAULT_CONFIG_SMART_RECYCLE_OPTIONS"
					CONFIG_SMART_RECYCLE_DRYRUN="$DEFAULT_CONFIG_SMART_RECYCLE_DRYRUN"
					CONFIG_SMART_RECYCLE="$DEFAULT_CONFIG_SMART_RECYCLE"
					isSmartRecycle=0
				fi
				break
			fi
		else
			logExit "aborted"
			return 0
		fi
	done

	logItem "isSmartRecycle: $isSmartRecycle"
	logItem "CONFIG_KEEPBACKUPS: $CONFIG_KEEPBACKUPS"
	logItem "CONFIG_SMART_RECYCLE_OPTIONS: $CONFIG_SMART_RECYCLE_OPTIONS"
	logItem "CONFIG_SMART_RECYCLE: $CONFIG_SMART_RECYCLE"
	logItem "CONFIG_SMART_RECYCLE_DRYRUN: $CONFIG_SMART_RECYCLE_DRYRUN"

	( (( ! $isSmartRecycle )) && [[ "$old" == "$CONFIG_KEEPBACKUPS" ]] ) || ( (( $isSmartRecycle )) && [[ "$old" == "$CONFIG_SMART_RECYCLE_OPTIONS" ]] )
	local rc=$?
	if (( $isSmartRecycle )); then
		logExit "$rc - $CONFIG_SMART_RECYCLE"
	else
		logExit "$rc - $CONFIG_KEEPBACKUPS"
	fi

	return $rc

}

function config_backuppath_do() {

	logEntry

	local current="$CONFIG_BACKUPPATH"
	local old="$current"

	while :; do

		getMenuText $MENU_CONFIG_BACKUPPATH tt
		local c1; c1="$(getMessageText $BUTTON_CANCEL)"
		local o1; o1="$(getMessageText $BUTTON_OK)"
		local d; d="$(getMessageText $DESCRIPTION_BACKUPPATH)"

		ANSWER=$(whiptail --inputbox "$d" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS "$current" --ok-button "$o1" --cancel-button "$c1" 3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			current="$ANSWER"
			if [[ -z "$ANSWER" || ! -d "$ANSWER" ]]; then
				local m; m="$(getMessageText $MSG_INVALID_BACKUPPATH "$ANSWER")"
				local t; t=$(center $WINDOW_COLS "$m")
				local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
				whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
			elif ! isPathMounted "$ANSWER"; then
				local m; m="$(getMessageText $MSG_LOCAL_BACKUPPATH "$ANSWER")"
				local t; t=$(center $WINDOW_COLS "$m")
				local ttm; ttm="$(getMessageText $TITLE_WARNING)"
				whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
				CONFIG_BACKUPPATH="$ANSWER"
				break				
			else
				CONFIG_BACKUPPATH="$ANSWER"
				break
			fi
		else
			break
		fi
	done

	[[ "$old" == "$CONFIG_BACKUPPATH" ]]
	local rc=$?
	logExit "$rc -$CONFIG_BACKUPPATH"
	return $rc

}

function config_time_do() {

	logEntry
	local rc

	if (( $USE_SYSTEMD )); then
		config_systemdtime_do
	else
		config_crontime_do
	fi
	rc=$?

	logExit $rc
	return $rc

}

function config_crontime_do() {

	local old; old=$(printf "%02d:%02d" "$((10#$CONFIG_CRON_HOUR))" "$((10#$CONFIG_CRON_MINUTE))" )
	current="$old"

	logEntry "$old"

	local b1; b1="$(getMessageText $SELECT_TIME)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local o1; o1="$(getMessageText $BUTTON_OK)"
	getMenuText $MENU_CONFIG_TIME tt

	while :; do
		ANSWER=$(whiptail --inputbox "$b1" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS --ok-button "$o1" --cancel-button "$c1" "$current" $ROWS_MENU $WINDOW_COLS 2 3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			current="$ANSWER"
			if [[ ! "$ANSWER" =~ ^[0-9]{1,2}:[0-9]{1,2}$ ]]; then
				local m; m="$(getMessageText $MSG_INVALID_TIME "$ANSWER")"
				local t; t=$(center $WINDOW_COLS "$m")
				local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
				whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
			else
				CONFIG_CRON_HOUR=$(cut -f1 -d: <<< "$ANSWER")
				CONFIG_CRON_MINUTE=$(cut -f2 -d: <<< "$ANSWER")
				if (( 10#$CONFIG_CRON_HOUR > 23 || 10#$CONFIG_CRON_MINUTE > 59 )); then
					local m; m="$(getMessageText $MSG_INVALID_TIME "$ANSWER")"
					local t; t=$(center $WINDOW_COLS "$m")
					local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
					whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
				else
					logItem "hour: $CONFIG_CRON_HOUR minute: $CONFIG_CRON_MINUTE"
					break
				fi
			fi
		else
			break
		fi
	done

	[[ "$old" == "$CONFIG_CRON_HOUR:$CONFIG_CRON_MINUTE" ]]
	local rc=$?
	logExit "$rc - $CONFIG_CRON_HOUR:$CONFIG_CRON_MINUTE"
	return $rc

}

function config_systemdtime_do() {

	local old; old=$(printf "%02d:%02d" "$((10#$CONFIG_SYSTEMD_HOUR))" "$((10#$CONFIG_SYSTEMD_MINUTE))")
	current="$old"
	logEntry "$old"

	local b1; b1="$(getMessageText $SELECT_TIME)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local o1; o1="$(getMessageText $BUTTON_OK)"
	getMenuText $MENU_CONFIG_TIME tt

	while :; do
		ANSWER=$(whiptail --inputbox "$b1" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS --ok-button "$o1" --cancel-button "$c1" "$current" $ROWS_MENU $WINDOW_COLS 2 3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			current="$ANSWER"
			if [[ ! "$ANSWER" =~ ^[0-9]{1,2}:[0-9]{1,2}$ ]]; then
				local m; m="$(getMessageText $MSG_INVALID_TIME "$ANSWER")"
				local t; t=$(center $WINDOW_COLS "$m")
				local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
				whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
			else
				CONFIG_SYSTEMD_HOUR=$(cut -f1 -d: <<< "$ANSWER")
				CONFIG_SYSTEMD_MINUTE=$(cut -f2 -d: <<< "$ANSWER")
				if (( 10#$CONFIG_SYSTEMD_HOUR > 23 || 10#$CONFIG_SYSTEMD_MINUTE > 59 )); then
					local m; m="$(getMessageText $MSG_INVALID_TIME "$ANSWER")"
					local t; t=$(center $WINDOW_COLS "$m")
					local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
					whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
				else
					logItem "hour: $CONFIG_SYSTEMD_HOUR minute: $CONFIG_SYSTEMD_MINUTE"
					break
				fi
			fi
		else
			break
		fi
	done

	[[ "$old" == "$CONFIG_SYSTEMD_HOUR:$CONFIG_SYSTEMD_MINUTE" ]]
	local rc=$?
	logExit "$rc - $CONFIG_SYSTEMD_HOUR:$CONFIG_SYSTEMD_MINUTE"
	return $rc

}

function config_email_do() {

	getMenuText $MENU_CONFIG_EMAIL tt
	c1="$(getMessageText $BUTTON_CANCEL)"
	o1="$(getMessageText $BUTTON_OK)"

	local current="$CONFIG_EMAIL"
	local oldeMail="$current"

	local d; d="$(getMessageText $DESCRIPTION_EMAIL)"

	while :; do
		ANSWER=$(whiptail --inputbox "$d" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS "$current" --ok-button "$o1" --cancel-button "$c1" 3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			current="$ANSWER"
			if [[ -n "$current" ]]; then
				if ! [[ "$current" =~ ^[a-zA-Z0-9_.+-]+\@[a-zA-Z0-9-]+\.[a-zA-Z0-9.-]+$ ]]; then
					local m; m="$(getMessageText $MSG_INVALID_EMAIL "$current")"
					local t; t=$(center $WINDOW_COLS "$m")
					local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
					whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
				else
					CONFIG_EMAIL="$ANSWER"
					break
				fi
			else
				CONFIG_EMAIL="$ANSWER"
				break
			fi
		else
			logExit
			return 0
		fi
	done

	logItem "eMail: $CONFIG_EMAIL"

	if [[ -z $CONFIG_EMAIL ]]; then
		[[ "$oldeMail" == "$CONFIG_EMAIL" ]]
		local rc=$?
		logExit "$rc"
		return $rc
	fi

	local mail_=off
	local ssmtp_=off
	local msmtp_=off
	local old="$CONFIG_MAIL_PROGRAM"

	logEntry "$old"

	getMenuText $MENU_CONFIG_MAIL_MAIL m1
	getMenuText $MENU_CONFIG_MAIL_SSMTP m2
	getMenuText $MENU_CONFIG_MAIL_MSMTP m3
	local s1="${m1[0]}"
	local s2="${m2[0]}"
	local s3="${m3[0]}"

	local o1; o1="$(getMessageText $BUTTON_OK)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"

	case "$CONFIG_MAIL_PROGRAM" in
		mail) mail_=on ;;
		ssmtp) ssmtp_=on ;;
		msmtp) msmtp_=on ;;
	esac

	local d; d="$(getMessageText $DESCRIPTION_MAIL_PROGRAM)"

	ANSWER=$(whiptail --radiolist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $WT_HEIGHT $WT_WIDTH 3 \
		"${m1[@]}" "$mail_" \
		"${m2[@]}" "$ssmtp_" \
		"${m3[@]}" "$msmtp_" \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		case "$ANSWER" in
			"$s3") CONFIG_MAIL_PROGRAM="msmtp" ;;
			"$s2") CONFIG_MAIL_PROGRAM="ssmtp" ;;
			"$s1") CONFIG_MAIL_PROGRAM="mail" ;;
			*) whiptail --msgbox "Programm error, unrecognized backup type" $ROWS_MENU $WINDOW_COLS 2
				logExit
				return 1 ;;
		esac
	fi

	[[ "$old" == "$CONFIG_MAIL_PROGRAM" ]] && [[ "$oldeMail" == "$CONFIG_EMAIL" ]]

	local rc=$?
	logExit "$rc - $old:$CONFIG_MAIL_PROGRAM $oldeMail:$CONFIG_EMAIL"

	return $rc
}

function config_backuptype_do() {

	local dd_=off
	local tar_=off
	local rsync_=off
	local old="$CONFIG_BACKUPTYPE"

	logEntry "$old"

	getMenuText $MENU_CONFIG_TYPE_RSYNC m1
	getMenuText $MENU_CONFIG_TYPE_TAR m2
	getMenuText $MENU_CONFIG_TYPE_DD m3

	local s1="${m1[0]}"
	local s2="${m2[0]}"
	local s3="${m3[0]}"

	local o1; o1="$(getMessageText $BUTTON_OK)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"

	case "$CONFIG_BACKUPTYPE" in
		dd) dd_=on ;;
		tar) tar_=on ;;
		rsync) rsync_=on ;;
	esac

	getMenuText $MENU_CONFIG_TYPE tt

	logItem "$b1"
	logItem "$t"

	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local o1; o1="$(getMessageText $BUTTON_OK)"
	local d; d="$(getMessageText $DESCRIPTION_BACKUPTYPE)"

	ANSWER=$(whiptail --notags --radiolist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $WT_HEIGHT $WT_WIDTH 3 \
		"${m1[@]}" "$rsync_" \
		"${m2[@]}" "$tar_" \
		"${m3[@]}" "$dd_" \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		case "$ANSWER" in
			"$s3") CONFIG_BACKUPTYPE="dd"
				 CONFIG_TAR_COMPRESSION_TOOL=""
  			     CONFIG_ZIP_BACKUP=0
				 ;;
			"$s2") CONFIG_BACKUPTYPE="tar"
  			     CONFIG_ZIP_BACKUP=0
				 CONFIG_TAR_COMPRESSION_TOOL=""
				 ;;
			"$s1") CONFIG_BACKUPTYPE="rsync"
				 CONFIG_ZIP_BACKUP=0
				 CONFIG_TAR_COMPRESSION_TOOL=""
				 ;;
			"") : ;;
			*) whiptail --msgbox "Programm error, unrecognized backup type" $ROWS_MENU $WINDOW_COLS 2
				logExit
				return 1 ;;
		esac
	fi

	[[ "$old" == "$CONFIG_BACKUPTYPE" ]]
	local rc=$?
	logExit "$rc - $CONFIG_BACKUPTYPE"
	return $rc
}

function config_tar_compressiontool_do() {

	logEntry "$old"

	local bzip2_=off
	local gzip_=off
	local lzip_=off
	local lzma_=off
	local lzop_=off
	local xz_=off
	local lz4_=off
	local zstd_=off

	local old="$CONFIG_TAR_COMPRESSION_TOOL"

	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_ZSTD m1
	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_GZIP m2
	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_BZIP2 m3
	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_LZIP m4
	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_LZMA m5
	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_LZOP m6
	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_LZ4 m7
	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL_XZ m8
	
	local s1="${m1[0]}"
	local s2="${m2[0]}"
	local s3="${m3[0]}"
	local s4="${m4[0]}"
	local s5="${m5[0]}"
	local s6="${m6[0]}"
	local s7="${m7[0]}"
	local s8="${m8[0]}"

	local o1; o1="$(getMessageText $BUTTON_OK)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"

	case "$CONFIG_TAR_COMPRESSION_TOOL" in
		zstd) zstd_=on ;;
		gzip) gzip_=on ;;
		bzip2) bzip2_=on ;;
		lzip) lzip_=on ;;
		lzma) lzma_=on ;;
		lzop) lzop_=on ;;
		lz4) lz4_=on ;;
		xz) xz_=on ;;
		*) if (( CONFIG_ZIP_BACKUP )); then
		      gzip_=on
		   else
			  zstd_=on
		   fi
		   ;;
	esac

	getMenuText $MENU_CONFIG_TAR_COMPRESSION_TOOL tt

	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local o1; o1="$(getMessageText $BUTTON_OK)"
	local d; d="$(getMessageText $DESCRIPTION_TAR_COMPRESSION_TOOL)"

	ANSWER=$(whiptail --notags --radiolist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $WT_HEIGHT $WT_WIDTH 7 \
		"${m1[@]}" "$zstd_" \
		"${m2[@]}" "$gzip_" \
		"${m3[@]}" "$bzip2_" \
		"${m4[@]}" "$lzip_" \
		"${m5[@]}" "$lzma_" \
		"${m6[@]}" "$lzop_" \
		"${m7[@]}" "$lz4_" \
		"${m8[@]}" "$xz_" \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		case "$ANSWER" in
			"$s1") CONFIG_TAR_COMPRESSION_TOOL="zstd" ;;
			"$s2") CONFIG_TAR_COMPRESSION_TOOL="gzip" ;;
			"$s3") CONFIG_TAR_COMPRESSION_TOOL="bzip2" ;;
			"$s4") CONFIG_TAR_COMPRESSION_TOOL="lzip" ;;
			"$s5") CONFIG_TAR_COMPRESSION_TOOL="lzma" ;;
			"$s6") CONFIG_TAR_COMPRESSION_TOOL="lzop" ;;
			"$s7") CONFIG_TAR_COMPRESSION_TOOL="lz4" ;;
			"$s8") CONFIG_TAR_COMPRESSION_TOOL="xz" ;;
			"") : ;;
			*) whiptail --msgbox "Programm error, unrecognized backup type" $ROWS_MENU $WINDOW_COLS 2
				logExit
				return 1 ;;
		esac
	fi

	[[ "$old" == "$CONFIG_TAR_COMPRESSION_TOOL" ]]
	local rc=$?
	logExit "$rc - $CONFIG_TAR_COMPRESSION_TOOL"
	return $rc
}

function config_services_do() {

	local current="$CONFIG_STOPSERVICES"
	local old="$current"

	logEntry "$current"

	wtv=$(whiptail -v | cut -d " " -f 3)

	local as
	IFS=" "
	read -r -a as <<< "$(getActiveServices)"										# sorted alphabetically
	local state

	logItem "Active services: ${as[*]}"

	getMenuText $MENU_CONFIG_SERVICES tt

	logItem "INCLUDE_SERVICES_REGEX: ${INCLUDE_SERVICES_REGEX[*]}"
	local ci=() 					# list of included servcices
	local cu=()						# unselected services
	local css
	read -r -a css <<< "${CONFIG_STOPSERVICES[*]}"						# already configured services
	local srvc
	for srvc in "${as[@]}"; do
		if grep -q -i "$INCLUDE_SERVICES_REGEX" <<< "$srvc"; then			# service should be included
			ci+=( "$srvc" )
		elif containsElement "$srvc" "${css[@]}"; then
			ci+=( "$srvc" )																# service was already configured to be included
		else
			cu+=( "$srvc" )																# service was not included
		fi
	done


	ci+=( "${cu[@]}" )														# append unselected sevices (already sorted)

	# now build whiptail list, selected services first followed by unselected services

	local c=()
	for s in "${ci[@]}"; do
		if containsElement "$s" "${cu[@]}"; then
			if [[ "$wtv" < "0.52.19" ]]; then	# workaround for whiptail issue in 0.52.19
				c+=("$s" "" "off")
			else
				c+=("$s" "$s" "off")
			fi
		else
			if [[ "$wtv" < "0.52.19" ]]; then	# workaround for whiptail issue in 0.52.19
				c+=("$s" "" "on")
			else
				c+=("$s" "$s" "on")
			fi
		fi
	done

	local d; d="$(getMessageText $DESCRIPTION_STARTSTOP_SERVICES)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local o1; o1="$(getMessageText $BUTTON_OK)"

	ANSWER=$(whiptail --notags --checklist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $WT_HEIGHT $(($WT_WIDTH/2)) 7 \
		"${c[@]}" \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		local current=${ANSWER//\"}
		CONFIG_STOPSERVICES="$current"
		if [[ -n $CONFIG_STOPSERVICES ]]; then
			config_service_sequence_do
			[ $? -ne 0 ] && CONFIG_STOPSERVICES="$old"
		else
			CONFIG_STOPSERVICES="$IGNORE_START_STOP_CHAR"
		fi
	fi

	logExit "$CONFIG_STOPSERVICES"

	[[ "$old" == "$CONFIG_STOPSERVICES" ]]
	return
}

function config_service_sequence_do() {

	local current="$CONFIG_STOPSERVICES"

	logEntry "$current"

	while :; do

		local src
		IFS=" "
		read -r -a src <<< "$current"
		local tgt=()
		local aborted=0

		while :; do

			local sl=()

			for s in "${src[@]}"; do
				if [[ "$wtv" < "0.52.19" ]]; then	# workaround for whiptail issue in 0.52.19
					sl+=("$s" "" "")
				else
					sl+=("$s" "$s" "$s")
				fi
			done

			local d; d="$(getMessageText $DESCRIPTION_STARTSTOP_SEQUENCE)"
			local tt; tt="$(getMessageText $TITLE_INFORMATION)"
			local c1; c1="$(getMessageText $BUTTON_CANCEL)"
			local o1; o1="$(getMessageText $BUTTON_OK)"

			ANSWER=$(whiptail --notags --radiolist "$d" --title "$tt" --ok-button "$o1" --cancel-button "$c1" $WT_HEIGHT $(($WT_WIDTH/2)) 5 \
				"${sl[@]}" \
				3>&1 1>&2 2>&3)
			if [ $? -eq 0 ]; then
				logItem "Answer: $ANSWER"
				local a="${ANSWER//\"}"
				tgt+=( "$a" )
				logItem "1=== > ${src[*]}"
				local newSrc=()
				local value
				for value in "${src[@]}"; do
					[[ "$value" != "$a" ]] && newSrc+=("$value")
				done
				src=("${newSrc[@]}")
				unset newSrc
				logItem "2=== > ${src[*]}"
				(( ${#src[@]} <= 0 )) && break
			else
				aborted=1
				break
			fi
		done

		if (( $aborted )); then
			logExit "aborted"
			return 1
		fi

		local pline sline t
		sel="${tgt[*]}"
		getStartStopCommands "$sel" "pline" "sline"
		pline=$(sed 's/\&/\\\&/g' <<< "$pline")
		sline=$(sed 's/\&/\\\&/g' <<< "$sline")

		logItem "Commands: $pline"

		local tl=()
		local i=1
		for t in "${tgt[@]}"; do
			if [[ "$wtv" < "0.52.19" ]]; then	# workaround for whiptail issue in 0.52.19
				tl+=("$i: $t" "" on)
			else
				tl+=("$i: $t" "$i: $t" on)
			fi
			(( i++ ))
		done

		local m; m="$(getMessageText $MSG_SEQUENCE_OK)"
		local t; t=$(center $(( WT_WIDTH / 2 )) "$m")
		local y; y="$(getMessageText $BUTTON_YES)"
		local n; n="$(getMessageText $BUTTON_NO)"
		local tt; tt="$(getMessageText $TITLE_CONFIRM)"

		ANSWER=$(whiptail --notags --checklist "$t" --title "$tt" --ok-button "$o1" --cancel-button "$c1" $WT_HEIGHT $(($WT_WIDTH/2)) 7 \
			"${tl[@]}" \
			3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			CONFIG_STOPSERVICES="${tgt[*]}"
			break
		fi

	done

	logExit "$CONFIG_STOPSERVICES"
}

function config_partitions_do() {

	local old="$CONFIG_PARTITIONS_TO_BACKUP"

	logEntry "$old"

	IFS="$DEFAULT_IFS"

	wtv=$(whiptail -v | cut -d " " -f 3)

	local rootPartition; rootPartition=$(findmnt / -o source -n | sed -E 's/p?[0-9]+$//') # /dev/sda or /dev/mmcblk0
	logItem "Rootpartition: $rootPartition"

	local done=0

	while ((! $done)); do

		local current="$CONFIG_PARTITIONS_TO_BACKUP"

		logItem "Current: $current"
		local c
		read -r -a c <<< "$current"

#	1 256M c W95
#	2 14.3G 83 Linux
#	5 265G 83 Linux

		local ps=()
		local line
		while IFS= read -r line; do
			ps+=("$line")
		done <<< "$(getPartitionNumbers $rootPartition)"

		local numberOfPartitions=${#ps[@]}
		logItem "Partitions: $numberOfPartitions"

		local pn=()
		local -A pn_desc
		local state s
		IFS="$DEFAULT_IFS"

		for s in "${ps[@]}"; do
			local n; n="$(cut -f1 -d " " <<< "$s")"
			pn+=("$n")
			pn_desc[$n]="$(cut -f2- -d " " <<< "$s")"
		done

		getMenuText $MENU_CONFIG_MODE_PARTITION tt

		local cl=()
		# add all partitions in list
		for s in "${pn[@]}"; do
			if containsElement "$s" "${c[@]}"; then
				state=on
			else
				state=off
			fi
			if [[ "$wtv" < "0.52.19" ]]; then	# workaround for whiptail issue in 0.52.19
				cl+=("$s" "" "$state")
			else
				local desc; desc="$(printf "%6s %s" "$(cut -d ' ' -f 1 <<< "${pn_desc[$s]}")" "$(cut -d ' ' -f 2- <<< "${pn_desc[$s]}")")"
				cl+=("$s" "$s: ${desc}" "$state")
			fi
		done

		local d; d="$(getMessageText $DESCRIPTION_PARTITIONS)"
		local c1; c1="$(getMessageText $BUTTON_CANCEL)"
		local o1; o1="$(getMessageText $BUTTON_OK)"

		ANSWER=$(whiptail --notags --checklist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $WT_HEIGHT $(($WT_WIDTH/2)) 7 \
			"${cl[@]}" \
			3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			local current=${ANSWER//\"}
			# make sure the first two partitions are included
			local orgCurrent="$current"
			current="1 2 $current" # add first two partitions
			current="$(tr ' ' '\n' <<< "$current" | sort -u | tr '\n' ' ' | sed 's/^[ \t]*//;s/[ \t]*$//')" # remove duplicates
			CONFIG_PARTITIONS_TO_BACKUP="$current"
			[[ "$orgCurrent" == "$current" ]] # check the first partitions were not deselected
			done=$(( ! $? ))

			if (( ! $done )); then
				local m; m="$(getMessageText $MSG_FIRST_PARTITIONS_NOT_SELECTED)"
				local t; t=$(center $WINDOW_COLS "$m")
				local tt; tt="$(getMessageText $TITLE_INFORMATION)"
				whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
			fi
		else
			CONFIG_PARTITIONS_TO_BACKUP="$old"
			done=1
		fi
	done

	[[ "$old" == "$CONFIG_PARTITIONS_TO_BACKUP" ]]
	local rc=$?
	logExit "$rc - $CONFIG_PARTITIONS_TO_BACKUP"
	return $rc
}

function config_cronday_do() {

	local old="$CONFIG_CRON_DAY"

	logEntry "$old"

	local days_=(off off off off off off off off)
	local i

	getMenuText $MENU_DAYS_SHORT s
	getMenuText $MENU_DAYS_LONG l
	getMenuText $MENU_CONFIG_DAY tt

	days_[$CONFIG_CRON_DAY]=on # 0 = Daily, 1 = Sun, 2 = Mon ...

	ANSWER=$(whiptail --notags --radiolist "" --title "${tt[1]}" $WT_HEIGHT $(($WT_WIDTH/2)) 5 \
		"${s[0]}" "${l[0]}" "${days_[0]}" \
		"${s[1]}" "${l[1]}" "${days_[1]}" \
		"${s[2]}" "${l[2]}" "${days_[2]}" \
		"${s[3]}" "${l[3]}" "${days_[3]}" \
		"${s[4]}" "${l[4]}" "${days_[4]}" \
		"${s[5]}" "${l[5]}" "${days_[5]}" \
		"${s[6]}" "${l[6]}" "${days_[6]}" \
		"${s[7]}" "${l[7]}" "${days_[7]}" \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		for (( i=0; i< ${#s[@]}; i++ )); do
			if [[ "${s[$i]}" == "$ANSWER" ]]; then
				CONFIG_SYSTEMD_DAY=$i
				break;
			fi
		done
		CONFIG_CRON_DAY="$i"
	fi

	[[ "$old" == "$CONFIG_CRON_DAY" ]]
	rc=$?
	logExit "$rc - $CONFIG_CRON_DAY"
	return $rc
}

function config_systemday_do() {

	local old="$CONFIG_SYSTEMD_DAY"

	logEntry "$old"

	local days_=(off off off off off off off off)
	local i

	getMenuText $MENU_DAYS_SHORT s
	getMenuText $MENU_DAYS_LONG l
	getMenuText $MENU_CONFIG_DAY tt

	days_[$CONFIG_SYSTEMD_DAY]=on # 0 = Daily, 1 = Sun, 2 = Mon ...

	ANSWER=$(whiptail --notags --radiolist "" --title "${tt[1]}" $WT_HEIGHT $(($WT_WIDTH/2)) 5 \
		"${s[0]}" "${l[0]}" "${days_[0]}" \
		"${s[1]}" "${l[1]}" "${days_[1]}" \
		"${s[2]}" "${l[2]}" "${days_[2]}" \
		"${s[3]}" "${l[3]}" "${days_[3]}" \
		"${s[4]}" "${l[4]}" "${days_[4]}" \
		"${s[5]}" "${l[5]}" "${days_[5]}" \
		"${s[6]}" "${l[6]}" "${days_[6]}" \
		"${s[7]}" "${l[7]}" "${days_[7]}" \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		for (( i=0; i< ${#s[@]}; i++ )); do
			if [[ "${s[$i]}" == "$ANSWER" ]]; then
				CONFIG_SYSTEMD_DAY=$i
				break;
			fi
		done
	fi

	[[ "$old" == "$CONFIG_SYSTEMD_DAY" ]]
	rc=$?
	logExit "$rc - $CONFIG_SYSTEMD_DAY"
	return $rc
}

function config_compress_do() {

	logEntry "$CONFIG_ZIP_BACKUP"

	local oldZip="$CONFIG_ZIP_BACKUP"
	local oldTar="$CONFIG_TAR_COMPRESSION_TOOL"

	if [ $CONFIG_BACKUPTYPE == "rsync" ]; then
		local t; t=$(center $WINDOW_COLS "rsync backups cannot be compressed.")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MENU $WINDOW_COLS 2
	else

		local yes_=off
		local no_=on

		if [[ "$CONFIG_BACKUPTYPE" == "dd" ]]; then
			if [[ "$CONFIG_ZIP_BACKUP" == "1" ]]; then
				yes_=on
				no_=off
			fi
		else
			if [[ -n "$CONFIG_TAR_COMPRESSION_TOOL" ]]; then
				yes_=on
				no_=off
			elif (( CONFIG_ZIP_BACKUP )); then
				CONFIG_TAR_COMPRESSION_TOOL="gzip"
				yes_=on
				no_=off
			fi
		fi		
		
		local o1; o1="$(getMessageText $BUTTON_OK)"
		local c1; c1="$(getMessageText $BUTTON_CANCEL)"

		if [[ "$CONFIG_BACKUPTYPE" == "dd" ]]; then
			COMPRESSION_TYPE="dd (gzip)"
		else
			COMPRESSION_TYPE="tar"
			if [[ -n "$CONFIG_TAR_COMPRESSION_TOOL" ]]; then
				COMPRESSION_TYPE="$COMPRESSION_TYPE ($CONFIG_TAR_COMPRESSION_TOOL)"
			fi
		fi
		
		getMenuText $MENU_CONFIG_COMPRESS_ON m1
		getMenuText $MENU_CONFIG_COMPRESS_OFF m2
		local s1="${m1[0]}"
		local s2="${m2[0]}"

		local d; d="$(getMessageText $DESCRIPTION_COMPRESS)"
		getMenuText $MENU_CONFIG_ZIP tt

		ANSWER=$(whiptail --notags --radiolist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button  "$c1" $WT_HEIGHT $(($WT_WIDTH/2)) 3 \
			"${m1[@]}" "$yes_" \
			"${m2[@]}" "$no_" \
			3>&1 1>&2 2>&3)
		
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			case "$ANSWER" in
				"$s1") if [[ "$CONFIG_BACKUPTYPE" == "dd" ]]; then
						CONFIG_ZIP_BACKUP="1"
						CONFIG_TAR_COMPRESSION_TOOL=""
					 else
						config_tar_compressiontool_do;
						if [[ "$CONFIG_TAR_COMPRESSION_TOOL" == "gzip" ]]; then
							CONFIG_ZIP_BACKUP="1"
							CONFIG_TAR_COMPRESSION_TOOL=""
						else												
							CONFIG_ZIP_BACKUP="0"
						fi
					 fi
					 ;;
				"$s2") CONFIG_ZIP_BACKUP="0"
					 CONFIG_TAR_COMPRESSION_TOOL=""
					 ;;
				*) whiptail --msgbox "Programm error, unrecognized compress mode $ANSWER" $ROWS_MENU $WINDOW_COLS 2
					logExit
					return 1
					;;
			esac
		fi
	fi
	if [[ "$CONFIG_BACKUPTYPE" == "tar" ]]; then
		[[ "$oldTar" == "$CONFIG_TAR_COMPRESSION_TOOL" ]]
	else
		[[ "$oldZip" == "$CONFIG_ZIP_BACKUP" ]]
	fi
	local rc=$?
	if [[ "$CONFIG_BACKUPTYPE" == "dd" ]]; then
		logExit "$rc - dd: $CONFIG_ZIP_BACKUP"
	else
		logExit "$rc - tar: $CONFIG_TAR_COMPRESSION_TOOL"
	fi
	return $rc

}

function progressbar_do() { # <name of description array> <menu title> <funcs to execute> - PROGRESSBAR_MOVE=1 moves the bar during a step

	logEntry

	local descArrayName="$1"
	eval "$descArrayName+=(\"Done\")"
	shift
	local title="$1"
	shift
	declare todo=("${@}")
	todo+=("finished")
	num_todo=${#todo[*]}
	local step=$((100 / (num_todo - 1 )))
	local idx=0
	local counter=0
	local desc
	PROGRESSBAR_DO=1
	rm /tmp/$MYSELF.err &>/dev/null
	local ERROR_FILE="/tmp/$MYSELF.err"
	(
		# stdout of the steps is their error, waitForAptLocks shows its messages in the gauge with this fd
		exec {GAUGE_FD}>&1
		while
			:
			eval "desc=\${${descArrayName}[\$idx]}"
		do
			desc=$(center 70 "$desc")	# width of the gauge below

			cat <<EOF
XXX
$counter
$desc
XXX
EOF
			if ((idx < num_todo)); then
				if (( ${PROGRESSBAR_MOVE:-0} )); then
					# A long step, e.g. apt-get update. It runs in the background and the bar moves meanwhile towards the
					# start of the next step, slower the closer it gets. A number without XXX only moves the bar, the text
					# stays. stdout of the step is its error as before, stdin is kept.
					local out pid shown=$counter target=$(( counter + step - 1 ))
					(( target > 99 )) && target=99	# the final step "finished" runs at 100%
					out="$(mktemp)"
					${todo[$idx]} > "$out" <&0 &
					pid=$!
					while kill -0 "$pid" 2>/dev/null; do
						sleep 0.3
						if (( shown < target )); then
							(( shown += (target - shown + 7) / 8 ))
							echo "$shown"
						fi
					done
					wait "$pid"
					e="$(<"$out")"
					rm -f "$out"
				else	# the bar moves when the step is done
					e="$(${todo[$idx]})"
				fi
				if [[ -n "$e" ]]; then
					logItem "Progressbar detected error $e"
					echo "$e" > $ERROR_FILE
					break
				fi
			else
				break
			fi
			((idx += 1))
			((counter += step))
			sleep 1
		done
	) |
		whiptail --title "$title" --gauge "Please wait" 6 70 0
	logExit

	PROGRESSBAR_DO=0
	if [[ -f /tmp/$MYSELF.err ]]; then
		m="$(<$ERROR_FILE)"
		logItem "Detected error $m"
		rm $ERROR_FILE &>/dev/null
		local id; id="$(cut -f1 -d' ' <<< $m)"
		local msg; msg="$(cut -f2- -d' ' <<< $m)"
		logItem "Rethrowing error from progressbar id: $id - msg: $msg"
		unrecoverableError "$id" "$msg"
	fi
}

function isUpdatePossible() { # menu M3: versions of the package, or the migration of an installation without apt
	(( PACKAGE_MODE )) || isLegacyInstalled
}

function uninstall_do() {

	logEntry

	if ! isRaspiBackupInstalled; then
		local m; m="$(getMessageText $MSG_SCRIPT_NOT_INSTALLED)"
		local t; t=$(center $WINDOW_COLS "$m")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return
	fi

	#help

	local m; m="$(getMessageText $MSG_QUESTION_UNINSTALL)"
	local t; t=$(center $WINDOW_COLS "$m")
	local cols=$WINDOW_COLS
	local additional
	additional="$(uninstallAdditionalFiles)"
	if [[ -n "$additional" ]]; then	# same list as option -u
		cols=$WINDOW_COLS_WIDE
		t="$(getMessageText $MSG_UNINSTALL_ALSO_DELETED "$additional")${NL}${NL}$m"
	fi
	local y; y="$(getMessageText $BUTTON_YES)"
	local n; n="$(getMessageText $BUTTON_NO)"
	local tt; tt="$(getMessageText $TITLE_CONFIRM)"

	if ! whiptail --yesno "$t" --title "$tt" --yes-button "$y" --no-button "$n" --defaultno $ROWS_MSGBOX $cols 2 3>&1 1>&2 2>&3; then
		logExit
		return
	fi

	# shellcheck disable=SC2034 # used by name in progressbar_do
	UNINSTALL_DESCRIPTION=("Deleting $RASPIBACKUP_NAME extensions" "Deleting $RASPIBACKUP_NAME timer configuration" "Uninstalling $PACKAGE_NAME package" "Deleting $RASPIBACKUP_NAME configurations"  "Deleting misc files" "Deleting $FILE_TO_INSTALL" "Deleting $RASPIBACKUP_NAME installer" "Deleting $RASPIBACKUP_NAME apt repository")
	progressbar_do "UNINSTALL_DESCRIPTION" "Uninstalling $RASPIBACKUP_NAME" extensions_uninstall_execute timer_uninstall_execute package_uninstall_execute config_uninstall_execute misc_uninstall_execute uninstall_script_execute uninstall_execute repository_remove_execute

	PACKAGE_MODE=0
	isPackageInstalled && PACKAGE_MODE=1

	logExit

}

function config_timer_menu() {

	logEntry
	local rc

	if (( $USE_SYSTEMD )); then
		systemd_timer_menu
	else
		cron_timer_menu
	fi
	rc=$?

	logExit $rc
	return $rc
}


function cron_timer_menu() {

	logEntry

	if ! isCrontabConfigInstalled; then
		INSTALL_DESCRIPTION=("Installing $RASPIBACKUP_NAME crond configurations"  )
		progressbar_do "INSTALL_DESCRIPTION" "Installing $RASPIBACKUP_NAME crond configuration" cron_install_execute
	fi
	if ! isCrontabConfigInstalled; then
		local m; m="$(getMessageText $MSG_CRON_NOT_INSTALLED)"
		local t; t=$(center $WINDOW_COLS "$m")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return 1
	fi

	local enabled
	isTimerEnabled
	enabled=$(( !$? ))

	local old=$enabled
	local cron_updated=0

	while :; do

		local b1; b1="$(getMessageText $BUTTON_BACK)"
		local o1; o1="$(getMessageText $BUTTON_SELECT)"
		local m; m="$(getMessageText $MSG_TIMER_NA)"
		local t; t=$(center $WINDOW_COLS "$m")
		local d; d="$(getMessageText $DESCRIPTION_CRON)"

		getMenuText $MENU_REGULARBACKUP_ENABLE ct
		getMenuText $MENU_CONFIG_DAY m1
		getMenuText $MENU_CONFIG_TIME m2
		getMenuText $MENU_CONFIG_REGULAR tt

		if (( $enabled )); then
			getMenuText $MENU_REGULARBACKUP_DISABLE ct
			local s1="${m1[0]}"
			local s2="${m2[0]}"
		else
			getMenuText $MENU_REGULARBACKUP_ENABLE ct
			m1=(" " " ")
			m2=(" " " ")
		fi

		# shellcheck disable=SC2154 # set by getMenuText
		FUN=$(whiptail --title "${tt[1]}" --menu "$d" $WT_HEIGHT $WT_WIDTH $((WT_MENU_HEIGHT-5)) --cancel-button "$b1" --ok-button "$o1" \
			"${ct[@]}" \
			"${m1[@]}" \
			"${m2[@]}" \
			3>&1 1>&2 2>&3)
		RET=$?
		if [ $RET -eq 1 ]; then
			break
		elif [ $RET -eq 0 ]; then
			logItem "$FUN"
			case "$FUN" in
				"$s1") config_cronday_do; cron_updated=$(( $cron_updated|$? )) ;;
				"$s2") config_crontime_do; cron_updated=$(( $cron_updated|$? )) ;;
				"$ct") CRONTAB_ENABLED=$((!$CRONTAB_ENABLED)); enabled=$((!$enabled)); cron_updated=$(( $old != $enabled || $cron_updated )) ;;
				\ *) whiptail --msgbox "$t" $ROWS_MENU $WINDOW_COLS 1 ;;
				*) whiptail --msgbox "Programm error: unrecognized option $FUN" $ROWS_MENU $WINDOW_COLS 1 ;;
			esac || whiptail --msgbox "There was an error running option $FUN" $ROWS_MENU $WINDOW_COLS 1
		fi
	done

	logExit $cron_updated

	return $cron_updated

}

function systemd_timer_menu() {

	logEntry

	if ! isSystemdConfigInstalled; then
		INSTALL_DESCRIPTION=("Installing $RASPIBACKUP_NAME systemd configurations"  )
		progressbar_do "INSTALL_DESCRIPTION" "Installing $RASPIBACKUP_NAME" systemd_install_execute
	fi
	if ! isSystemdConfigInstalled; then
		local m; m="$(getMessageText $MSG_SYSTEMD_NOT_INSTALLED)"
		local t; t=$(center $WINDOW_COLS "$m")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return 1
	fi

	local enabled
	isSystemdEnabled
	enabled=$(( !$? ))

	local old=$enabled
	local systemd_updated=0

	while :; do

		local b1; b1="$(getMessageText $BUTTON_BACK)"
		local o1; o1="$(getMessageText $BUTTON_SELECT)"
		local m; m="$(getMessageText $MSG_TIMER_NA)"
		local t; t=$(center $WINDOW_COLS "$m")
		local d; d="$(getMessageText $DESCRIPTION_SYSTEMD)"

		getMenuText $MENU_REGULARBACKUP_ENABLE ct
		getMenuText $MENU_CONFIG_DAY m1
		getMenuText $MENU_CONFIG_TIME m2
		getMenuText $MENU_CONFIG_REGULAR tt

		if (( $enabled )); then
			getMenuText $MENU_REGULARBACKUP_DISABLE ct
			local s1="${m1[0]}"
			local s2="${m2[0]}"
		else
			getMenuText $MENU_REGULARBACKUP_ENABLE ct
			m1=(" " " ")
			m2=(" " " ")
		fi

		FUN=$(whiptail --title "${tt[1]}" --menu "$d" $WT_HEIGHT $WT_WIDTH $((WT_MENU_HEIGHT-5)) --cancel-button "$b1" --ok-button "$o1" \
			"${ct[@]}" \
			"${m1[@]}" \
			"${m2[@]}" \
			3>&1 1>&2 2>&3)
		RET=$?
		if [ $RET -eq 1 ]; then
			break
		elif [ $RET -eq 0 ]; then
			logItem "$FUN"
			case "$FUN" in
				"$s1") config_systemday_do; systemd_updated=$(( $systemd_updated|$? )) ;;
				"$s2") config_systemdtime_do; systemd_updated=$(( $systemd_updated|$? )) ;;
				"$ct") SYSTEMD_ENABLED=$((!$SYSTEMD_ENABLED)); enabled=$((!$enabled)); systemd_updated=$(( $old != $enabled || $systemd_updated )) ;;
				\ *) whiptail --msgbox "$t" $ROWS_MENU $WINDOW_COLS 1 ;;
				*) whiptail --msgbox "Programm error: unrecognized option $FUN" $ROWS_MENU $WINDOW_COLS 1 ;;
			esac || whiptail --msgbox "There was an error running option $FUN" $ROWS_MENU $WINDOW_COLS 1
		fi
	done

	logExit $systemd_updated

	return $systemd_updated

}

function update_menu() {

	logEntry

	if (( PACKAGE_MODE )); then
		package_update_menu
	elif isLegacyInstalled; then	# there are no updates without apt any more
		migrate_do
	fi

	logExit

}

# Steps of the progress bar of the update menu. They run in a subshell, so the results are passed in a file
PACKAGE_MENU_FILE=""

function package_menu_index_execute() { # checks the internet connection and updates the package index

	logEntry

	isInternetAvailable
	local rc=$?
	if (( rc )); then
		echo "PACKAGE_MENU_INTERNET_RC=$rc" > "$PACKAGE_MENU_FILE"
	else
		package_index_update_execute
	fi

	logExit

}

function package_menu_versions_execute() { # determines the versions the update menu offers

	logEntry

	if [[ ! -s "$PACKAGE_MENU_FILE" ]]; then	# otherwise there is no internet connection
		parsePackageVersions
		PACKAGE_OTHER_VERSIONS="$(packageOtherVersions)"
		local v
		for v in PACKAGE_VERSION_INSTALLED PACKAGE_VERSION_CANDIDATE PACKAGE_VERSION_STABLE PACKAGE_VERSION_PRE_RELEASE PACKAGE_VERSION_PREVIOUS \
			PACKAGE_VERSIONS_DEPRECATED PACKAGE_OFFER_UPDATE PACKAGE_OFFER_PRE_RELEASE PACKAGE_OFFER_REVERT_PRE_RELEASE PACKAGE_OTHER_VERSIONS; do
			printf '%s=%q\n' "$v" "${!v}"
		done > "$PACKAGE_MENU_FILE"
	fi

	logExit

}

function package_update_menu() { # update, revert, install or revert a beta with apt

	logEntry

	# shellcheck disable=SC2034 # used by name in progressbar_do
	INDEX_DESCRIPTION=("Updating $RASPIBACKUP_NAME package index" "Determining the available versions of $RASPIBACKUP_NAME")
	# the first step takes several seconds: apt-get update and the rebuild of apt's cache, the bar moves meanwhile
	PACKAGE_MENU_INTERNET_RC=0
	PACKAGE_MENU_FILE="$(mktemp)"
	getMenuText $MENU_UPDATE tt
	PROGRESSBAR_MOVE=1 progressbar_do "INDEX_DESCRIPTION" "${tt[1]}" package_menu_index_execute package_menu_versions_execute
	# shellcheck disable=SC1090 # written by package_menu_versions_execute
	source "$PACKAGE_MENU_FILE"
	rm -f "$PACKAGE_MENU_FILE"

	if (( PACKAGE_MENU_INTERNET_RC )); then
		local a; a="$(getMessageText $MSG_NO_INTERNET_CONNECTION_FOUND $PACKAGE_MENU_INTERNET_RC)"
		whiptail --msgbox "$a" --title "$(getMessageText $TITLE_ERROR)" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return 0
	fi

	# same versions as options -U, -R, -p and -S
	local update="$PACKAGE_OFFER_UPDATE" previous="$PACKAGE_VERSION_PREVIOUS" preRelease="$PACKAGE_OFFER_PRE_RELEASE" revertPreRelease="$PACKAGE_OFFER_REVERT_PRE_RELEASE"

	local b1; b1=$(getMessageText $BUTTON_BACK)
	local o1; o1=$(getMessageText $BUTTON_SELECT)

	getMenuText $MENU_PACKAGE_UPDATE m1
	getMenuText $MENU_PACKAGE_PREVIOUS m2
	getMenuText $MENU_PACKAGE_PRE_RELEASE m3
	getMenuText $MENU_PACKAGE_REVERT_PRE_RELEASE m4
	getMenuText $MENU_PACKAGE_OTHER m5
	getMenuText $MENU_PACKAGE_FIX m7
	m6=()	# only after a migration of an installation without apt
	if isMigrationRevertible; then
		getMenuText $MENU_PACKAGE_REVERT_MIGRATION m6
		packageMenuItem m6 "$(legacyVersion)"
	fi

	local s1="${m1[0]}"
	local s2="${m2[0]}"
	local s3="${m3[0]}"
	local s4="${m4[0]}"
	local s5="${m5[0]}"
	local s6="${m6[0]}"
	local s7="${m7[0]}"

	packageMenuItem m1 "$update"
	packageMenuItem m2 "$previous"
	packageMenuItem m3 "$preRelease"
	packageMenuItem m4 "$revertPreRelease"
	local others="$PACKAGE_OTHER_VERSIONS"
	[[ -z "$others" ]] && m5[1]="${m5[1]} $(getMessageText $MSG_PACKAGE_NOT_AVAILABLE)"

	# an entry which isn't available is ignored, the menu stays open with this entry selected
	local selected="$s1"
	while :; do
		FUN=$(whiptail --title "${tt[1]}" --menu "" $WT_HEIGHT $WT_WIDTH $WT_MENU_HEIGHT --cancel-button "$b1" --ok-button "$o1" \
			--default-item "$selected" \
			"${m1[@]}" \
			"${m2[@]}" \
			"${m3[@]}" \
			"${m4[@]}" \
			"${m5[@]}" \
			"${m6[@]}" \
			"${m7[@]}" \
			3>&1 1>&2 2>&3)
		RET=$?
		(( RET )) && break	# back
		logItem "$FUN"
		selected="$FUN"
		case "$FUN" in
			"$s1") [[ -z "$update" ]] && continue
				package_version_do "$update" 0 ;;
			"$s2") [[ -z "$previous" ]] && continue
				package_version_do "$previous" 1 ;;
			"$s3") [[ -z "$preRelease" ]] && continue
				package_version_do "$preRelease" "$(packageHoldFor "$preRelease")" ;;
			"$s4") [[ -z "$revertPreRelease" ]] && continue
				package_version_do "$revertPreRelease" 0 ;;
			"$s5") [[ -z "$others" ]] && continue
				package_other_version_menu ;;
			"$s6") migration_revert_do ;;	# returns only if it isn't confirmed
			"$s7") package_fix_do ;;	# returns only if no fix was installed
			*) whiptail --msgbox "Programm error: unrecognized option $FUN" $ROWS_MENU $WINDOW_COLS 1 ;;
		esac
		break	# versions changed or the version menu was left: back to the main menu like before
	done

	logExit

}

function package_fix_do() { # menu P7: asks for the branch, installs its newest fix and holds it like option -F

	logEntry

	local tt; getMenuText $MENU_PACKAGE_FIX tt
	local d; d="$(getMessageText $DESCRIPTION_FIX)"
	local o1; o1="$(getMessageText $BUTTON_OK)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local branch

	if ! branch="$(whiptail --inputbox "$d" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS "" --ok-button "$o1" --cancel-button "$c1" 3>&1 1>&2 2>&3)"; then
		logExit
		return
	fi
	branch="${branch//[[:space:]]/}"
	logItem "Branch: $branch"
	if [[ ! "$branch" =~ ^m_[0-9]+$ ]]; then
		local m; m="$(getMessageText $MSG_FIX_INVALID_BRANCH "$branch")"
		whiptail --msgbox "$m" --title "$(getMessageText $TITLE_ERROR)" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return
	fi

	local before after rc
	before="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	clear
	# on the console like option -F: the question about a downgrade is asked there and an error ends only the subshell
	( MODE_UNATTENDED=1; check4InternetAvailable; package_fix_execute "$branch" && config_merge_package_execute )
	rc=$?
	after="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	logItem "rc: $rc version: $before -> $after"
	echo
	read -r -p "$(getMessageText $MSG_PRESS_ENTER) " < /dev/tty

	logExit
	if (( ! rc )) && [[ "$after" != "$before" ]]; then
		[[ -x "$INSTALLER_ABS_FILE" ]] && exec "$INSTALLER_ABS_FILE" # restart with the installed version, no return
		exit 0
	fi

}

function packageMenuItem() { # menuVarName version - add the version change or not available to the menu text
	local -n item=$1
	if [[ -n "$2" ]]; then
		item[1]="${item[1]} ($PACKAGE_VERSION_INSTALLED -> $2)"
	else
		item[1]="${item[1]} $(getMessageText $MSG_PACKAGE_NOT_AVAILABLE)"
	fi
}

function package_version_do() { # version hold

	logEntry "$@"

	local m older=0
	dpkg --compare-versions "$1" lt "$PACKAGE_VERSION_INSTALLED" && older=1
	if isPackageHeld; then	# same question as options -U, -R, -p, -S and -V
		if (( $2 && older )); then
			m="$(getMessageText $MSG_PACKAGE_HELD_REVERT "$PACKAGE_VERSION_INSTALLED" "$1")"
		else
			m="$(getMessageText $MSG_PACKAGE_HELD_UPDATE "$PACKAGE_VERSION_INSTALLED" "$1")"
		fi
	elif (( $2 && older )); then
		m="$(getMessageText $MSG_PACKAGE_CONFIRM_PREVIOUS "$PACKAGE_VERSION_INSTALLED" "$1")"
	else
		m="$(getMessageText $MSG_PACKAGE_CONFIRM_VERSION "$PACKAGE_VERSION_INSTALLED" "$1")"
	fi
	local y; y="$(getMessageText $BUTTON_YES)"
	local n; n="$(getMessageText $BUTTON_NO)"
	local tt; tt="$(getMessageText $TITLE_CONFIRM)"

	if ! whiptail --yesno "$m" --title "$tt" --yes-button "$y" --no-button "$n" --defaultno $ROWS_MSGBOX $WINDOW_COLS 2; then
		logExit
		return
	fi

	PACKAGE_TARGET_VERSION="$1"
	PACKAGE_TARGET_HOLD="$2"
	INSTALL_DESCRIPTION=("Installing $RASPIBACKUP_NAME $1 with apt" "Updating $RASPIBACKUP_NAME configuration")
	progressbar_do "INSTALL_DESCRIPTION" "Installing $RASPIBACKUP_NAME $1" package_version_execute config_merge_package_execute

	logExit
	[[ -x "$INSTALLER_ABS_FILE" ]] && exec "$INSTALLER_ABS_FILE" # restart with the installed version, no return
	exit 0

}

function package_upgrade_execute() { # updates the installed package to the latest version of its suite

	logEntry

	local oldVersion newVersion candidate
	oldVersion="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"

	package_index_update_execute

	if isFixVersion "$oldVersion"; then	# replaced by the newest release, never by the candidate of apt, which can be a beta
		parsePackageVersions
		if [[ -z "$PACKAGE_OFFER_UPDATE" ]]; then
			writeToConsole $MSG_PACKAGE_UP_TO_DATE "$oldVersion"
			logExit
			return
		fi
		package_change_execute "$PACKAGE_OFFER_UPDATE" 0 $MSG_FIX_REPLACE
		writeToConsole $MSG_PACKAGE_UPGRADED "$oldVersion" "$PACKAGE_TARGET_VERSION"
		logExit
		return
	fi

	parsePackageVersions
	if isPackageVersionDeprecated "$PACKAGE_VERSION_CANDIDATE"; then	# apt would install a deprecated version, install the offered one
		if [[ -z "$PACKAGE_OFFER_UPDATE" ]]; then
			writeToConsole $MSG_PACKAGE_UP_TO_DATE "$oldVersion"
			logExit
			return
		fi
		package_change_execute "$PACKAGE_OFFER_UPDATE" 0 $MSG_PACKAGE_HELD_UPDATE
		writeToConsole $MSG_PACKAGE_UPGRADED "$oldVersion" "$PACKAGE_TARGET_VERSION"
		logExit
		return
	fi

	if isPackageHeld; then
		candidate="$(packageCandidate)"
		if [[ -z "$candidate" || "$candidate" == "$oldVersion" ]]; then
			writeToConsole $MSG_PACKAGE_UP_TO_DATE "$oldVersion"
			logExit
			return
		fi
		if ! askYesNo $MSG_PACKAGE_HELD_UPDATE "$oldVersion" "$candidate"; then
			writeToConsole $MSG_PACKAGE_HELD "$oldVersion"
			logExit
			return
		fi
	fi

	if ! packageInstall -y --only-upgrade "$PACKAGE_NAME"; then
		unrecoverableError $MSG_PACKAGE_INSTALL_FAILED "$PACKAGE_NAME"
		logExit
		return
	fi

	newVersion="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	if [[ "$oldVersion" == "$newVersion" ]]; then
		writeToConsole $MSG_PACKAGE_UP_TO_DATE "$newVersion"
	else
		writeToConsole $MSG_PACKAGE_UPGRADED "$oldVersion" "$newVersion"
	fi

	logExit

}

function migrate_execute() { # replaces an installation without apt by the package, config, extensions and timers are kept

	logEntry

	repository_add_execute
	package_install_execute		# merges new options into the existing config

	logExit

}

function migrate_do() { # asks to migrate an installation without apt to the package and restarts the configurator of the package

	logEntry

	isInternetAvailable
	local rc=$?
	if (( $rc )); then
		local a; a="$(getMessageText $MSG_NO_INTERNET_CONNECTION_FOUND $rc)"
		whiptail --msgbox "$a" --title "Error" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return 0
	fi

	local m; m="$(getMessageText $MSG_MIGRATE_QUESTION)"
	local y; y="$(getMessageText $BUTTON_YES)"
	local n; n="$(getMessageText $BUTTON_NO)"
	local tt; tt="$(getMessageText $TITLE_CONFIRM)"

	if ! whiptail --yesno "$m" --title "$tt" --yes-button "$y" --no-button "$n" $ROWS_ABOUT $WINDOW_COLS_WIDE 2; then
		logExit
		return 0
	fi

	# shellcheck disable=SC2034 # used by name in progressbar_do
	MIGRATE_DESCRIPTION=("Adding $RASPIBACKUP_NAME apt repository" "Installing $PACKAGE_NAME package with apt")
	progressbar_do "MIGRATE_DESCRIPTION" "Migrating $RASPIBACKUP_NAME to package $PACKAGE_NAME" repository_add_execute package_install_execute

	local v; v="$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	m="$(getMessageText $MSG_MIGRATION_FINISHED "$v")"
	tt="$(getMessageText $TITLE_INFORMATION)"
	whiptail --msgbox "$m" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS_WIDE 2

	logExit

	exec "$BIN_DIR/raspiBackupConfig" # continue with the configurator of the package, no return

}

function install_do() {

	logEntry

	if (( PACKAGE_MODE )); then
		packageManagedMsgbox $MSG_PACKAGE_UPDATE
		logExit
		return
	fi

	if isLegacyInstalled; then # keep config and timers, just replace the code by the package
		migrate_do
		logExit
		return
	fi

	isInternetAvailable
	local rc=$?
	if (( $rc )); then
		local a; a="$(getMessageText $MSG_NO_INTERNET_CONNECTION_FOUND $rc)"
		whiptail --msgbox "$a" --title "Error" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return 0
	fi

	if isRaspiBackupInstalled; then # installed without apt
		local m; m="$(getMessageText $MSG_SCRIPT_ALREADY_INSTALLED)"
		local t; t=$(center $WINDOW_COLS "$m")
		local y; y="$(getMessageText $BUTTON_YES)"
		local n; n="$(getMessageText $BUTTON_NO)"
		local tt; tt="$(getMessageText $TITLE_CONFIRM)"

		if ! whiptail --yesno "$t" --title "$tt" --yes-button "$y" --no-button "$n" $ROWS_MSGBOX $WINDOW_COLS 2; then
			logExit
			return
		fi
	fi
	INSTALLATION_STARTED=1

	if (( $USE_SYSTEMD )); then
		INSTALL_DESCRIPTION=("Adding $RASPIBACKUP_NAME apt repository" "Installing $PACKAGE_NAME package with apt" "Creating default $RASPIBACKUP_NAME configuration" "Installing $RASPIBACKUP_NAME systemd config")
		progressbar_do "INSTALL_DESCRIPTION" "Installing $RASPIBACKUP_NAME" repository_add_execute package_install_execute config_update_execute systemd_install_execute
	else
		# shellcheck disable=SC2034 # used by name in progressbar_do
		INSTALL_DESCRIPTION=("Adding $RASPIBACKUP_NAME apt repository" "Installing $PACKAGE_NAME package with apt" "Creating default $RASPIBACKUP_NAME configuration" "Installing $RASPIBACKUP_NAME cron config")
		progressbar_do "INSTALL_DESCRIPTION" "Installing $RASPIBACKUP_NAME" repository_add_execute package_install_execute config_update_execute cron_install_execute
	fi
	INSTALLATION_SUCCESSFULL=1

	isPackageInstalled && PACKAGE_MODE=1

	logExit

}

function config_update_do() {

	logEntry

	if ! isConfigInstalled; then
		local m; m="$(getMessageText $MSG_CONFIG_NOT_INSTALLED)"
		local t; t=$(center $WINDOW_COLS "$m")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return
	fi

	UPDATE_DESCRIPTION=("Updating $RASPIBACKUP_NAME configuration")
	progressbar_do "UPDATE_DESCRIPTION" "Updating $RASPIBACKUP_NAME configuration" config_update_execute

	logExit

}

function timer_update_do() {

	logEntry
	local rc

	if (( $USE_SYSTEMD )); then
		systemd_update_do
	else
		cron_update_do
	fi
	rc=$?

	logExit $rc
	return $rc
}

function cron_update_do() {

	logEntry

	if ! isCrontabConfigInstalled; then
		local m; m="$(getMessageText $MSG_CRON_NOT_INSTALLED)"
		local t; t=$(center $WINDOW_COLS "$m")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return
	fi

	UPDATE_DESCRIPTION=("Updating $RASPIBACKUP_NAME crontab configuration")
	progressbar_do "UPDATE_DESCRIPTION" "Updating $RASPIBACKUP_NAME crontab configuration" cron_update_execute
	logExit

}

function systemd_update_do() {

	logEntry

	if ! isSystemdConfigInstalled; then
		local m; m="$(getMessageText $MSG_SYSTEMD_NOT_INSTALLED)"
		local t; t=$(center $WINDOW_COLS "$m")
		local tt; tt="$(getMessageText $TITLE_INFORMATION)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		return
	fi

	# shellcheck disable=SC2034 # used by name in progressbar_do
	UPDATE_DESCRIPTION=("Updating $RASPIBACKUP_NAME systemd configuration" "Configure systemd timer")
	progressbar_do "UPDATE_DESCRIPTION" "Updating $RASPIBACKUP_NAME systemd configuration" systemd_update_execute systemd_timer_execute

	find "${SYSTEMD_DIR}" -maxdepth 1 -type f -name "${RASPIBACKUP_NAME}.*" -exec systemd-analyze verify {} + &>>"$LOG_FILE"

	local rc=$?
	if (( $rc )); then
		local m; m="$(getMessageText $MSG_SYSTEMD_CONFIG_ERROR $rc)"
		local t; t=$(center $WINDOW_COLS "$m")
		local tt; tt="$(getMessageText $TITLE_ERROR)"
		whiptail --msgbox "$t" --title "$tt" $ROWS_MSGBOX $WINDOW_COLS 2
		logExit
		exit 1
	fi

	logExit

}

function config_backupmode_do() {

	local normal_mode=off
	local partition_mode=off
	local old="$CONFIG_PARTITIONBASED_BACKUP"
	local rc

	logEntry "$old"

	case "$CONFIG_PARTITIONBASED_BACKUP" in
		0) normal_mode=on ;;
		1) partition_mode=on ;;
		*) whiptail --msgbox "Programm error, unrecognized backup mode $CONFIG_PARTITIONBASED_BACKUP" $ROWS_MENU $WINDOW_COLS 2
			logExit
			return 1
			;;
	esac

	getMenuText $MENU_CONFIG_MODE_NORMAL m1
	getMenuText $MENU_CONFIG_MODE_PARTITION m2
	local s1="${m1[0]}"
	local s2="${m2[0]}"

	getMenuText $MENU_CONFIG_MODE tt
	local o1; o1="$(getMessageText $BUTTON_OK)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local d; d="$(getMessageText $DESCRIPTION_BACKUPMODE)"

	local partitionsUpdated=0

	ANSWER=$(whiptail --notags --radiolist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $ROWS_MENU $WINDOW_COLS 2 \
		"${m1[@]}" $normal_mode \
		"${m2[@]}" $partition_mode \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		case "$ANSWER" in
		"$s1") CONFIG_PARTITIONBASED_BACKUP="0"
			CONFIG_PARTITIONS_TO_BACKUP="$DEFAULT_CONFIG_PARTITIONS_TO_BACKUP" # reset default
			;;
		"$s2") CONFIG_PARTITIONBASED_BACKUP="1"
			config_partitions_do
			if [ $? -eq 1 ]; then
				partitionsUpdated=1
			fi
			;;
		*) whiptail --msgbox "Programm error, unrecognized backup mode $ANSWER" $ROWS_MENU $WINDOW_COLS 2
			logExit 1
			return 1
			;;
		esac
	fi

	[[ "$old" == "$CONFIG_PARTITIONBASED_BACKUP" ]] && (( $partitionsUpdated == 0 ))
	rc=$?
	logExit $rc
	return $rc
}

function config_message_detail_do() {

	local detailed_=off
	local normal_=off
	local old="$CONFIG_MSG_LEVEL"

	logEntry "$old"

	case $CONFIG_MSG_LEVEL in
		"1") detailed_=on ;;
		"0") normal_=on ;;
		*)
			whiptail --msgbox "Programm error, unrecognized message level $CONFIG_MSG_LEVEL" $ROWS_MENU $WINDOW_COLS 2
			logExit
			return 1
			;;
	esac

	getMenuText $MENU_CONFIG_MESSAGE_N m1
	getMenuText $MENU_CONFIG_MESSAGE_V m2

	local d; d="$(getMessageText $DESCRIPTION_MESSAGEDETAIL)"
	getMenuText $MENU_CONFIG_MESSAGE tt

	local s1="${m1[0]}"
	local s2="${m2[0]}"

	ANSWER=$(whiptail --notags --radiolist "$d" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS 2 \
		"${m1[@]}" $normal_ \
		"${m2[@]}" $detailed_ \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
		case "$ANSWER" in
			"$s1") CONFIG_MSG_LEVEL="0";;
			"$s2") CONFIG_MSG_LEVEL="1" ;;
			*) whiptail --msgbox "Programm error, unrecognized message level $ANSWER" $ROWS_MENU $WINDOW_COLS 2
				logExit
				return 1
				;;
		esac
	fi

	[[ "$old" == "$CONFIG_MSG_LEVEL" ]]
	local rc=$?
	logExit "$rc - $CONFIG_MSG_LEVEL"
	return $rc

}

function config_clone_menu() {

	logEntry

	local current_device=$CONFIG_CLONE_DEVICE
	local current_partuuid=$CONFIG_CLONE_PARTUUID
	
	local current="$CONFIG_CLONE_DEVICE"
	if [[ -n "$CONFIG_CLONE_PARTUUID" ]]; then
		current="$current $CONFIG_CLONE_PARTUUID"
	fi
	
	local current_device="$CONFIG_CLONE_DEVICE"
	local old_device="$current_device"
	local current_partuuid="$CONFIG_CLONE_PARTUUID"
	local old_partuuid="$current_partuuid"

	while :; do

		getMenuText $MENU_CONFIG_CLONE tt
		local c1; c1="$(getMessageText $BUTTON_CANCEL)"
		local o1; o1="$(getMessageText $BUTTON_OK)"
		local d; d="$(getMessageText $DESCRIPTION_CLONE_DEVICE)"

		ANSWER=$(whiptail --inputbox "$d" --title "${tt[1]}" $ROWS_MENU $WINDOW_COLS "$current" --ok-button "$o1" --cancel-button "$c1" 3>&1 1>&2 2>&3)
		if [ $? -eq 0 ]; then
			logItem "Answer: $ANSWER"
			current="$ANSWER"
			if [[ -n "$ANSWER" ]]; then
				local device partuuid
				read -r device partuuid <<< "$ANSWER"
				if [[ ! -b "$device" ]]; then
					local m; m="$(getMessageText $MSG_INVALID_CLONE_DEVICE "$device")"
					local t; t=$(center $WINDOW_COLS "$m")
					local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
					whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
				elif [[ -z "$partuuid" ]]; then
					local m; m="$(getMessageText $MSG_MISSING_PARTUUID "$partuuid")"
					local t; t=$(center $WINDOW_COLS "$m")
					local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
					whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
				else
					if [[ ! "$partuuid" =~ ^[0-9a-f\-]+$ ]]; then
						local m; m="$(getMessageText $MSG_INVALID_PARTUUID "$partuuid")"
						local t; t=$(center $WINDOW_COLS "$m")
						local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
						whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2 
					else
						local partuuidList
						mapfile -t partuuidList < <(blkid | grep -E "^$device" | sed -E 's|^(.+)PARTUUID="(.+)"|\2|')
						logItem "PARTUUIDs: ${partuuidList[*]} - defined PARTUUID: $partuuid"
						if ! containsElement "$partuuid" "${partuuidList[@]}"; then
							local m; m="$(getMessageText $MSG_PARTUUID_NOT_FOUND "$partuuid" "$device")"
							local t; t=$(center $WINDOW_COLS "$m")
							local ttm; ttm="$(getMessageText $TITLE_VALIDATIONERROR)"
							whiptail --msgbox "$t" --title "$ttm" $ROWS_MENU $WINDOW_COLS 2
						else
							CONFIG_CLONE_DEVICE="$device"
							CONFIG_CLONE_PARTUUID="$partuuid"
							break
						fi
					fi
				fi
			else # empty answer
				CONFIG_CLONE_DEVICE=""
				CONFIG_CLONE_PARTUUID=""
				break
			fi # no answer
		else
			break
		fi
	done

	[[ "$old_device" == "$CONFIG_CLONE_DEVICE" && "$old_partuuid" == "$CONFIG_CLONE_PARTUUID" ]]
	local rc=$?
	logExit "$rc -$CONFIG_CLONE_DEVICE - $CONFIG_CLONE_PARTUUID"
	return $rc

}

function config_language_do() {

	local old="$CONFIG_LANGUAGE"

	logEntry "$old"

	[[ -z "$CONFIG_LANGUAGE" ]] && CONFIG_LANGUAGE="$LANG_SYSTEM"

	if ! containsElement "$CONFIG_LANGUAGE" "${SUPPORTED_LANGUAGES[@]}"; then
		whiptail --msgbox "Unsupported language \"$CONFIG_LANGUAGE\". Falling back to EN (English)" $ROWS_MENU $WINDOW_COLS 2
		CONFIG_LANGUAGE="EN"
	fi

	local lng=()
	local l m state

	for l in "${SUPPORTED_LANGUAGES[@]}"; do
		local menuLang="MENU_CONFIG_LANGUAGE_$l"
		if [[ -z "${!menuLang}" ]]; then # otherwise getMenuText doesn't set m and the previous language is listed again
			logItem "No menu entry $menuLang for supported language $l"
			continue
		fi
		getMenuText ${!menuLang} m
		[[ "$l" == "$CONFIG_LANGUAGE" ]] && state=on || state=off
		lng+=("${m[@]}" "$state")
	done

	getMenuText $MENU_LANGUAGE tt
	local o1; o1="$(getMessageText $BUTTON_OK)"
	local c1; c1="$(getMessageText $BUTTON_CANCEL)"
	local d; d="$(getMessageText $DESCRIPTION_LANGUAGE)"

	local listSize=${#SUPPORTED_LANGUAGES[@]}
	(( $listSize > 7 )) && listSize=7

	ANSWER=$(whiptail --notags --radiolist "$d" --title "${tt[1]}" --ok-button "$o1" --cancel-button "$c1" $ROWS_MENU $WINDOW_COLS $listSize \
		"${lng[@]}" \
		3>&1 1>&2 2>&3)
	if [ $? -eq 0 ]; then
		logItem "Answer: $ANSWER"
 		CONFIG_LANGUAGE="${ANSWER^^*}"
	fi

	[[ "$old" == "$CONFIG_LANGUAGE" ]]
	local rc=$?
	logExit "$rc - $CONFIG_LANGUAGE"
	return $rc

}

# Borrowed from http://blog.yjl.im/2012/01/printing-out-call-stack-in-bash.html

function logStack() {
	local i=0
	local FRAMES=${#BASH_LINENO[@]}
	# FRAMES-2 skips main, the last one in arrays
	echo >>"$LOG_FILE"
	for ((i = FRAMES - 2; i >= 0; i--)); do
		echo '  File' \"${BASH_SOURCE[i + 1]}\", line ${BASH_LINENO[i]}, in ${FUNCNAME[i + 1]} >>"$LOG_FILE"
		# Grab the source code of the line
		sed -n "${BASH_LINENO[i]}{s/^/    /;p}" "${BASH_SOURCE[i + 1]}" >> "$LOG_FILE"
	done
}

# return 0 for ==, -1 for <, and 1 for >
# version format 0.1.2.3-ext, -ext will be discarded
function compareVersions() { # v1 v2

	logEntry "$1 $2"
	local v1 v2
	v1="$(sed 's/-.*$//' <<< "$1")"
	v2="$(sed 's/-.*$//' <<< "$2")"

	local v1e v2e IFS rc
	#Quote to prevent word splitting/globbing, or split robustly with mapfile or read -a.
	#shellcheck disable=SC2206
	IFS="." v1e=( $v1 0 0 0 0 )
	#Quote to prevent word splitting/globbing, or split robustly with mapfile or read -a.
	#shellcheck disable=SC2206
	IFS="." v2e=( $v2 0 0 0 0 )

	local rc=0
	for (( i=0; i<=3; i++ )); do
		if (( ${v1e[$i]} < ${v2e[$i]} )); then
			rc=-1
			break
		fi
		if (( ${v1e[$i]} > ${v2e[$i]} )); then
			rc=1
			break
		fi
	done
	echo $rc
	logExit $rc
	return
}

function error() {
	logStack
	cat "$LOG_FILE"
}

DAYNUM_TO_MENU=("Daily" "Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat")
declare -A DAYNUM_FROM_MENU
for ((i=0; i<${#DAYNUM_TO_MENU[@]}; i++)); do
	DAYNUM_FROM_MENU[${DAYNUM_TO_MENU[$i]}]=$i
done

function daynum_to_config_string() {

	logEntry "$1"
	local ret

	if (( $USE_SYSTEMD )); then
		if (( $1 == 0 )); then
			ret=""
		else
			ret="${DAYNUM_TO_MENU[$1]}"
		fi
	else
		if (( $1 == 0 )); then
			ret="*"
		else
			(( ret = $1 - 1 ))
		fi
	fi

	logExit "$ret"
	echo "$ret"
}

function daynum_from_config_string() {

	logEntry "$1"
	local ret

	if [[ -z $1 || "$1" == "*" ]]; then
		ret="0"
	else
		if (( $USE_SYSTEMD )); then
			ret=${DAYNUM_FROM_MENU[$1]}
		else
			(( ret = $1 + 1 ))
		fi
	fi

	logExit "$ret"
	echo "$ret"

}

function daynum_to_menu_string() {

	logEntry "$1"
	local ret=${DAYNUM_TO_MENU[$1]}

	logExit "$ret"
	echo "$ret"
}

# return text masqueraded
#
# Algorithm:
#
# if string lenght < 8 return @@@@(<string length>)
# if string lenght < 16 return first char followed by @*<string length-2> followed by last char
# otherwise return first char followed by @@@@ followed by last char and (<string length>)

function masquerade() { # text

	[[ -z "$1" ]] && return 1

	local t="$1"
	local l="${#t}"
	local lm="\($l\)"

	if (( $l < 4 )); then
		echo "$MASQUERADE_STRING$l"
		return 0
	fi

	local s=${t:0:1}
	local e=${t: -1}

	if (( $l < 8 )); then
		local m; m="$(yes ${MASQUERADE_STRING:0:1} | head -n $(($l-2)) | tr -d "\n" )"
		echo "$s$m$e"
	else
		echo "$s$MASQUERADE_STRING$e$lm"
	fi
	return 0
}

function masqueradeSensitiveInfoInLog() {

	local xEnabled=0
	if [ -o xtrace ]; then	# disable xtrace
		xEnabled=1
        set +x
	fi

	# no logging any more

	local m

	# email

	if [[ -n "$CONFIG_EMAIL" ]]; then
		logItem "Masquerading eMail"
		m="$(masquerade "$CONFIG_EMAIL")"
		sed -i -E "s/$CONFIG_EMAIL/${m}/g" $LOG_FILE
	fi

	# In home directories usually first names are used

	logItem "Masquerading home directory name"
	sed -i -E "s/\/home\/([^\\/])+\/(.)/\/home\/@USER@\/\2/g" $LOG_FILE

	# hostname may expose domain names

	logItem "Masquerading hostname"
	sed -i -E "s/$HOSTNAME/@HOSTNAME@/g" $LOG_FILE

	if (( $xEnabled )); then	# enable xtrace again
        	set -x
	fi

}

#
# Interactive use loop
#

function uiInstall() {

	logEntry
	clear

	calc_wt_size

	# keys of the menus on the first invocation, also for the questions below. The package created the config already
	# on installation, so a missing config doesn't tell it's the first invocation
	if [[ ! -f "$NAVIGATION_SHOWN_FILE" ]]; then
		navigation_do
		{ mkdir -p "$VAR_LIB_DIRECTORY" && touch "$NAVIGATION_SHOWN_FILE"; } &>>"$LOG_FILE"
	fi

	if isConfigInstalled; then
		parseConfig
		config_merge_check_do	# package may have been upgraded with apt without merging the config
	fi

	if isLegacyInstalled; then	# no updates without apt, offer the package right away
		migrate_do
	fi

	while :; do

		getMenuText $MENU_LANGUAGE m1
		getMenuText $MENU_CONFIGURE m3
		getMenuText $MENU_UNINSTALL m4
		getMenuText $MENU_UPDATE m5
		getMenuText $MENU_ABOUT m9

		local f1; f1="$(getMessageText $BUTTON_FINISH)"
		local sel1; sel1="$(getMessageText $BUTTON_SELECT)"

		local s1="${m1[0]}"
		local s3="${m3[0]}"
		local s4="${m4[0]}"
		local s5="${m5[0]}"
		local s9="${m9[0]}"

		local mx=( "${m1[@]}" )

		if isRaspiBackupInstalled; then
			mx+=("${m3[@]}")
		fi

		if isUpdatePossible; then
			mx+=("${m5[@]}")
		fi

		if isRaspiBackupInstalled; then
			mx+=("${m4[@]}")
		fi

		mx+=("${m9[@]}")

		TITLE="$(getMessageText $MSG_TITLE)"
		FUN=$(whiptail --title "$TITLE" --menu "" $WT_HEIGHT $WT_WIDTH $((WT_MENU_HEIGHT-3)) --cancel-button "$f1" --ok-button "$sel1"\
			"${mx[@]}" \
			3>&1 1>&2 2>&3)
		RET=$?
		if [ $RET -eq 1 ]; then
			do_finish
		elif [ $RET -eq 0 ]; then
			logItem "$FUN"
			case "$FUN" in
				"$s1") config_language_do
					local r=$?
					logItem "rc: $r"
					if (( r )) && isConfigInstalled; then	# language changed, save it in the configuration
						# save only the language: changes of M2 the user didn't want to save are still in memory
						local language="$CONFIG_LANGUAGE"
						CONFIG_PARSED=0		# parseConfig reads the file only once
						parseConfig
						CONFIG_LANGUAGE="$language"
						config_update_do
					fi
					;;
				"$s3") config_menu ;;
				"$s4") uninstall_do ;;
				"$s5") update_menu ;;
				"$s9") about_do ;;
				\ *) : ;;
				*) whiptail --msgbox "Programm error: unrecognized option $FUN" $ROWS_MENU $WINDOW_COLS 1 ;;
			esac || whiptail --msgbox "There was an error running option $FUN" $ROWS_MENU $WINDOW_COLS 1
		else
			logExit
			exit 1
		fi
	done
	logExit
}

function unattendedInstall() {

	logEntry

	if (( PACKAGE_MODE )) && (( MODE_INSTALL )); then
		echo "$(getMessageText $MSG_PACKAGE_ALREADY_INSTALLED "$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")")"
		exit 1
	fi

	if (( MODE_MERGE )); then
		if (( PACKAGE_MODE )); then
			config_merge_package_execute
		fi
	elif (( MODE_REVERT_MIGRATION )); then
		migration_revert_option_execute
	elif (( MODE_FIX )); then
		if (( ! PACKAGE_MODE )); then
			writeToConsole $MSG_LEVEL_MINIMAL $MSG_PACKAGE_REQUIRED "-F"
			exit 1
		fi
		check4InternetAvailable
		package_fix_execute "$FIX_BRANCH"
		config_merge_package_execute
	elif (( MODE_REVERT || MODE_PRE_RELEASE || MODE_REVERT_PRE_RELEASE || MODE_VERSION )); then
		if (( ! PACKAGE_MODE )); then
			local option="-R"
			(( MODE_PRE_RELEASE )) && option="-p"
			(( MODE_REVERT_PRE_RELEASE )) && option="-S"
			(( MODE_VERSION )) && option="-V"
			writeToConsole $MSG_LEVEL_MINIMAL $MSG_PACKAGE_REQUIRED "$option"
			exit 1
		fi
		check4InternetAvailable
		if (( MODE_REVERT )); then
			package_revert_execute
		elif (( MODE_VERSION )); then
			package_version_option_execute "$VERSION_TARGET"
		elif (( MODE_PRE_RELEASE )); then
			package_pre_release_execute
		else
			package_revert_pre_release_execute
		fi
		config_merge_package_execute
	elif (( PACKAGE_MODE )) && (( MODE_UPDATE )); then
		check4InternetAvailable
		package_upgrade_execute
		config_merge_package_execute
	elif (( MODE_INSTALL || MODE_UPDATE )) && isLegacyInstalled; then	# keep config and timers of the installation without apt
		check4InternetAvailable
		migrate_execute
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_MIGRATION_FINISHED "$(dpkg-query -W -f '${Version}' "$PACKAGE_NAME" 2>>"$LOG_FILE")"
	elif (( MODE_INSTALL )); then
		check4InternetAvailable
		repository_add_execute
		package_install_execute
		config_update_execute
		if (( $USE_SYSTEMD )); then
			systemd_install_execute
		else
			cron_install_execute
		fi
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_INSTALLATION_FINISHED $RASPIBACKUP_NAME
	elif (( MODE_UPDATE )); then	# neither the package nor an installation without apt
		writeToConsole $MSG_NOT_INSTALLED "$RASPIBACKUP_NAME"
		logExit
		exit 1
	else # uninstall
		local additional
		additional="$(uninstallAdditionalFiles)"
		if [[ -n "$additional" ]]; then
			writeToConsole $MSG_UNINSTALL_ALSO_DELETED "$additional"
		fi
		if ! askYesNo $MSG_QUESTION_UNINSTALL; then
			logExit
			exit 1
		fi
		extensions_uninstall_execute
		systemd_uninstall_execute
		cron_uninstall_execute
		package_uninstall_execute
		config_uninstall_execute
		misc_uninstall_execute
		uninstall_script_execute
		uninstall_execute
		repository_remove_execute
	fi
	logExit

}

function first_steps() {
	logEntry
	local a; a="$(getMessageText $MSG_FIRST_STEPS)"
	local t; t=$(center $WINDOW_COLS_WIDE "$a")
	local tt; tt="$(getMessageText $TITLE_FIRST_STEPS)"
	whiptail --msgbox "$t" --title "$tt" $ROWS_ABOUT $WINDOW_COLS_WIDE 1
	logExit
}

function show_help() {
	echo $GIT_CODEVERSION
	# -f (ignored), -m (called by postinst), -s (menu without questions) and -t (timer) work, but aren't shown: only installation and versions
	echo "$MYSELF [-y] ( -F <branch> | -i | -M | -p | -R | -S | -u | -U | -V <version> )"
	echo "$MYSELF -h | --version"
	echo "-p: unattended install or update of the most current pre-release (release candidate, beta or alpha) of $RASPIBACKUP_NAME newer than the latest release with apt. Asks before changing a held release"
	echo "-F <branch>: unattended install of the newest fix of a fix branch for testing, e.g. -F m_972. It's held until it's reverted to the release with -R or updated to the release with the fix with -U"
	echo "-i: unattended install of $RASPIBACKUP_NAME with apt"
	echo "-h: display this help"
	echo "-M: revert the migration of $RASPIBACKUP_NAME installed without apt to the Debian package $PACKAGE_NAME: removes the package, its apt repository and $MYSELF and restores the former installation with its configuration, extensions and timer. Asks before"
	echo "-R: unattended revert of $RASPIBACKUP_NAME with apt to the previous release, which is held until it's updated with -U or the update menu. Asks before reverting a held release again"
	echo "-S: unattended revert of a pre-release (release candidate, beta or alpha) of $RASPIBACKUP_NAME with apt to the current release. Asks before changing a held release"
	echo "-U: unattended update of $RASPIBACKUP_NAME with apt, migrates an installation without apt to the Debian package $PACKAGE_NAME. Asks before updating a held release"
	echo "    $RASPIBACKUP_NAME installed without apt is migrated to Debian package $PACKAGE_NAME, its configuration, extensions and timer are kept"
	echo "-V <version>: unattended install of version <version> of $RASPIBACKUP_NAME with apt, e.g. -V 0.7.4 or -V 0.7.5-beta1. It's held unless it's the latest release or the latest pre-release newer than it, -U updates it. The update menu M3 (P5) lists the versions"
	echo "-u: uninstall of $RASPIBACKUP_NAME with apt. Lists the files deleted in addition to the package, e.g. own extensions, and asks before"
	echo "-y: answer the questions of the options with yes, e.g. for -u in scripts. Without -y and without a terminal they are answered with no"
	echo "--version: display the version"
}

function askYesNo() { # messagenumber messageparms - asks on the console, default is no, true if answered with yes

	local q; q="$(getMessageText "$@") $(getMessageText $MSG_QUERY_CHARS_YES_NO)"
	local answer=""

	echo "MSG: $q" >>"$LOG_FILE"
	if (( ASSUME_YES )); then
		echo "$q $(getMessageText $MSG_ANSWER_CHARS_YES | cut -c1)"
		answer="$(getMessageText $MSG_ANSWER_CHARS_YES)"
	elif [[ -t 0 ]]; then
		read -r -p "$q " answer
	else
		echo "$q"	# no terminal to ask, e.g. called by cron, so answer no
	fi
	logItem "Answer: $answer"

	answer="${answer:0:1}"
	[[ -n "$answer" && "$(getMessageText $MSG_ANSWER_CHARS_YES)" == *"$answer"* ]]
}

CALLING_USER="$(findUser)"

INVOCATIONPARMS=""			# save passed opts for logging
for (( i=1; i<=$#; i++ )); do
	p=${!i}
	INVOCATIONPARMS="$INVOCATIONPARMS $p"
done


MODE_SILENT=0
MODE_UNATTENDED=0
MODE_UNINSTALL=0
MODE_INSTALL=0
MODE_UPDATE=0 # force install
MODE_REVERT=0 # revert the package to the previous release and hold it
MODE_REVERT_MIGRATION=0 # restore the installation without apt the package replaced
MODE_VERSION=0 # install a version of the repository, held unless it's the latest release or beta
VERSION_TARGET="" # version of option -V
MODE_PRE_RELEASE=0 # install or update the most current pre-release of the package
MODE_REVERT_PRE_RELEASE=0 # revert a beta of the package to the current release
MODE_FIX=0 # install the newest fix of a branch for testing and hold it
FIX_BRANCH=""
MODE_MERGE=0 # merge the config template of the package into the config, called by postinst
MODE_FORCE_TIMER=0 # flag that option -t was used to override default behavior

USE_SYSTEMD=$SYSTEMD_DETECTED # use SYTEMD if detected


# used by the maintainer scripts of the package: prints a message in the system language, nothing else is done.
# Before the checks below, they write the log into the current directory, under dpkg that's /
if (( ! INCLUDE_ONLY )) && [[ $1 == "--package-message" ]]; then
	case "$2" in
		installed) getMessageText $MSG_PACKAGE_INSTALLED ;;
		updated) getMessageText $MSG_PACKAGE_UPDATED ;;
		migrated) getMessageText $MSG_PACKAGE_MIGRATED "$3" ;;
		*) exit 1 ;;
	esac
	exit 0
fi

CONFIG_PARSED=0

PACKAGE_MODE=0
if isPackageInstalled || isPackageConfiguring; then
	PACKAGE_MODE=1
fi

if isCrontabConfigInstalled; then # use cron if already installed
	USE_SYSTEMD=0
fi

if (( INCLUDE_ONLY )); then	# sourced by a test
	return 0
fi

if [[ $1 == "--version" ]]; then
	echo $GIT_CODEVERSION
	exit
fi

ASSUME_YES=0 # -y answers questions of the options with yes

while getopts "t:h?pfmMusSUiRyF:V:" opt; do
    case "$opt" in
	 h|\?)
       show_help
       exit 0
       ;;
    f) # ignored, kept for compatibility: the package index of the repository is updated on every call
       ;;
    i) MODE_INSTALL=1
		 MODE_UNATTENDED=1
       ;;
    U) MODE_UPDATE=1
		 MODE_UNATTENDED=1
		 ;;
    R) MODE_REVERT=1
		 MODE_UNATTENDED=1
		 ;;
    p) MODE_PRE_RELEASE=1
		 MODE_UNATTENDED=1
		 ;;
    S) MODE_REVERT_PRE_RELEASE=1
		 MODE_UNATTENDED=1
		 ;;
    F) MODE_FIX=1
		 FIX_BRANCH="$OPTARG"
		 MODE_UNATTENDED=1
		 ;;
    V) MODE_VERSION=1
		 VERSION_TARGET="$OPTARG"
		 MODE_UNATTENDED=1
		 ;;
    m) MODE_MERGE=1
		 MODE_UNATTENDED=1
		 ;;
    M) MODE_REVERT_MIGRATION=1
		 MODE_UNATTENDED=1
		 ;;
    u) # shellcheck disable=SC2034 # -u is the else branch of unattendedInstall
		 MODE_UNINSTALL=1
		 MODE_UNATTENDED=1
		 ;;
    y) ASSUME_YES=1
		 ;;
	s) MODE_SILENT=1
		;;

	 t) case $OPTARG in
			crond) USE_SYSTEMD=0
					MODE_FORCE_TIMER=1
				;;
			systemd) USE_SYSTEMD=1
					MODE_FORCE_TIMER=1
				;;
			*) echo "Invalid parameter$OPTARG for option -t"
				show_help
				exit 1
				;;
		 esac
		 ;;
	*)  echo "Unknown option $opt"
		 show_help
		 exit 1
		 ;;
    esac
done

shift $((OPTIND-1))

if (( $UID != 0 )); then
	t=$(getMessageText $MSG_LEVEL_MINIMAL $MSG_RUNASROOT "$0" "$INVOCATIONPARMS")
	echo "$t"
	exit 1
fi

trapWithArg cleanup SIGINT SIGTERM EXIT

writeToConsole $MSG_VERSION "$GIT_CODEVERSION"

# merge is called by postinst, maybe while raspiBackupConfig runs apt, so don't delete the log of that instance
(( MODE_MERGE )) && LOG_FILE="/tmp/${MYNAME}_merge.log"

rm $LOG_FILE &>/dev/null
logItem "$GIT_CODEVERSION"
sep="$(getMessageText $MSG_SENSITIVE_SEPARATOR)"
warn="$(getMessageText $MSG_SENSITIVE_WARNING)"
logItem "$sep"
logItem "$warn"
logItem "$sep"

logItem "whiptail version: $(whiptail -v)"
logItem "SYSTEMD_DETECTED: $SYSTEMD_DETECTED"

checkRequiredDirectories

if (( $MODE_UNATTENDED )); then
	unattendedInstall
else
	uiInstall
fi


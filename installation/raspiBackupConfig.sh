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

if [[ "$(ps --no-headers -o comm 1)" == "systemd" ]]; then
	: "${SYSTEMD_DETECTED:=1}" # just disable some code for debugging
else
	: "${SYSTEMD_DETECTED:=0}"
fi

: "${RASPIBACKUP_INSTALL_DEBUG:=0}" # just disable some code for debugging

MYSELF="$(basename "$(test -L "$0" && readlink "$0" || echo "$0")")"					# use linked script name if the link is used
MYNAME=${MYSELF%.*}
VERSION="0.7.4-m_972"		# the version of raspiBackup, build/scripts/makePackage.sh and publish.sh insert VERSION of raspiBackup.sh

[[ "${BASH_SOURCE[0]}" -ef "$0" ]]
INCLUDE_ONLY=$?				# 1: sourced by a test, only variables and functions are defined

if (( BASH_VERSINFO[0] < 4 || ( BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3 ) )); then
	echo "bash version 0.4.3 or beyond is required by $MYSELF" # nameref feature, declare -n var=$v
	exit 1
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

# shellcheck disable=SC2154 # $Date$ is substituted by publish.sh and build/scripts/makePackage.sh
GIT_DATE="$Date$"
GIT_DATE_ONLY=${GIT_DATE/: /}
GIT_DATE_ONLY=$(cut -f 2 -d ' ' <<<$GIT_DATE)
GIT_TIME_ONLY=$(cut -f 3 -d ' ' <<<$GIT_DATE)
# shellcheck disable=SC2154 # $Sha1$ is substituted by publish.sh and build/scripts/makePackage.sh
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
APT_LOCK_RETRY=15 # seconds between the checks of the locks, the user is told about each one. Short, the menu continues at most this long after apt is free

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

# Messages and menu texts, see raspiBackupConfig.messages: next to this script in the git repository, installed by the
# package into PACKAGE_TEMPLATES_DIR. publish.sh replaces everything between the markers with the contents of the file.
# BEGIN messages
MESSAGES_FILE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/raspiBackupConfig.messages"
[[ -f "$MESSAGES_FILE" ]] || MESSAGES_FILE="$PACKAGE_TEMPLATES_DIR/raspiBackupConfig.messages"
# shellcheck source=/dev/null
if ! source "$MESSAGES_FILE" 2>/dev/null; then	# there are no translated messages to report it
	echo "??? Missing $MESSAGES_FILE of Debian package $PACKAGE_NAME. $MYSELF doesn't work without it." >&2
	exit 1
fi
# END messages

declare -A MSG_HEADER=(['I']="---" ['W']="!!!" ['E']="???")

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

function check4InternetAvailable() {
	if (( ! RASPIBACKUP_INSTALL_DEBUG )); then
		writeToConsole $MSG_LEVEL_MINIMAL $MSG_CHECK_INTERNET_CONNECTION
		isInternetAvailable
		local rc=$?
		if (( rc != 0 )); then
			writeToConsole $MSG_LEVEL_MINIMAL $MSG_NO_INTERNET_CONNECTION_FOUND $rc
			exit 1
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

function isStartStopDefined() {
	[[ ! -z $CONFIG_STOPSERVICES  ]] && [[ "$CONFIG_STOPSERVICES" != "$IGNORE_START_STOP_CHAR" ]]
	return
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

function migration_revert_do() { # menu P5: asks, then restores the installation without apt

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
	sed -E -e 's/_/-/g' -e 's/-(beta|rc)/~\L\1/I' <<< "$1"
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
	{ packageVersions "$REPO_SUITE"; packageVersions "$REPO_PRE_RELEASE_SUITE"; } \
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

function package_version_option_execute() { # version - installs a version of the repository, used by option -V like update menu P6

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

function package_other_version_menu() { # update menu P6: select a version of the repository and install it

	logEntry

	local -a versions=() items=()
	local v note
	mapfile -t versions <<< "$PACKAGE_OTHER_VERSIONS"	# not empty, otherwise P6 isn't available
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

function preReleaseKind() { # debianVersion - beta or rc for a pre-release, empty for a release, same as in raspiBackup. There are no alphas
	[[ "$1" =~ ~(beta|rc) ]] && echo "${BASH_REMATCH[1]}"
}

function newestPreReleases() { # newerThan - newest beta and rc read from stdin which are newer than newerThan, newest first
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

function preReleaseName() { # debianVersion - beta or release candidate, used in the list of P6
	local kind
	kind="$(preReleaseKind "$1")"
	[[ "$kind" == rc ]] && kind="release candidate"
	echo "$kind"
}

function isPreReleaseVersion() { # debianVersion - pre-releases 0.7.5~beta1 and 0.7.5~rc1 are in suite prerelease, a fix of a branch like 0.7.5-m1+m972.1 isn't
	[[ "$1" =~ ~(beta|rc) ]]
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
	PACKAGE_VERSION_STABLE="$(packageVersions "$REPO_SUITE" | highestVersion)"
	PACKAGE_VERSION_PRE_RELEASE="$(packageVersions "$REPO_PRE_RELEASE_SUITE" | highestVersion)"
	PACKAGE_VERSION_PREVIOUS=""
	if ! isPreReleaseVersion "$PACKAGE_VERSION_INSTALLED"; then	# for a beta the previous release is the current release
		PACKAGE_VERSION_PREVIOUS="$(packageVersions "$REPO_SUITE" | highestVersion "$PACKAGE_VERSION_INSTALLED")"
	fi

	# versions offered by the update menu P1-P4 and options -U, -R, -p and -S, empty if not available
	local i="$PACKAGE_VERSION_INSTALLED"
	PACKAGE_OFFER_UPDATE="" PACKAGE_OFFER_PRE_RELEASE="" PACKAGE_OFFER_REVERT_PRE_RELEASE=""
	if [[ -n "$PACKAGE_VERSION_CANDIDATE" ]] && dpkg --compare-versions "$PACKAGE_VERSION_CANDIDATE" gt "$i"; then
		PACKAGE_OFFER_UPDATE="$PACKAGE_VERSION_CANDIDATE"
	fi
	# a fix of a branch is installed from a file, so the candidate of apt can be a beta: offer the newest release
	if isFixVersion "$i"; then
		PACKAGE_OFFER_UPDATE=""
		if [[ -n "$PACKAGE_VERSION_STABLE" ]] && dpkg --compare-versions "$PACKAGE_VERSION_STABLE" gt "$i"; then
			PACKAGE_OFFER_UPDATE="$PACKAGE_VERSION_STABLE"
		fi
	fi
	# P3 and -p offer the most current pre-release newer than the installed version and the latest release (rc > beta
	# of the same version). Pre-releases older than the latest release are outdated like
	# in raspiBackup
	local latestRelease
	PACKAGE_PRE_RELEASE_NEWER_THAN="$i"	# the installed version or the latest release, reported by -p without a pre-release
	latestRelease="$(packageVersions "$REPO_SUITE" | highestVersion)"
	if [[ -n "$latestRelease" ]] && dpkg --compare-versions "$latestRelease" gt "$i"; then
		PACKAGE_PRE_RELEASE_NEWER_THAN="$latestRelease"
	fi
	PACKAGE_OFFER_PRE_RELEASE="$(packageVersions "$REPO_PRE_RELEASE_SUITE" | newestPreReleases "$PACKAGE_PRE_RELEASE_NEWER_THAN" | head -n 1)"
	if isPreReleaseVersion "$i" && [[ -n "$PACKAGE_VERSION_STABLE" ]] && dpkg --compare-versions "$PACKAGE_VERSION_STABLE" lt "$i"; then
		PACKAGE_OFFER_REVERT_PRE_RELEASE="$PACKAGE_VERSION_STABLE"
	fi

	logItem "installed: $PACKAGE_VERSION_INSTALLED candidate: $PACKAGE_VERSION_CANDIDATE stable: $PACKAGE_VERSION_STABLE previous: $PACKAGE_VERSION_PREVIOUS pre-release: $PACKAGE_VERSION_PRE_RELEASE"
	logItem "offered update: $PACKAGE_OFFER_UPDATE pre-release: $PACKAGE_OFFER_PRE_RELEASE revert pre-release: $PACKAGE_OFFER_REVERT_PRE_RELEASE"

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
		if ! rm -f "${VAR_LIB_DIRECTORY:?}"/* &>>"$LOG_FILE"; then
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
	# the version of the package, e.g. 5.8.1~rc2, VERSION without package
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
			PACKAGE_OFFER_UPDATE PACKAGE_OFFER_PRE_RELEASE PACKAGE_OFFER_REVERT_PRE_RELEASE PACKAGE_OTHER_VERSIONS; do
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
	m5=()	# only after a migration of an installation without apt
	if isMigrationRevertible; then
		getMenuText $MENU_PACKAGE_REVERT_MIGRATION m5
		packageMenuItem m5 "$(legacyVersion)"
	fi
	getMenuText $MENU_PACKAGE_OTHER m6

	local s1="${m1[0]}"
	local s2="${m2[0]}"
	local s3="${m3[0]}"
	local s4="${m4[0]}"
	local s5="${m5[0]}"
	local s6="${m6[0]}"

	packageMenuItem m1 "$update"
	packageMenuItem m2 "$previous"
	packageMenuItem m3 "$preRelease"
	packageMenuItem m4 "$revertPreRelease"
	local others="$PACKAGE_OTHER_VERSIONS"
	[[ -z "$others" ]] && m6[1]="${m6[1]} $(getMessageText $MSG_PACKAGE_NOT_AVAILABLE)"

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
			"$s5") migration_revert_do ;;	# returns only if it isn't confirmed
			"$s6") [[ -z "$others" ]] && continue
				package_other_version_menu ;;
			*) whiptail --msgbox "Programm error: unrecognized option $FUN" $ROWS_MENU $WINDOW_COLS 1 ;;
		esac
		break	# versions changed or the version menu was left: back to the main menu like before
	done

	logExit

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
	# shellcheck disable=SC2034 # used by name in progressbar_do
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
		isLegacyInstalled || isMigrationRevertible || first_steps	# users of an installation without apt know raspiBackup already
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

function first_steps() { # for new users on the first invocation
	logEntry
	local a; a="$(getMessageText $MSG_FIRST_STEPS)"
	local t; t=$(center $WINDOW_COLS "$a")
	local tt; tt="$(getMessageText $TITLE_FIRST_STEPS)"
	local rows; rows=$(( $(wc -l <<< "$t") + 7 ))	# as high as the text needs: border, blank lines and button
	whiptail --msgbox "$t" --title "$tt" $rows $WINDOW_COLS 1
	logExit
}

function show_help() {
	echo $GIT_CODEVERSION
	# -f (ignored), -m (called by postinst), -s (menu without questions) and -t (timer) work, but aren't shown: only installation and versions
	echo "$MYSELF [-y] ( -F <branch> | -i | -M | -p | -R | -S | -u | -U | -V <version> )"
	echo "$MYSELF -h | --version"
	echo "-p: unattended install or update of the most current pre-release (release candidate or beta) of $RASPIBACKUP_NAME newer than the latest release with apt. Asks before changing a held release"
	echo "-F <branch>: unattended install of the newest fix of a fix branch for testing, e.g. -F m_972. It's held until it's reverted to the release with -R or updated to the release with the fix with -U"
	echo "-i: unattended install of $RASPIBACKUP_NAME with apt"
	echo "-h: display this help"
	echo "-M: revert the migration of $RASPIBACKUP_NAME installed without apt to the Debian package $PACKAGE_NAME: removes the package, its apt repository and $MYSELF and restores the former installation with its configuration, extensions and timer. Asks before"
	echo "-R: unattended revert of $RASPIBACKUP_NAME with apt to the previous release, which is held until it's updated with -U or the update menu. Asks before reverting a held release again"
	echo "-S: unattended revert of a pre-release (release candidate or beta) of $RASPIBACKUP_NAME with apt to the current release. Asks before changing a held release"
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


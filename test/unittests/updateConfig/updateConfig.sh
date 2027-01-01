#!/bin/bash

# Exercise the real merge function without loading system configuration or
# running the backup entry point. Network access and activation are stubbed.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RASPIBACKUP_SCRIPT=${RASPIBACKUP_SCRIPT:-"$SCRIPT_DIR/../../../raspiBackup.sh"}

# shellcheck disable=SC1090
source <(sed -n '/^function readConfigLines()/,/^}/p; /^function compareVersions()/,/^}/p; /^function updateConfig()/,/^}/p' "$RASPIBACKUP_SCRIPT")

logEntry() { logItem "--> ${FUNCNAME[1]}"; }
logExit() { logItem "<-- ${FUNCNAME[1]}"; }
logItem() { printf '%s\n' "$*" >> "$LOG_FILE"; }
writeToConsole() { :; }
extractVersionFromFile() { echo 0.1.11; }
downloadFile() { cp "$TEMPLATE_CONFIG" "$2" && echo 200; }
askYesNo() { return 1; }
exitError() { echo "Unexpected merge failure: $*" >&2; exit 1; }

# Supplying TEST_WORKDIR retains fixtures for inspection after a test run.
if [[ -z $TEST_WORKDIR ]]; then
	TEST_WORKDIR=$(mktemp -d) || exit 1
	trap 'rm -rf "$TEST_WORKDIR"' EXIT
fi
mkdir -p "$TEST_WORKDIR" || exit 1
error=0

check() {
	if ! "$@"; then
		echo "FAIL: $*" >&2
		error=1
	fi
}

merge() {
	local caseName=$1
	local caseDirectory="$TEST_WORKDIR/$caseName"
	mkdir -p "$caseDirectory" || exit 1
	ORIG_CONFIG="$caseDirectory/current.conf"
	NEW_CONFIG="$caseDirectory/new.conf"
	MERGED_CONFIG="$caseDirectory/merged.conf"
	BACKUP_CONFIG="$caseDirectory/current.conf.bak"
	LOG_FILE="$caseDirectory/merge.log"
	: > "$LOG_FILE" || exit 1
	CUSTOM_CONFIG_FILE=""
	ETC_CONFIG_FILE_VERSION=0.1.10
	VERSION_SCRIPT_CONFIG=0.1.11
	VERSION_CONFIG_VARNAME=VERSION_CONFIG
	VERSION=0.7.4.2
	LANGUAGE=EN
	UPDATE_CONFIG=1
	CONFIG_URL=unused
	NEW_OPTION_TRAILER='# NEW OPTION %s'
	DELETED_OPTION_TRAILER='# DELETED OPTION %s'
	TEMPLATE_CONFIG="$caseDirectory/template.conf"
	cat > "$ORIG_CONFIG"
	if [[ -n $TEMPLATE_SOURCE ]]; then
		cp "$TEMPLATE_SOURCE" "$TEMPLATE_CONFIG" || exit 1
	else
		cat > "$TEMPLATE_CONFIG" <<'CONFIG'
VERSION_CONFIG="0.1.11"
DEFAULT_EXCLUDE_LIST=""
DEFAULT_EXTENSIONS=""
DEFAULT_PATH=""
DEFAULT_CLONE_DEVICE=""
CONFIG
	fi
	updateConfig
	check bash -n "$MERGED_CONFIG"
}

merge multiline <<'CONFIG'
VERSION_CONFIG="0.1.10"
DEFAULT_EXCLUDE_LIST="\
--exclude='*.LOCK' \
--exclude='/var/log' \
--exclude='/var/www/example.mp3'"
DEFAULT_EXTENSIONS="mem temp disk healthcheck time"
DEFAULT_PATH='C:\backups\new'
DEFAULT_RESTORE_DEVICE=""
CONFIG

expected="--exclude='*.LOCK' --exclude='/var/log' --exclude='/var/www/example.mp3'"
check test "$(sed -n '/^DEFAULT_EXCLUDE_LIST=/,/^DEFAULT_EXTENSIONS=/p' "$MERGED_CONFIG")" = \
	"$(sed -n '/^DEFAULT_EXCLUDE_LIST=/,/^DEFAULT_EXTENSIONS=/p' "$ORIG_CONFIG")"
loaded=$(bash -c '. "$1" || exit; printf "%s\n%s\n%s\n%s" "$VERSION_CONFIG" "$DEFAULT_EXCLUDE_LIST" "$DEFAULT_EXTENSIONS" "$DEFAULT_PATH"' bash "$MERGED_CONFIG")
check test "$loaded" = "$(printf '0.1.11\n%s\nmem temp disk healthcheck time\n%s' "$expected" 'C:\backups\new')"
check grep -q '^# DEFAULT_RESTORE_DEVICE=' "$MERGED_CONFIG"
check grep -q '^DEFAULT_CLONE_DEVICE=""$' "$MERGED_CONFIG"
if grep -q '^# --exclude=' "$MERGED_CONFIG"; then
	echo 'FAIL: continuation lines reported as deleted options' >&2
	error=1
fi

# Keep indentation and inline comments. A continuation that looks like an
# assignment is part of the value, and removed options must be fully commented.
merge formatting <<'CONFIG'
VERSION_CONFIG="0.1.10"
DEFAULT_EXCLUDE_LIST="\
  --exclude='/var/log' \
	--exclude='a=b'" # local exclusions
DEFAULT_EXTENSIONS="\
DEFAULT_PATH=inside"
DEFAULT_PATH="/backup"
DEFAULT_RESTORE_DEVICE="\
  /dev/old"
CONFIG
# Both readers must log separately from their NUL-delimited output.
check test "$(grep -c '^--> readConfigLines$' "$LOG_FILE")" = 2
check test "$(grep -c '^<-- readConfigLines$' "$LOG_FILE")" = 2
check test "$(grep -A2 '^Using old option: DEFAULT_EXCLUDE_LIST=' "$LOG_FILE")" = \
	"Using old option: $(sed -n '/^DEFAULT_EXCLUDE_LIST=/,/# local exclusions$/p' "$ORIG_CONFIG")"
check grep -Fxq 'Adding new option: DEFAULT_CLONE_DEVICE' "$LOG_FILE"
check test "$(grep -A1 '^Commenting out old option: DEFAULT_RESTORE_DEVICE=' "$LOG_FILE")" = \
	"Commenting out old option: $(sed -n '/^DEFAULT_RESTORE_DEVICE=/,$p' "$ORIG_CONFIG")"

check diff -u - "$MERGED_CONFIG" <<'CONFIG'
VERSION_CONFIG="0.1.11"
DEFAULT_EXCLUDE_LIST="\
  --exclude='/var/log' \
	--exclude='a=b'" # local exclusions
DEFAULT_EXTENSIONS="\
DEFAULT_PATH=inside"
DEFAULT_PATH="/backup"
# NEW OPTION "0.1.11"
DEFAULT_CLONE_DEVICE=""

# DELETED OPTION "0.1.11"
# DEFAULT_RESTORE_DEVICE="\
#   /dev/old"
CONFIG

merge singleline <<'CONFIG'
VERSION_CONFIG="0.1.10"
DEFAULT_EXCLUDE_LIST="--exclude='/var/log'"
DEFAULT_EXTENSIONS="mem temp"
DEFAULT_PATH="C:\\backups\\"
CONFIG
loaded=$(bash -c '. "$1" || exit; printf "%s\n%s" "$DEFAULT_EXCLUDE_LIST" "$DEFAULT_PATH"' bash "$MERGED_CONFIG")
check test "$loaded" = "$(printf '%s\n%s' "--exclude='/var/log'" 'C:\backups\')"

# A comment's trailing backslash must not consume the following assignment.
merge comment <<'CONFIG'
VERSION_CONFIG="0.1.10"
# Preserve this comment \
DEFAULT_EXCLUDE_LIST="--exclude='/var/log'"
DEFAULT_EXTENSIONS="mem temp"
DEFAULT_PATH=""
CONFIG
check grep -q '^DEFAULT_EXCLUDE_LIST="--exclude=' "$MERGED_CONFIG"

merge inlinecomment <<'CONFIG'
VERSION_CONFIG="0.1.10"
DEFAULT_EXCLUDE_LIST="--exclude='/var/log'" # Keep this comment \
DEFAULT_EXTENSIONS="mem temp"
DEFAULT_PATH=""
CONFIG
loaded=$(bash -c '. "$1" || exit; printf "%s" "$DEFAULT_EXTENSIONS"' bash "$MERGED_CONFIG")
check test "$loaded" = 'mem temp'

merge escapedterminal <<'CONFIG'
VERSION_CONFIG="0.1.10"
DEFAULT_EXCLUDE_LIST=""
DEFAULT_EXTENSIONS="mem temp"
DEFAULT_PATH=C:\\
CONFIG
loaded=$(bash -c '. "$1" || exit; printf "%s\n%s" "$DEFAULT_PATH" "$DEFAULT_EXTENSIONS"' bash "$MERGED_CONFIG")
check test "$loaded" = "$(printf '%s\n%s' 'C:\' 'mem temp')"

TEMPLATE_SOURCE="$TEST_WORKDIR/multiline-template.conf"
cat > "$TEMPLATE_SOURCE" <<'CONFIG'
VERSION_CONFIG="0.1.11"
DEFAULT_EXCLUDE_LIST=""
DEFAULT_EXTENSIONS=""
DEFAULT_PATH=""
DEFAULT_NEW_LIST="\
first \
second"
CONFIG
merge newmultiline <<'CONFIG'
VERSION_CONFIG="0.1.10"
DEFAULT_EXCLUDE_LIST="--exclude='/var/log'"
DEFAULT_EXTENSIONS="mem temp"
DEFAULT_PATH=""
CONFIG
loaded=$(bash -c '. "$1" || exit; printf "%s" "$DEFAULT_NEW_LIST"' bash "$MERGED_CONFIG")
check test "$loaded" = 'first second'
check test "$(sed -n '/^DEFAULT_NEW_LIST=/,$p' "$MERGED_CONFIG")" = \
	"$(sed -n '/^DEFAULT_NEW_LIST=/,$p' "$TEMPLATE_SOURCE")"
TEMPLATE_SOURCE=""

# Reading and merging a value must not execute its command substitution.
merge unevaluated <<CONFIG
VERSION_CONFIG="0.1.10"
DEFAULT_EXCLUDE_LIST="\\
\$(touch '$TEST_WORKDIR/executed')"
DEFAULT_EXTENSIONS="mem temp"
DEFAULT_PATH=""
CONFIG
check test ! -e "$TEST_WORKDIR/executed"
check grep -Fq "\$(touch '$TEST_WORKDIR/executed')" "$MERGED_CONFIG"

if (( error )); then
	echo 'Configuration merge tests failed'
	exit 1
fi
echo 'Configuration merge tests passed'

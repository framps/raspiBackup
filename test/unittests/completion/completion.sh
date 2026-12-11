#!/bin/bash
#
# Unittest of the bash completions of raspiBackup and raspiBackupConfig (installation/completion): the options and values
# offered have to be the ones the scripts accept. The expected options are read from the scripts, so a new, removed or
# changed option fails this test until the completion is updated as well.
#
# raspiBackup: the case labels of the option parser and the options handled before it (-h, --help, --version).
#   Options which only report that they aren't supported any more (UNSUPPORTED_OPTION) mustn't be offered, toggles
#   (labels with [+-]) are offered with + and -, options with a parameter (shift 2) complete their parameter.
#   The values offered for parameters are compared with the constants of raspiBackup.sh.
# raspiBackupConfig: the options of show_help, which have to be in getopts. Options of getopts which aren't in the
#   help have to be named in the comment of show_help. The modes (options setting MODE_UNATTENDED) exclude each other,
#   only the first one is offered.
#
# No root needed: the completion functions only read COMP_WORDS and COMP_CWORD and write COMPREPLY.
#

ROOT=../../..
RASPIBACKUP="$ROOT/raspiBackup.sh"
RASPIBACKUP_CONFIG="$ROOT/installation/raspiBackupConfig.sh"
COMPLETION_RASPIBACKUP="$ROOT/installation/completion/raspiBackup"
COMPLETION_RASPIBACKUP_CONFIG="$ROOT/installation/completion/raspiBackupConfig"

# internal options of raspiBackup which aren't offered: sourcing by tests and regression tests
INTERNAL_OPTIONS="--include -Z"

error=0
checks=0

# constants of raspiBackup for the values of option parameters. Sourced in a subshell: raspiBackup sets traps and
# defines a lot of functions
eval "$(
	# shellcheck source=../../../raspiBackup.sh
	source "$RASPIBACKUP" > /dev/null 2>&1
	# shellcheck disable=SC2154 # assigned by raspiBackup.sh
	declare -p BACKUPTYPE_DD BACKUPTYPE_DDZ BACKUPTYPE_TAR BACKUPTYPE_TGZ BACKUPTYPE_RSYNC SUPPORTED_LANGUAGES LOG_LEVELs \
		LOG_OUTPUTs MSG_LEVELs SUPPORTED_MAIL_PROGRAMS SUPPORTED_EMAIL_COLORING COLORING_CONSOLE COLORING_MAIL \
		TAR_COMPRESSION_TOOLS_SUPPORTED
)"
[[ -z "${BACKUPTYPE_DD:-}" ]] && { echo "Error: constants of raspiBackup not found"; exit 1; }

# shellcheck source=../../../installation/completion/raspiBackup
source "$COMPLETION_RASPIBACKUP"
# shellcheck source=../../../installation/completion/raspiBackupConfig
source "$COMPLETION_RASPIBACKUP_CONFIG"
unset -f _init_completion	# without bash-completion, the same in every environment

# --- helpers

fail() {
	echo "Error: $*"
	error=1
}

words() { # text - the words sorted and unique, separated by blanks
	tr -s ' \n\t' '\n' <<< "$1" | grep -v '^$' | sort -u | xargs
}

offered() { # command words... - the words the completion offers for the last word
	COMP_WORDS=("$@")
	COMP_CWORD=$(( $# - 1 ))
	COMPREPLY=()
	"_$1"
	printf '%s\n' "${COMPREPLY[@]}" | words "$(cat)"
}

sameWords() { # description expected actual - lists the missing and the superfluous words
	local missing superfluous
	(( checks++ ))
	missing="$(comm -23 <(words "$2" | tr ' ' '\n') <(words "$3" | tr ' ' '\n') | xargs)"
	superfluous="$(comm -13 <(words "$2" | tr ' ' '\n') <(words "$3" | tr ' ' '\n') | xargs)"
	if [[ -n "$missing$superfluous" ]]; then
		fail "$1:${missing:+ missing: $missing.}${superfluous:+ not supported: $superfluous.}"
	fi
}

contains() { # word words
	[[ " $2 " == *" $1 "* ]]
}

# --- raspiBackup

# option kind of every case label of the option parser (the loop after the options are restored for the second pass):
# <option> toggle|parameter|flag|unsupported
raspiBackupOptions() {
	awk '
		function flush(   n, a, i, o, toggle, kind) {
			if (label == "") return
			n = split(label, a, "|")
			toggle = 0
			for (i = 1; i <= n; i++) if (a[i] ~ /\[/) toggle = 1
			kind = body ~ /UNSUPPORTED_OPTION=/ ? "unsupported" : toggle ? "toggle" : body ~ /shift 2/ ? "parameter" : "flag"
			for (i = 1; i <= n; i++) {
				o = a[i]
				if (o ~ /[[*]/ || o == "--") continue	# o[-+], -*|+* (unknown option), -- (end of options)
				print o, kind
			}
			label = ""
		}
		/^set -- "\$\{ARG_BAK\[@\]\}"/ { second = 1; next }
		second && /^while / { parser = 1; next }
		parser && /^done/ { flush(); exit }
		parser && /^[ \t]+[-+][^ \t]*\)/ { flush(); label = $1; sub(/\).*/, "", label); body = $0; sub(/^[^)]*\)/, "", body); next }	# -f) shift 2
		parser { body = body $0 "\n" }
	' "$RASPIBACKUP"
}

options="$(raspiBackupOptions)"
[[ -z "$options" ]] && { echo "Error: option parser of raspiBackup not found"; exit 1; }

optionsOfKind() { # kind...
	local k pattern=""
	for k in "$@"; do pattern+="${pattern:+|}$k"; done
	awk -v p="^($pattern)\$" '$2 ~ p { print $1 }' <<< "$options" | words "$(cat)"
}

# -h, --help and --version are handled before the option parser, -? isn't offered (pattern character)
early="$(grep -m1 'containsElement "-h"' "$RASPIBACKUP" | grep -o -E 'containsElement "[^"]+"' | sed -E 's/containsElement "(.*)"/\1/' | grep -vxF -- '-?' | xargs)"
[[ -z "$early" ]] && fail "options handled before the option parser of raspiBackup not found"

for o in $INTERNAL_OPTIONS; do
	(( checks++ ))
	awk '{ print $1 }' <<< "$options" | grep -qxF -- "$o" || fail "internal option $o isn't an option of raspiBackup any more, remove it from INTERNAL_OPTIONS"
done

supported="$(words "$(optionsOfKind toggle parameter flag) $early")"
for o in $INTERNAL_OPTIONS; do
	supported="$(words "$(tr ' ' '\n' <<< "$supported" | grep -vxF -- "$o")")"
done

# all options offered, also no unsupported ones
sameWords "raspiBackup: options offered" "$supported" "$(offered raspiBackup -) $(offered raspiBackup --)"

# toggles with + and -, other options without
for o in $(optionsOfKind toggle); do
	contains "$o" "$INTERNAL_OPTIONS" && continue
	(( checks++ ))
	actual="$(offered raspiBackup "$o")"
	[[ "$actual" == "$(words "$o $o+ $o-")" ]] || fail "raspiBackup: toggle $o offered as '$actual' instead of '$o $o+ $o-'"
done
for o in $(optionsOfKind parameter flag); do
	contains "$o" "$INTERNAL_OPTIONS" && continue
	(( checks++ ))
	contains "$o+" "$(offered raspiBackup "$o")" && fail "raspiBackup: $o isn't a toggle, but offered with + and -"
done

# options with a parameter: the completion has to handle their parameter (case "$prev")
completionParameters="$(sed -n '/^_raspiBackup()/,/^}/p' "$COMPLETION_RASPIBACKUP" \
	| sed -n '/case "\$prev" in/,/esac/p' | sed -e ':a' -e '/\\$/{N;s/\\\n[[:space:]]*//;ba' -e '}' | grep -o -E '^[[:space:]]+[-|a-zA-Z_\\[:space:]]+\)' | tr -d ' \t\\)' | tr '|' ' ')"
sameWords "raspiBackup: options with a parameter" "$(optionsOfKind parameter)" "$completionParameters"

# values of parameters
sameWords "raspiBackup -t: backup types" "$BACKUPTYPE_DD $BACKUPTYPE_DDZ $BACKUPTYPE_TAR $BACKUPTYPE_TGZ $BACKUPTYPE_RSYNC" "$(offered raspiBackup -t '')"
sameWords "raspiBackup -G: languages" "${SUPPORTED_LANGUAGES[*]}" "$(offered raspiBackup -G '')"
sameWords "raspiBackup -l: log levels" "${LOG_LEVELs[*],,}" "$(offered raspiBackup -l '')"
sameWords "raspiBackup -L: log outputs" "${LOG_OUTPUTs[*],,}" "$(offered raspiBackup -L '')"
sameWords "raspiBackup -m: message levels" "${MSG_LEVELs[*],,}" "$(offered raspiBackup -m '')"
sameWords "raspiBackup -s: mail programs" "${SUPPORTED_MAIL_PROGRAMS//,/ }" "$(offered raspiBackup -s '')"
sameWords "raspiBackup --eMailColoring" "${SUPPORTED_EMAIL_COLORING//,/ }" "$(offered raspiBackup --eMailColoring '')"
sameWords "raspiBackup --coloring" "$COLORING_CONSOLE $COLORING_MAIL $COLORING_CONSOLE$COLORING_MAIL" "$(offered raspiBackup --coloring '')"
for o in --tarCompressionTool --tct; do
	sameWords "raspiBackup $o: compression tools" "${TAR_COMPRESSION_TOOLS_SUPPORTED[*]}" "$(offered raspiBackup "$o" '')"
done

# --- raspiBackupConfig

getoptsString="$(grep -m1 -o -E 'while getopts "[^"]+"' "$RASPIBACKUP_CONFIG" | sed -E 's/.*"(.*)"/\1/')"
[[ -z "$getoptsString" ]] && { echo "Error: getopts of raspiBackupConfig not found"; exit 1; }
getoptsOptions="$(grep -o -E '[a-zA-Z]' <<< "$getoptsString" | sed 's/^/-/' | xargs)"
getoptsParameters="$(grep -o -E '[a-zA-Z]:' <<< "$getoptsString" | sed -E 's/^(.):$/-\1/' | xargs)"

showHelp="$(sed -n '/^function show_help()/,/^}/p' "$RASPIBACKUP_CONFIG")"
helpOptions="$(grep -o -E '^[[:space:]]*echo "(-[a-zA-Z]|--[a-z]+)' <<< "$showHelp" | sed -E 's/.*echo "//' | xargs)"
hiddenOptions="$(grep "aren't shown" <<< "$showHelp" | grep -o -E '(^|[[:space:](])-[a-zA-Z]\b' | tr -d ' (' | xargs)"

for o in $helpOptions; do
	[[ "$o" == --* ]] && continue
	(( checks++ ))
	contains "$o" "$getoptsOptions" || fail "raspiBackupConfig: $o is in the help, but not in getopts"
done
for o in $getoptsOptions; do
	(( checks++ ))
	contains "$o" "$helpOptions $hiddenOptions" || fail "raspiBackupConfig: $o of getopts is neither in the help nor named as not shown in the comment of show_help"
done

sameWords "raspiBackupConfig: options offered" "$helpOptions" "$(offered raspiBackupConfig -)"

# modes: the options which set MODE_UNATTENDED, offered only if no mode was given yet, also combined like -yU
unattended="$(sed -n '/while getopts/,/^done/p' "$RASPIBACKUP_CONFIG" | awk '
	/^[[:space:]]*[a-zA-Z]\)/ { label = $1; sub(/\).*/, "", label) }
	/MODE_UNATTENDED=1/ && label != "" { print "-" label }' | xargs)"
modes=""
for o in $unattended; do
	contains "$o" "$helpOptions" && modes+=" $o"
done
modes="$(words "$modes")"
[[ -z "$modes" ]] && fail "raspiBackupConfig: no modes found"

sameWords "raspiBackupConfig: modes offered after -y" "$modes" "$(tr ' ' '\n' <<< "$(offered raspiBackupConfig -y -)" | grep -vxE -- '-h|-y|--version')"
for m in $modes; do
	for given in "$m" "-y${m#-}"; do
		(( checks++ ))
		actual="$(offered raspiBackupConfig "$given" -)"
		for o in $modes; do
			contains "$o" "$actual" && { fail "raspiBackupConfig: mode $o offered after $given"; break; }
		done
	done
done

# options with a parameter: the completion has to handle their parameter ("$prev" == "-X")
documentedParameters=""
for o in $getoptsParameters; do
	contains "$o" "$helpOptions" && documentedParameters+=" $o"
done
completionParameters="$(grep -o -E '"\$prev" == "-[a-zA-Z]"' "$COMPLETION_RASPIBACKUP_CONFIG" | grep -o -E -- '-[a-zA-Z]' | xargs)"
sameWords "raspiBackupConfig: options with a parameter" "$documentedParameters" "$completionParameters"

(( error )) || echo "completion o.k. ($checks checks)"
exit $error

#!/bin/bash
#
# Unittest of reportPackageNews: updates and pre-releases reported from the apt repository.
# apt-cache, apt-mark and dpkg-query are replaced by stubs, so neither root nor a repository is needed.
# A version with a severe bug is removed from the repository (build/publishRepo.sh --remove): the installed version is
# deprecated if STABLE and PRE_RELEASE don't list it.
#

# the variables set here are used by the functions of raspiBackup
# shellcheck disable=SC2034
source ../../../raspiBackup.sh

REGRESSION_TEST=1	# don't refresh the package index
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
VAR_LIB_DIRECTORY="$TMP/varlib"
LOG_FILE="$TMP/log"

error=0

# --- stubs

INSTALLED=""		# installed version, empty: package not installed
HELD=0
STABLE=""			# versions in suite stable
PRE_RELEASE=""				# versions in suite prerelease
CANDIDATE=""		# version 'apt upgrade' installs
MESSAGES=()			# messages written: <msgnumber> <args>

dpkg-query() {
	case "$*" in
		*Status*) [[ -n "$INSTALLED" ]] && { (( HELD )) && echo -n "hold ok installed" || echo -n "install ok installed"; } ;;
		*) echo -n "$INSTALLED" ;;
	esac
}
apt-mark() { (( HELD )) && echo "$PACKAGE_NAME"; }
apt-cache() {
	local v
	case "$1" in
		madison)
			for v in $STABLE; do echo " $PACKAGE_NAME | $v | https://example.invalid/raspiBackup stable/main all Packages"; done
			for v in $PRE_RELEASE; do echo " $PACKAGE_NAME | $v | https://example.invalid/raspiBackup prerelease/main all Packages"; done
			;;
		policy)
			echo "$PACKAGE_NAME:"
			echo "  Installed: $INSTALLED"
			echo "  Candidate: ${CANDIDATE:-$INSTALLED}"
			;;
	esac
}
writeToConsole() { shift; [[ "$1" == "$MSG_VISIT_VERSION_HISTORY_PAGE" ]] || MESSAGES+=("$*"); }

# --- helpers

check() { # description expectedMessages... - runs reportPackageNews with a fresh reminder
	local description="$1" expected actual
	shift
	rm -rf "$VAR_LIB_DIRECTORY"
	MESSAGES=()
	reportPackageNews
	expected="$(printf '%s|' "$@")"
	actual="$(printf '%s|' "${MESSAGES[@]}")"
	if [[ "$expected" != "$actual" ]]; then
		echo "Error: $description"
		echo "       expected: $expected"
		echo "       actual:   $actual"
		error=1
	fi
}

checkDeprecated() { # description expected - expected: the installed version if it's deprecated, empty if not
	local actual=""
	isVersionDeprecated "$INSTALLED" && actual="$INSTALLED"
	if [[ "$actual" != "$2" ]]; then
		echo "Error: $1"
		echo "       expected deprecated: '$2'"
		echo "       actual deprecated:   '$actual'"
		error=1
	fi
}

U=$MSG_NEW_VERSION_AVAILABLE
I=$MSG_NEW_PACKAGE_VERSION_INSTALL
B=$MSG_PRE_RELEASE_AVAILABLE

# --- releases and hotfixes

INSTALLED="0.7.5"; HELD=0; STABLE="0.7.4 0.7.5"; PRE_RELEASE=""; CANDIDATE="0.7.5"
check "latest release installed"
checkDeprecated "latest release isn't deprecated" ""

STABLE="0.7.4 0.7.5 0.7.5-m1"; CANDIDATE="0.7.5-m1"
check "hotfix" "$U 0.7.5-m1 0.7.5"

STABLE="0.7.4 0.7.5 0.7.5-m1 0.7.6"; CANDIDATE="0.7.6"
check "release" "$U 0.7.6 0.7.5"

STABLE="0.7.4 0.7.5 0.7.5-m1"; CANDIDATE="0.7.5-m1"
check "removed release isn't reported, apt installs the hotfix" "$U 0.7.5-m1 0.7.5"

STABLE="0.7.4 0.7.5"; CANDIDATE="0.7.5"
check "all newer versions removed"

INSTALLED="0.7.4"; HELD=1; STABLE="0.7.4 0.7.5"; CANDIDATE="0.7.5"
check "held release" "$I 0.7.5 0.7.4"
HELD=0

# --- individual fix

INSTALLED="0.7.5-m1+m972.1"; STABLE="0.7.5"; PRE_RELEASE="0.7.6~beta1"; CANDIDATE="0.7.5-m1+m972.1"
check "individual fix newer than repository, beta announced" "$B 0.7.6~beta1"
checkDeprecated "individual fix isn't in a suite, it isn't deprecated" ""

STABLE="0.7.5 0.7.5-m1 0.7.5-m2"; PRE_RELEASE=""; CANDIDATE="0.7.5-m2"
check "individual fix replaced by hotfix" "$U 0.7.5-m2 0.7.5-m1+m972.1"

# --- betas

INSTALLED="0.7.5"; STABLE="0.7.5"; PRE_RELEASE="0.7.6~beta1"; CANDIDATE="0.7.5"
check "beta announced" "$B 0.7.6~beta1"

PRE_RELEASE=""
check "removed beta isn't announced"
PRE_RELEASE="0.7.6~beta1"

STABLE="0.7.5 0.7.6"; PRE_RELEASE="0.7.6~beta1"; CANDIDATE="0.7.6"
check "beta older than release isn't announced" "$U 0.7.6 0.7.5"

INSTALLED="0.7.6~beta1"; STABLE="0.7.5"; PRE_RELEASE="0.7.6~beta1 0.7.6~beta2"; CANDIDATE="0.7.6~beta2"
check "beta tester gets newer beta" "$U 0.7.6~beta2 0.7.6~beta1"

PRE_RELEASE="0.7.6~beta1"; CANDIDATE="0.7.6~beta1"
check "beta tester: removed beta ignored"
checkDeprecated "beta in the repository isn't deprecated" ""
PRE_RELEASE="0.7.6~beta1 0.7.6~beta2"

INSTALLED="0.7.6~beta2"; STABLE="0.7.5 0.7.6"; CANDIDATE="0.7.6"
check "beta tester gets release" "$U 0.7.6 0.7.6~beta2"

# --- release candidates: betas are reported to everybody, rcs to users of a pre-release. There are no alphas, a beta is the
#     first pre-release

INSTALLED="0.7.5"; STABLE="0.7.5"; PRE_RELEASE="0.7.6~rc1"; CANDIDATE="0.7.5"
check "rc isn't announced to users of a release"

PRE_RELEASE="0.7.6~alpha1"
check "alpha isn't a pre-release, not announced to users of a release"

PRE_RELEASE="0.7.6~beta1 0.7.6~rc1"
check "beta isn't announced if a newer rc exists"

INSTALLED="0.7.6~beta1"; PRE_RELEASE="0.7.6~beta1 0.7.6~rc1"; CANDIDATE="0.7.6~rc1"
check "beta tester gets rc" "$U 0.7.6~rc1 0.7.6~beta1"

INSTALLED="0.7.6~rc1"; PRE_RELEASE="0.7.6~rc1 0.7.6~rc2"; CANDIDATE="0.7.6~rc2"
check "rc tester gets newer rc" "$U 0.7.6~rc2 0.7.6~rc1"

INSTALLED="0.7.6~rc2"; STABLE="0.7.5 0.7.6"; PRE_RELEASE="0.7.6~rc1 0.7.6~rc2"; CANDIDATE="0.7.6"
check "rc tester gets release" "$U 0.7.6 0.7.6~rc2"

# --- deprecated installed version without a newer version: revert offered like raspiBackupConfig

checkRevert() { # description expectedVersion expectedOption expectedMenu
	if [[ "$PACKAGE_REVERT_VERSION $PACKAGE_REVERT_OPTION $PACKAGE_REVERT_MENU" != "$2 $3 $4" ]]; then
		echo "Error: $1"
		echo "       expected: $2 $3 $4"
		echo "       actual:   $PACKAGE_REVERT_VERSION $PACKAGE_REVERT_OPTION $PACKAGE_REVERT_MENU"
		error=1
	fi
}

INSTALLED="0.7.6"; STABLE="0.7.4 0.7.5"; PRE_RELEASE=""; CANDIDATE="0.7.6"
check "removed release without newer version"
checkDeprecated "removed release is deprecated" "0.7.6"
checkRevert "removed release is reverted to the previous release" 0.7.5 -R P2

INSTALLED="0.7.7~beta1"; STABLE="0.7.5"; PRE_RELEASE=""; CANDIDATE="0.7.7~beta1"
check "removed beta without newer version"
checkDeprecated "removed beta without a release is deprecated" "0.7.7~beta1"
checkRevert "removed beta is reverted to the latest release in the repository" 0.7.5 -S P4

INSTALLED="0.7.6"; STABLE="0.7.5 0.7.7"; PRE_RELEASE=""; CANDIDATE="0.7.7"
check "removed release with newer version is updated" "$U 0.7.7 0.7.6"
checkDeprecated "removed release with newer version is deprecated" "0.7.6"
checkRevert "no revert if there is an update" "" "" ""

INSTALLED="0.7.6"; STABLE=""; PRE_RELEASE=""; CANDIDATE="0.7.6"
check "package index lists no version"
checkDeprecated "nothing is deprecated if the package index lists no version, e.g. it was never updated" ""

# --- minor fixes (DEB_REVISION) of the installed version aren't reported

INSTALLED="5.8.2"; STABLE="5.8.2 5.8.2-1"; PRE_RELEASE=""; CANDIDATE="5.8.2-1"
check "minor fix not reported"

INSTALLED="5.8.2-1"; STABLE="5.8.2 5.8.2-1 5.8.2-2"; CANDIDATE="5.8.2-2"
check "next minor fix not reported"

INSTALLED="5.8.2-m1"; STABLE="5.8.2 5.8.2-m1 5.8.2-m1-1"; CANDIDATE="5.8.2-m1-1"
check "minor fix of hotfix not reported"

INSTALLED="5.8.1"; STABLE="5.8.1 5.8.2 5.8.2-1"; CANDIDATE="5.8.2-1"
check "older release gets latest minor fix" "$U 5.8.2-1 5.8.1"

INSTALLED="5.8.2-1"; STABLE="5.8.2 5.8.2-1 5.8.2-m1"; CANDIDATE="5.8.2-m1"
check "hotfix after minor fix reported" "$U 5.8.2-m1 5.8.2-1"

INSTALLED="5.8.2"; STABLE="5.8.2-1"; CANDIDATE="5.8.2-1"
check "minor fix reported if installed version was removed" "$U 5.8.2-1 5.8.2"

INSTALLED="5.8.3~beta1"; STABLE="5.8.2"; PRE_RELEASE="5.8.3~beta1 5.8.3~beta1-1"; CANDIDATE="5.8.2"
check "beta tester: minor fix of beta not reported"

# --- reminder: reported UPDATE_REMINDER_MAX times per version

INSTALLED="0.7.5"; STABLE="0.7.5 0.7.6"; PRE_RELEASE=""; CANDIDATE="0.7.6"
rm -rf "$VAR_LIB_DIRECTORY"
count=0
for (( i=0; i < UPDATE_REMINDER_MAX + 2; i++ )); do
	MESSAGES=()
	reportPackageNews
	(( ${#MESSAGES[@]} )) && (( count++ ))
done
if (( count != UPDATE_REMINDER_MAX )); then
	echo "Error: update reported $count times instead of $UPDATE_REMINDER_MAX"
	error=1
fi
STABLE="0.7.5 0.7.6 0.7.7"; CANDIDATE="0.7.7"; MESSAGES=()
reportPackageNews
if [[ "${MESSAGES[*]}" != "$U 0.7.7 0.7.5" ]]; then
	echo "Error: new version doesn't reset the reminder: ${MESSAGES[*]}"
	error=1
fi

# --- a release is reported to users of a pre-release every run, a newer pre-release at most UPDATE_REMINDER_MAX times

reportedRuns() { # expected message - number of runs of UPDATE_REMINDER_MAX + 2 which report the message
	local runs=0 i m
	rm -rf "$VAR_LIB_DIRECTORY"
	for (( i=0; i < UPDATE_REMINDER_MAX + 2; i++ )); do
		MESSAGES=()
		reportPackageNews
		for m in "${MESSAGES[@]}"; do
			[[ "$m" == "$1" ]] && (( runs++ ))
		done
	done
	echo "$runs"
}
checkRuns() { # description expectedRuns message
	local runs
	runs="$(reportedRuns "$3")"
	if (( runs != $2 )); then
		echo "Error: $1: reported $runs times instead of $2"
		error=1
	fi
}

INSTALLED="0.7.6~rc1"; STABLE="0.7.5 0.7.6"; PRE_RELEASE="0.7.6~rc1"; CANDIDATE="0.7.6"
checkRuns "release to rc tester" $(( UPDATE_REMINDER_MAX + 2 )) "$U 0.7.6 0.7.6~rc1"
INSTALLED="0.7.6~beta1"; PRE_RELEASE="0.7.6~beta1"
checkRuns "release to beta tester" $(( UPDATE_REMINDER_MAX + 2 )) "$U 0.7.6 0.7.6~beta1"
PRE_RELEASE=""
checkRuns "release to user of a beta removed from the repository" $(( UPDATE_REMINDER_MAX + 2 )) "$U 0.7.6 0.7.6~beta1"
checkDeprecated "beta removed after its release isn't deprecated" ""
STABLE="0.7.5"; PRE_RELEASE="0.7.6~beta1 0.7.6~beta2"; CANDIDATE="0.7.6~beta2"
checkRuns "newer beta to beta tester" "$UPDATE_REMINDER_MAX" "$U 0.7.6~beta2 0.7.6~beta1"
INSTALLED="0.7.6~rc1"; PRE_RELEASE="0.7.6~rc1 0.7.6~rc2"; CANDIDATE="0.7.6~rc2"
checkRuns "newer rc to rc tester" "$UPDATE_REMINDER_MAX" "$U 0.7.6~rc2 0.7.6~rc1"

# --- reminder of a beta for users of a release: UPDATE_REMINDER_MAX times, counted apart from the update

INSTALLED="0.7.5"; STABLE="0.7.5 0.7.6"; PRE_RELEASE="0.7.7~beta1"; CANDIDATE="0.7.6"
rm -rf "$VAR_LIB_DIRECTORY"
updates=0; betas=0
for (( i=0; i < UPDATE_REMINDER_MAX + 2; i++ )); do
	MESSAGES=()
	reportPackageNews
	for m in "${MESSAGES[@]}"; do
		[[ "$m" == "$U 0.7.6 0.7.5" ]] && (( updates++ ))
		[[ "$m" == "$B 0.7.7~beta1" ]] && (( betas++ ))
	done
done
if (( updates != UPDATE_REMINDER_MAX || betas != UPDATE_REMINDER_MAX )); then
	echo "Error: update reported $updates times, beta $betas times instead of $UPDATE_REMINDER_MAX each"
	error=1
fi
PRE_RELEASE="0.7.7~beta1 0.7.7~beta2"; MESSAGES=()
reportPackageNews
if [[ "${MESSAGES[*]}" != "$B 0.7.7~beta2" ]]; then
	echo "Error: new beta doesn't reset the reminder: ${MESSAGES[*]}"
	error=1
fi

# --- isVersionDeprecated of the package: only the installed version, if it was removed from the repository

INSTALLED="0.7.5"; STABLE="0.7.4 0.7.6"; PRE_RELEASE=""; CANDIDATE="0.7.6"; DEPRECATED_PROPERTY=""; SKIP_DEPRECATED=""
check "removed installed version: update reported" "$U 0.7.6 0.7.5"
isVersionDeprecated "0.7.5" || { echo "Error: removed installed version 0.7.5 not deprecated"; error=1; }
for v in 0.7.4 0.7.6 0.7.3; do	# listed, or not installed
	isVersionDeprecated "$v" && { echo "Error: package $v deprecated"; error=1; }
done
SKIP_DEPRECATED="0.7.5"
isVersionDeprecated "0.7.5" && { echo "Error: SKIP_DEPRECATED ignored for the package"; error=1; }
SKIP_DEPRECATED=""
STABLE="0.7.4 0.7.5 0.7.6"; DEPRECATED_PROPERTY="0.7.5"
check "listed installed version: update reported" "$U 0.7.6 0.7.5"
isVersionDeprecated "0.7.5" && { echo "Error: package uses DEPRECATED of the properties"; error=1; }

# --- isVersionDeprecated without the package: DEPRECATED of raspiBackup.properties, lists and both notations

INSTALLED=""
DEPRECATED_PROPERTY="0.7.4, 0.7.5-beta1 0.7.5-m1"; SKIP_DEPRECATED=""
for v in 0.7.4 0.7.4.1 0.7.4-1 0.7.5-beta1 0.7.5~beta1 0.7.5-m1; do	# an entry includes the versions derived from it
	isVersionDeprecated "$v" || { echo "Error: $v not deprecated"; error=1; }
done
for v in 0.7.5 0.7.5-m2 0.7.40; do
	isVersionDeprecated "$v" && { echo "Error: $v deprecated"; error=1; }
done
SKIP_DEPRECATED="0.7.4"
isVersionDeprecated "0.7.4" && { echo "Error: SKIP_DEPRECATED ignored"; error=1; }

(( error )) || echo "reportPackageNews o.k."
exit $error

#!/bin/bash
# vim: set expandtab:
#######################################################################################################################
#
#    Build the Debian package of raspiBackup and publish it in the apt repository on GitHub Pages
#
#######################################################################################################################
#
#    Copyright (c) 2026 framp at linux-tips-and-tricks dot de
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

set -euo pipefail

usage() {
    cat <<"EOF_USAGE"
Usage:

        release.sh [options] [<version>]
        release.sh [options] --fix <try>

Runs makePackage.sh and, if it succeeded, publishRepo.sh: the package is built, signed, added to the
repository in 'repo' and published on GitHub Pages. Options and the version are passed on, see
'makePackage.sh -h' and 'publishRepo.sh -h'.

Only the main steps are displayed, the complete output of makePackage.sh and publishRepo.sh is
written to logs/release.log. If a step fails, the end of its output is displayed.

Options:

    -n | --next-revision  increase DEB_REVISION of settings.conf by one before building (empty -> 1),
                          e.g. to install a rebuild of the same version on a test system:
                          apt installs only a new version
    -v | --verbose        display the complete output of makePackage.sh and publishRepo.sh
    --dry-run             only show what makePackage.sh and publishRepo.sh would do, nothing is changed.
                          Their output is displayed completely, like with --verbose
    --no-check            makePackage.sh: don't check the package with lintian
    --fix <try>           makePackage.sh: build try <try> of the fix of the current fix branch
    --allow-fix-branch    makePackage.sh: publish a build of a fix branch (VERSION="0.7.5-m_972") in the
                          suite stable anyway, e.g. to test the real apt deployment
    --no-push             publishRepo.sh: create the commit of the Pages branch but don't push it
    -h | --help           display this short help

EOF_USAGE
}

step() { # description command... - runs a step, without --verbose its output goes to the log only
    local description="$1" rc start
    shift
    if (( VERBOSE )); then
        "$@"
        return
    fi
    echo "$description"
    { echo "=== $*"; } >> "$LOG"
    start=$(( $(wc -l < "$LOG") + 1 ))
    "$@" >> "$LOG" 2>&1
    rc=$?
    # warnings and errors of the step are always displayed, with their indented continuation lines
    tail -n +"$start" "$LOG" | awk '/^(Warning|Error)/ { show = 1; print "    " $0; next } show && /^ +[^ ]/ { print "    " $0; next } { show = 0 }'
    if (( rc )); then
        echo ""
        echo "--- end of the output of $1:"
        tail -n 25 "$LOG" | sed 's/^/    /'
        echo "--- complete output in $(readlink -f "$LOG")"
    fi
    return $rc
}

released_version() { # prints the version of the package makePackage.sh built, it empties deb/ before every build
    local deb version script suite
    deb="deb/raspibackup$(cat deb/VERSION 2>/dev/null).deb"	# DEB_TGT of common.sh, release.sh runs in build/
    if [[ ! -f "$deb" ]] || ! version="$(dpkg-deb -f "$deb" Version 2>/dev/null)"; then
        echo "Released version unknown, no package found in deb/"
        return
    fi
    # the version raspiBackup --version and raspiBackupConfig show, e.g. 0.7.5-rc1 for the package 0.7.5~rc1
    script="$(dpkg-deb --fsys-tarfile "$deb" | tar -xO ./usr/local/bin/raspiBackup 2>/dev/null \
        | sed -n -E 's/^VERSION="([^"]*)".*/\1/p' | head -n 1)"
    [[ "$script" == "$version" ]] && script=""	# only if it differs, e.g. for a pre-release
    if [[ -n "$FIX_TRY" ]]; then
        suite="no suite, fix for one tester"
    elif [[ "$version" == *"~"* ]]; then
        suite="suite $(sed -n -E 's/^REPO_PRE_RELEASE_SUITE="?([^" ]*)"?.*/\1/p' settings.conf | tail -n 1)"
    else
        suite="suite $(sed -n -E 's/^REPO_SUITE="?([^" ]*)"?.*/\1/p' settings.conf | tail -n 1)"
    fi
    echo "Released version:    $version${script:+ (raspiBackup --version: $script)}, $suite"
}

NEXT_REVISION=0
VERBOSE=0
DRY_RUN=0
PUSH=1
VERSION_ARG=""
FIX_TRY=""
BUILD_OPTIONS=()
PUBLISH_OPTIONS=()

while (( $# > 0 )); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        -n|--next-revision) NEXT_REVISION=1; shift ;;
        -v|--verbose) VERBOSE=1; shift ;;
        --dry-run) DRY_RUN=1; BUILD_OPTIONS+=(--dry-run); PUBLISH_OPTIONS+=(--dry-run); shift ;;
        --no-check) BUILD_OPTIONS+=(--no-check); shift ;;
        --allow-fix-branch) BUILD_OPTIONS+=(--allow-fix-branch); shift ;;
        --fix) FIX_TRY="${2:?missing try of --fix}"; BUILD_OPTIONS+=(--fix "$FIX_TRY"); shift 2 ;;
        --no-push) PUSH=0; PUBLISH_OPTIONS+=(--no-push); shift ;;
        -*) echo "Unknown option $1"; usage; exit 1 ;;
        *) VERSION_ARG="$1"; shift ;;
    esac
done

cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck disable=1091
source ./scripts/common.sh

if [[ ! -f ./settings.conf ]]; then
    echo "Error: settings.conf not found. Run makePackage.sh once to create it."
    exit 1
fi

if (( NEXT_REVISION )); then
    # makePackage.sh doesn't use DEB_REVISION with a version argument, and a fix has its own version
    if [[ -n "$VERSION_ARG" || -n "$FIX_TRY" ]]; then
        echo "Error: --next-revision can't be used with a version or --fix"
        exit 1
    fi
    current="$(sed -n -E 's/^DEB_REVISION="?([0-9]*)"?.*/\1/p' settings.conf | tail -n 1)"
    if ! grep -qE '^DEB_REVISION=' settings.conf; then
        echo "Error: no DEB_REVISION in settings.conf"
        exit 1
    fi
    next=$(( ${current:-0} + 1 ))
    if (( DRY_RUN )); then
        echo "DEB_REVISION would be increased from '${current}' to '$next', the dry run of makePackage.sh shows the current one"
    else
        sed -i -E "s/^DEB_REVISION=.*/DEB_REVISION=\"$next\"/" settings.conf
        echo "DEB_REVISION increased from '${current}' to '$next' in settings.conf"
    fi
fi

[[ -n "$VERSION_ARG" ]] && BUILD_OPTIONS+=("$VERSION_ARG")

# the output of a dry run is what it's used for
(( DRY_RUN )) && VERBOSE=1
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/release.log"
(( VERBOSE )) || : > "$LOG"

if ! step "Building and signing the package (makePackage.sh)" ./makePackage.sh "${BUILD_OPTIONS[@]}"; then
    echo "Error: makePackage.sh failed, nothing is published"
    exit 1
fi

if ! step "Publishing the repository on GitHub Pages (publishRepo.sh)" ./publishRepo.sh "${PUBLISH_OPTIONS[@]}"; then
    echo "Error: publishRepo.sh failed"
    exit 1
fi

if (( ! DRY_RUN && PUSH )); then
    cat <<EOF_NEXT

Published. GitHub Pages needs a few minutes until the new version is online.
Install it on a test system with

    sudo raspiBackupConfig -U          # or menu M3 -> P1

A fix of a branch is installed with 'sudo raspiBackupConfig -F <branch>'.
EOF_NEXT
fi

if (( ! DRY_RUN )); then
    echo ""
    (( PUSH )) || echo "Not pushed (--no-push)."
    released_version
fi

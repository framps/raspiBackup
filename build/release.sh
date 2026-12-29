#!/bin/bash
# vim: set expandtab:
#######################################################################################################################
#
#    The one script for the build of the Debian package of raspiBackup and the apt repository on GitHub Pages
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

        release.sh <command> [options]

The one script for the build of the Debian package and the apt repository on GitHub Pages.
'release.sh <command> -h' explains a command in detail.

Commands and their options:

    release [options] [<version>]  build, sign and publish the package: package and publish in one go.
                                   Only the main steps are displayed, all output goes to logs/release.log
        -n | --next-revision       increase DEB_REVISION of settings.conf by one before building,
                                   e.g. to install a rebuild of the same version on a test system
        -v | --verbose             display the complete output of the steps
        --dry-run                  only show what would be built and published, nothing is changed
        --no-check                 don't check the package with lintian
        --fix <try>                build and publish try <try> of the fix of the current fix branch
        --no-push                  create the commit of the Pages branch but don't push it
        <version>                  build this version instead of VERSION of raspiBackup.sh

    package [options] [<version>]  only build and sign the package and add it to the repository in 'repo'
        --dry-run                  show version, suite and fix branches, nothing is built or signed
        --no-check                 don't check the package with lintian
        --no-repo                  don't add the package to the repository
        --fix <try>                build try <try> of the fix of the current fix branch
        <version>                  build this version instead of VERSION of raspiBackup.sh

    publish [options]              only publish the repository in 'repo' and raspiBackupInstall.sh on GitHub Pages
        --dry-run                  show what would be published, nothing is signed, changed or pushed
        --no-push                  create the commit of the Pages branch but don't push it

    remove [options] <target>...   unpublish versions with a severe bug and publish the repository again.
                                   Their users get raspiBackup stopped until they update or revert
        <version>                  remove exactly this version, e.g. 5.8.2 or 5.8.2-beta, not 5.8.2-1
        --pattern <pattern>        remove all versions matching the shell pattern, e.g. '5.8-*'
        --fix-branch <branch>      remove all fixes of a fix branch for one tester, e.g. m_972
        --dry-run                  show what would be removed and published, nothing is changed
        --no-push                  create the commit of the Pages branch but don't push it

    list                           list the published versions with their suite and the ones in 'repo'
                                   not published yet, nothing is changed

    verify [options]               check what users download from GitHub Pages, nothing is changed
        --url <url>                repository to check, default https://framps.github.io/raspiBackup
        --fingerprint <f>          expected fingerprint of the signing key, default GPG_KEYID of settings.conf
        --no-debs                  don't download the packages, only check the signed indices

Options:

    -h | --help                    display this help

Examples:

    release.sh release --dry-run               check a release first
    release.sh release                         build and publish VERSION of raspiBackup.sh
    release.sh release -n                      while testing: rebuild with DEB_REVISION + 1
    release.sh remove --dry-run 5.8.2          check the removal of a faulty version
    release.sh list

The commands run scripts/makePackage.sh, scripts/publishRepo.sh and scripts/verifyPublished.sh.

EOF_USAGE
}

usage_release() {
    cat <<"EOF_USAGE"
Usage:

        release.sh release [options] [<version>]
        release.sh release [options] --fix <try>

Builds, signs and publishes the package: 'release.sh package' and, if it succeeded, 'release.sh publish'.
The package is built, signed, added to the repository in 'repo' and published on GitHub Pages.
<version> and the fix are explained in 'release.sh package -h'.

Only the main steps are displayed, the complete output is written to logs/release.log.
If a step fails, the end of its output is displayed.

Options:

    -n | --next-revision  increase DEB_REVISION of settings.conf by one before building (empty -> 1),
                          e.g. to install a rebuild of the same version on a test system:
                          apt installs only a new version
    -v | --verbose        display the complete output of the steps
    --dry-run             only show what would be built and published, nothing is changed.
                          The output is displayed completely, like with --verbose
    --no-check            don't check the package with lintian
    --fix <try>           build try <try> of the fix of the current fix branch
    --no-push             create the commit of the Pages branch but don't push it
    -h | --help           display this help

EOF_USAGE
}

usage_publish() {
    cat <<"EOF_USAGE"
Usage:

        release.sh publish [options]

Publishes the repository in 'repo' together with raspiBackupInstall.sh on GitHub Pages, e.g. after
'release.sh package' or to publish it again. 'release.sh release' does it after the build.
Details: scripts/publishRepo.sh -h

Options:

    --dry-run       show what would be published, nothing is signed, changed, committed or pushed
    --no-push       create the commit of the Pages branch but don't push it
    -h | --help     display this help

EOF_USAGE
}

usage_remove() {
    cat <<"EOF_USAGE"
Usage:

        release.sh remove [options] [<version>...] [--pattern <pattern>]... [--fix-branch <branch>]...

Unpublishes versions and publishes the repository again. Systems which installed a removed version
keep it: raspiBackup reports it as deprecated and stops before every backup and restore until it's
updated or reverted, unless DEFAULT_SKIP_DEPRECATED of its configuration allows the version.
So remove only versions with a severe bug, and publish the version which replaces it first.
A pre-release older than a release isn't deprecated, its users get the release.
See 'Deprecate a version' in README.md.

Arguments:

    <version>              remove exactly this version, e.g. 5.8.2-beta or 5.8.2~beta,
                           but not its minor fixes and hotfixes like 5.8.2-1 or 5.8.2-m1
    --pattern <pattern>    remove all versions matching the pattern, like for file names in the
                           shell: '*' any text, '?' one character, '[0-9]' one of the characters,
                           everything else is literal, also the dot. It has to match the whole
                           Debian version as listed by 'release.sh list', e.g. '*beta*' removes all
                           betas, '5.8-*' 5.8-1, 5.8-2, ... but not 5.8 and 5.8.1, '5.8.1~*' all
                           pre-releases of 5.8.1. Quote it, otherwise the shell may replace it by
                           file names. Removing all versions is refused.
    --fix-branch <branch>  remove all fixes of a fix branch for one tester, e.g. m_972, after the
                           tester installed the release with the fix. Fixes are in no suite.

All of them can be used several times. Check the result with --dry-run first.

Options:

    --dry-run              show what would be removed and published, nothing is changed
    --no-push              create the commit of the Pages branch but don't push it
    -h | --help            display this help

EOF_USAGE
}

usage_list() {
    cat <<"EOF_USAGE"
Usage:

        release.sh list

Lists the versions published on GitHub Pages with their suite and the ones in 'repo' which aren't
published yet. Nothing is built, changed or published.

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

cmd_release() { # options of 'release.sh release'
    local next_revision=0 verbose=0 dry_run=0 push=1 version_arg="" current next base branch skipped
    local build_options=() publish_options=()
    FIX_TRY=""
    while (( $# > 0 )); do
        case "$1" in
            -h|--help) usage_release; exit 0 ;;
            -n|--next-revision) next_revision=1; shift ;;
            -v|--verbose) verbose=1; shift ;;
            --dry-run) dry_run=1; build_options+=(--dry-run); publish_options+=(--dry-run); shift ;;
            --no-check) build_options+=(--no-check); shift ;;
            --fix) FIX_TRY="${2:?missing try of --fix}"; build_options+=(--fix "$FIX_TRY"); shift 2 ;;
            --no-push) push=0; publish_options+=(--no-push); shift ;;
            -*) echo "Unknown option $1 of release"; usage_release; exit 1 ;;
            *) version_arg="$1"; shift ;;
        esac
    done

    if [[ ! -f ./settings.conf ]]; then
        echo "Error: settings.conf not found. 'release.sh package' creates it."
        exit 1
    fi

    if (( next_revision )); then
        # makePackage.sh doesn't use DEB_REVISION with a version argument, and a fix has its own version
        if [[ -n "$version_arg" || -n "$FIX_TRY" ]]; then
            echo "Error: --next-revision can't be used with a version or --fix"
            exit 1
        fi
        current="$(sed -n -E 's/^DEB_REVISION="?([0-9]*)"?.*/\1/p' settings.conf | tail -n 1)"
        if ! grep -qE '^DEB_REVISION=' settings.conf; then
            echo "Error: no DEB_REVISION in settings.conf"
            exit 1
        fi
        # the version makePackage.sh builds: VERSION_RASPIBACKUP, if empty VERSION of raspiBackup.sh of the branch
        # shellcheck disable=SC1091
        base="$(source ./settings.conf > /dev/null 2>&1; echo "${VERSION_RASPIBACKUP:-}")"
        if [[ -z "$base" ]]; then
            # shellcheck disable=SC1091
            branch="$(source ./settings.conf > /dev/null 2>&1; echo "${BRANCH_TO_DEB:-}")"
            branch="${branch:-$(git branch --show-current)}"
            base="$(git show "${branch}:raspiBackup.sh" 2> /dev/null | sed -n -E 's/^VERSION="([^"]*)".*/\1/p' | head -n 1)"
        fi
        base="$(debian_version "$base")"
        # a published revision is never built again, also not after settings.conf was reset to a lower one
        if ! next="$(next_deb_revision . "$base" "$current")"; then
            echo "Warning: The Pages branch can't be fetched, DEB_REVISION is increased by one without checking the published revisions"
        fi
        skipped=""
        (( next > ${current:-0} + 1 )) && skipped=", ${base}-$(( next - 1 )) is already published"
        if (( dry_run )); then
            echo "DEB_REVISION would be increased from '${current}' to '$next'${skipped}, the dry run of the build shows the current one"
        else
            sed -i -E "s/^DEB_REVISION=.*/DEB_REVISION=\"$next\"/" settings.conf
            echo "DEB_REVISION increased from '${current}' to '$next' in settings.conf${skipped}"
        fi
    fi

    [[ -n "$version_arg" ]] && build_options+=("$version_arg")

    # the output of a dry run is what it's used for
    (( dry_run )) && verbose=1
    VERBOSE=$verbose
    mkdir -p "$LOG_DIR"
    LOG="$LOG_DIR/release.log"
    (( VERBOSE )) || : > "$LOG"

    if ! step "Building and signing the package (makePackage.sh)" ./scripts/makePackage.sh "${build_options[@]}"; then
        echo "Error: the build failed, nothing is published"
        exit 1
    fi

    if ! step "Publishing the repository on GitHub Pages (publishRepo.sh)" ./scripts/publishRepo.sh "${publish_options[@]}"; then
        echo "Error: publishing failed"
        exit 1
    fi

    if (( ! dry_run && push )); then
        cat <<EOF_NEXT

Published. GitHub Pages needs a few minutes until the new version is online.
Install it on a test system with

    sudo raspiBackupConfig -U          # or menu M3 -> P1

A fix of a branch is installed with 'sudo raspiBackupConfig -F <branch>'.
EOF_NEXT
    fi

    if (( ! dry_run )); then
        echo ""
        (( push )) || echo "Not pushed (--no-push)."
        released_version
    fi
}

cmd_publish() { # options of 'release.sh publish'
    local options=()
    while (( $# > 0 )); do
        case "$1" in
            -h|--help) usage_publish; exit 0 ;;
            --dry-run|--no-push) options+=("$1"); shift ;;
            *) echo "Unknown option $1 of publish"; usage_publish; exit 1 ;;
        esac
    done
    exec ./scripts/publishRepo.sh "${options[@]}"
}

cmd_remove() { # options and versions of 'release.sh remove'
    local options=() removals=0
    while (( $# > 0 )); do
        case "$1" in
            -h|--help) usage_remove; exit 0 ;;
            --dry-run|--no-push) options+=("$1"); shift ;;
            --pattern)
                [[ -n "${2:-}" ]] || { echo "Error: missing pattern of --pattern"; exit 1; }
                options+=(--remove-pattern "$2"); removals=$(( removals + 1 )); shift 2 ;;
            --fix-branch)
                [[ "${2:-}" =~ ^m_[0-9]+$ ]] || { echo "Error: --fix-branch requires a fix branch like m_972"; exit 1; }
                options+=(--remove-fix "$2"); removals=$(( removals + 1 )); shift 2 ;;
            -*) echo "Unknown option $1 of remove"; usage_remove; exit 1 ;;
            *) options+=(--remove "$1"); removals=$(( removals + 1 )); shift ;;
        esac
    done
    if (( ! removals )); then
        echo "Error: nothing to remove, pass a version, --pattern or --fix-branch"
        usage_remove
        exit 1
    fi
    exec ./scripts/publishRepo.sh "${options[@]}"
}

(( $# > 0 )) || { usage; exit 1; }
COMMAND="$1"
shift

cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck disable=1091
source ./scripts/common.sh

case "$COMMAND" in
    -h|--help|help) usage ;;
    release) cmd_release "$@" ;;
    package) exec ./scripts/makePackage.sh "$@" ;;
    publish) cmd_publish "$@" ;;
    remove) cmd_remove "$@" ;;
    list)
        case "${1:-}" in
            "") exec ./scripts/publishRepo.sh --list ;;
            -h|--help) usage_list ;;
            *) echo "list has no options"; usage_list; exit 1 ;;
        esac
        ;;
    verify) exec ./scripts/verifyPublished.sh "$@" ;;
    *) echo "Unknown command $COMMAND"; usage; exit 1 ;;
esac

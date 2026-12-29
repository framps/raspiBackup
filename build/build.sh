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

        build.sh <command> [options]

The one script for the build of the Debian package and the apt repository on GitHub Pages.
'build.sh <command> -h' explains a command in detail.

Commands and their options:

    release [options] [<version>]  build, sign and publish the package: package and publish in one go.
                                   Only the main steps are displayed, all output goes to logs/build.log
        -n | --next-revision       increase DEB_REVISION of settings.conf by one before building,
                                   e.g. to install a rebuild of the same version on a test system
        -v | --verbose             display the complete output of the steps
        --dry-run                  only show what would be built and published, nothing is changed
        --no-check                 don't check the package with lintian
        --fix <try>                build and publish try <try> of the fix of the current fix branch
        --no-push                  create the commit of the Pages branch but don't push it
        --no-wait                  don't wait until GitHub Pages serves the new version and don't verify it
        <version>                  build this version instead of VERSION of raspiBackup.sh

    package [options] [<version>]  only build and sign the package and add it to the repository in 'repo'.
                                   Only the main steps are displayed, all output goes to logs/build.log
        -v | --verbose             display the complete output
        --dry-run                  show version, suite and fix branches, nothing is built or signed
        --no-check                 don't check the package with lintian
        --no-repo                  don't add the package to the repository
        --fix <try>                build try <try> of the fix of the current fix branch
        <version>                  build this version instead of VERSION of raspiBackup.sh

    publish [options]              only publish the repository in 'repo' and raspiBackupInstall.sh on GitHub Pages.
                                   The output is displayed and written to logs/build.log, also of remove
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

    build.sh release --dry-run                 check a release first
    build.sh release                           build and publish VERSION of raspiBackup.sh
    build.sh release -n                        while testing: rebuild with DEB_REVISION + 1
    build.sh remove --dry-run 5.8.2            check the removal of a faulty version
    build.sh list

The commands run scripts/makePackage.sh and scripts/publishRepo.sh, verify is part of build.sh.

EOF_USAGE
}

usage_release() {
    cat <<"EOF_USAGE"
Usage:

        build.sh release [options] [<version>]
        build.sh release [options] --fix <try>

Builds, signs and publishes the package: 'build.sh package' and, if it succeeded, 'build.sh publish'.
The package is built, signed, added to the repository in 'repo' and published on GitHub Pages.
Then it waits until GitHub Pages serves the new version, usually some minutes, and checks it
with 'build.sh verify'. <version> and the fix are explained in 'build.sh package -h'.

Only the main steps are displayed, the complete output is written to logs/build.log.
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
    --no-wait             don't wait until GitHub Pages serves the new version and don't verify it
    -h | --help           display this help

EOF_USAGE
}

usage_publish() {
    cat <<"EOF_USAGE"
Usage:

        build.sh publish [options]

Publishes the repository in 'repo' together with raspiBackupInstall.sh on GitHub Pages, e.g. after
'build.sh package' or to publish it again. 'build.sh release' does it after the build.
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

        build.sh remove [options] [<version>...] [--pattern <pattern>]... [--fix-branch <branch>]...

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
                           Debian version as listed by 'build.sh list', e.g. '*beta*' removes all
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

        build.sh list

Lists the versions published on GitHub Pages with their suite and the ones in 'repo' which aren't
published yet. Nothing is built, changed or published.

EOF_USAGE
}

usage_verify() {
    cat <<"EOF_USAGE"
Usage:

        build.sh verify [--url <url>] [--fingerprint <fingerprint>] [--no-debs]

Downloads what users get from the published repository and checks that everything
is signed with the expected key and nothing was changed on GitHub. Nothing is changed,
neither locally nor on GitHub, and no secret key is needed.

Checked:

    signing key       the keyring (.gpg and .asc) contains exactly one key, the expected one
    gh-pages commits  every commit of the branch is signed with the expected key
    gh-pages files    the files on GitHub Pages are the ones of the branch gh-pages
    InRelease         of every suite: signature, the same content as Release and Release.gpg
    package indices   SHA256 and size of every file listed in InRelease
    packages          SHA256 and version of every package listed in the indices
    fixes             signature (.sig) of every fix for one tester and the file 'latest'
    installer         raspiBackupInstall.sh has the expected fingerprint built in, is signed with
                      the expected key (raspiBackupInstall.sh.asc) and is the committed one of
                      BRANCH_TO_DEB (or the current branch)

The expected fingerprint is GPG_KEYID of 'settings.conf'. Check it once against the
key in your own keyring, not against anything downloaded from GitHub.

Options:

    -h | --help         display this short help
    --url <url>         repository to check, default https://framps.github.io/raspiBackup
    --fingerprint <f>   expected fingerprint of the signing key, default GPG_KEYID of 'settings.conf'
    --no-debs           don't download the packages, only check the signed indices

Exit code 0 if no error was found, 1 otherwise. Warnings don't change the exit code.

EOF_USAGE
}

start_log() { # every command which changes something starts a new logs/build.log
    mkdir -p "$LOG_DIR"
    LOG="$LOG_DIR/build.log"
    : > "$LOG"
}

step() { # description command... - runs a step, its output goes to the log, with --verbose also to the terminal
    local description="$1" rc start
    shift
    if (( VERBOSE )); then
        { echo "=== $*"; } >> "$LOG"
        "$@" 2>&1 | tee -a "$LOG"
        return "${PIPESTATUS[0]}"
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
    deb="deb/raspibackup$(cat deb/VERSION 2>/dev/null).deb"	# DEB_TGT of common.sh, build.sh runs in build/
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

cmd_release() { # options of 'build.sh release'
    local next_revision=0 verbose=0 dry_run=0 push=1 wait=1 version_arg="" current next base branch skipped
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
            --no-wait) wait=0; shift ;;
            -*) echo "Unknown option $1 of release"; usage_release; exit 1 ;;
            *) version_arg="$1"; shift ;;
        esac
    done

    if [[ ! -f ./settings.conf ]]; then
        echo "Error: settings.conf not found. 'build.sh package' creates it."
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
    start_log

    if ! step "Building and signing the package (makePackage.sh)" ./scripts/makePackage.sh "${build_options[@]}"; then
        echo "Error: the build failed, nothing is published"
        exit 1
    fi

    if ! step "Publishing the repository on GitHub Pages (publishRepo.sh)" ./scripts/publishRepo.sh "${publish_options[@]}"; then
        echo "Error: publishing failed"
        exit 1
    fi

    if (( ! dry_run && push )); then
        if (( wait )); then
            wait_until_published || exit 1
        else
            echo "Published. GitHub Pages needs a few minutes until the new version is online, check it with 'build.sh verify'"
        fi
        cat <<EOF_NEXT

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

cmd_package() { # options of 'build.sh package', they are passed to makePackage.sh
    local options=() verbose=0 arg
    for arg in "$@"; do
        case "$arg" in
            -h|--help) exec ./scripts/makePackage.sh --help ;;
        esac
    done
    FIX_TRY=""
    while (( $# > 0 )); do
        case "$1" in
            -v|--verbose) verbose=1; shift ;;
            --dry-run) verbose=1; options+=("$1"); shift ;;     # the output of a dry run is what it's used for
            --fix) FIX_TRY="${2:-}"; options+=("$1" "${2:-}"); shift; (( $# > 0 )) && shift ;;
            *) options+=("$1"); shift ;;
        esac
    done
    VERBOSE=$verbose
    start_log
    if ! step "Building and signing the package (makePackage.sh)" ./scripts/makePackage.sh "${options[@]}"; then
        echo "Error: the build failed"
        exit 1
    fi
    if (( ! verbose )); then
        echo ""
        released_version
    fi
}

cmd_publish() { # options of 'build.sh publish'
    local options=()
    while (( $# > 0 )); do
        case "$1" in
            -h|--help) usage_publish; exit 0 ;;
            --dry-run|--no-push) options+=("$1"); shift ;;
            *) echo "Unknown option $1 of publish"; usage_publish; exit 1 ;;
        esac
    done
    VERBOSE=1
    start_log
    step "Publishing the repository on GitHub Pages (publishRepo.sh)" ./scripts/publishRepo.sh "${options[@]}"
}

cmd_remove() { # options and versions of 'build.sh remove'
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
    VERBOSE=1
    start_log
    step "Removing versions and publishing the repository again (publishRepo.sh)" ./scripts/publishRepo.sh "${options[@]}"
}

# helpers of 'build.sh verify'
verify_ok()    { echo "OK       $*"; }
verify_warn()  { echo "Warning  $*"; WARNINGS=$(( WARNINGS + 1 )); }
verify_error() { echo "Error    $*"; ERRORS=$(( ERRORS + 1 )); }

verify_fetch() { # path - downloads URL/path to TMP/path and compares it with gh-pages, false if it can't be downloaded
    mkdir -p "$(dirname "$TMP/$1")"
    if ! curl -fsSL --retry 2 -o "$TMP/$1" "$URL/$1" ; then
        rm -f "$TMP/$1"
        return 1
    fi
    if [[ -n "$PAGES" ]] ; then
        local blob
        if ! blob="$(git rev-parse -q --verify "$PAGES:$1" 2>/dev/null)" || [[ "$blob" != "$(git hash-object "$TMP/$1")" ]] ; then
            PAGES_DIFFER+=("$1")
        fi
    fi
}

primary_keys() { # keyring - fingerprints of the primary keys, one per line
    gpg --homedir "$GPG_HOME" --show-keys --with-colons "$1" 2>/dev/null \
        | awk -F: '$1 == "fpr" && primary { print $10 } { primary = ($1 == "pub") }'
}

all_fingerprints() { # keyring - fingerprints of the primary keys and subkeys
    gpg --homedir "$GPG_HOME" --show-keys --with-colons "$1" 2>/dev/null | awk -F: '$1 == "fpr" { print $10 }'
}

signed_by() { # signature [file] - primary fingerprint of a valid signature made with KEYRING
    gpgv --keyring "$KEYRING" --status-fd 1 "$@" 2>/dev/null | awk '$2 == "VALIDSIG" { print $NF }' || true
}

file_sha256() { # file
    sha256sum "$1" | cut -d' ' -f1
}

cmd_verify() { # options of 'build.sh verify' - downloads what users get from GitHub Pages and checks the signatures
    if [[ -f ./settings.conf ]] ; then
        # shellcheck disable=1091
        source ./settings.conf
    fi

    PACKAGE_NAME="${PACKAGE_NAME:-raspibackup}"
    INSTALLER="raspiBackupInstall.sh"                       # published in the root of the Pages branch
    INSTALLER_SOURCE="installation/$INSTALLER"              # in the git repository
    URL="https://framps.github.io/raspiBackup"
    FPR="${GPG_KEYID:-}"
    CHECK_DEBS=1
    PAGES_REMOTE="${PAGES_REMOTE:-origin}"
    PAGES_BRANCH="${PAGES_BRANCH:-gh-pages}"
    SUITES=("${REPO_SUITE:-stable}" "${REPO_PRE_RELEASE_SUITE:-prerelease}")

    while (( $# > 0 )); do
        case "$1" in
            -h|--help) usage_verify
                       exit
                       ;;
            --url) URL="${2:?--url needs a URL}"
                       shift 2
                       ;;
            --fingerprint) FPR="${2:?--fingerprint needs a fingerprint}"
                       shift 2
                       ;;
            --no-debs) CHECK_DEBS=0
                       shift
                       ;;
            *) echo "Error: Unknown option $1"
                       usage_verify
                       exit 1
                       ;;
        esac
    done

    URL="${URL%/}"
    FPR="$(tr -d ' ' <<< "$FPR" | tr '[:lower:]' '[:upper:]')"
    if [[ ! "$FPR" =~ ^[0-9A-F]{40}$ ]] ; then
        echo "Error: No valid fingerprint. Set GPG_KEYID in 'settings.conf' or use --fingerprint."
        exit 1
    fi

    for tool in curl gpg gpgv git sha256sum dpkg-deb ; do
        if ! command -v "$tool" > /dev/null ; then
            echo "Error: $tool is missing"
            exit 1
        fi
    done

    ERRORS=0
    WARNINGS=0

    TMP="$(mktemp -d --tmpdir raspiBackupVerify.XXXXXX)"
    trap 'rm -rf "$TMP"' EXIT
    # --show-keys without the keys of the user. git log uses the user's keyring to check the commits
    GPG_HOME="$TMP/gnupg"
    mkdir -m 700 "$GPG_HOME"

    PAGES=""            # commit of gh-pages
    PAGES_DIFFER=()     # files on GitHub Pages which differ from gh-pages

    show "Repository $URL, expected key $FPR"

    # --- gh-pages: only the commits are needed, they are fetched into FETCH_HEAD like publishRepo.sh does
    if git fetch -q "$PAGES_REMOTE" "$PAGES_BRANCH" 2>/dev/null ; then
        PAGES="$(git rev-parse FETCH_HEAD)"
        unsigned=()
        total=0
        while read -r commit status primary signing ; do
            total=$(( total + 1 ))
            if [[ ! "$status" =~ ^[GU]$ ]] || [[ "${primary:-$signing}" != "$FPR" && "$signing" != "$FPR" ]] ; then
                unsigned+=("$(cut -c1-12 <<< "$commit") ($status)")
            fi
        done < <(git log --format='%H %G? %GP %GF' "$PAGES")
        if (( ${#unsigned[@]} == 0 )) ; then
            verify_ok "All $total commits of $PAGES_BRANCH are signed with the expected key"
        else
            verify_error "${#unsigned[@]} of $total commits of $PAGES_BRANCH aren't signed with the expected key: ${unsigned[*]:0:10}"
            echo "         Status E means the key isn't in your keyring: gpg --import of your public key"
        fi
    else
        verify_warn "Can't fetch $PAGES_REMOTE/$PAGES_BRANCH, commits and files of the branch aren't checked"
    fi

    # --- signing key, everything else depends on it
    KEYRING="$TMP/${PACKAGE_NAME}-archive-keyring.gpg"
    if ! verify_fetch "${PACKAGE_NAME}-archive-keyring.gpg" ; then
        verify_error "Can't download ${PACKAGE_NAME}-archive-keyring.gpg"
        exit 1
    fi
    mapfile -t keys < <(primary_keys "$KEYRING")
    if (( ${#keys[@]} == 1 )) && [[ "${keys[0]}" == "$FPR" ]] ; then
        verify_ok "${PACKAGE_NAME}-archive-keyring.gpg contains only the expected key"
    else
        verify_error "${PACKAGE_NAME}-archive-keyring.gpg doesn't contain only the expected key but ${keys[*]:-no key}. Nothing else is checked."
        exit 1
    fi
    if verify_fetch "${PACKAGE_NAME}-archive-keyring.asc" ; then
        if [[ "$(all_fingerprints "$TMP/${PACKAGE_NAME}-archive-keyring.asc")" == "$(all_fingerprints "$KEYRING")" ]] ; then
            verify_ok "${PACKAGE_NAME}-archive-keyring.asc contains the same key"
        else
            verify_error "${PACKAGE_NAME}-archive-keyring.asc contains other keys than ${PACKAGE_NAME}-archive-keyring.gpg"
        fi
    else
        verify_warn "Can't download ${PACKAGE_NAME}-archive-keyring.asc"
    fi

    # --- suites
    declare -A DEB_SHA=()       # Filename -> SHA256 of all package indices
    declare -A DEB_VERSION=()   # Filename -> Version

    for suite in "${SUITES[@]}"; do
        dist="dists/$suite"
        if ! verify_fetch "$dist/InRelease" ; then
            verify_error "Can't download $dist/InRelease"
            continue
        fi
        signer="$(signed_by -o "$TMP/$dist/InRelease.content" "$TMP/$dist/InRelease")"
        if [[ "$signer" != "$FPR" ]] ; then
            verify_error "$dist/InRelease isn't signed with the expected key${signer:+ but with $signer}"
            continue
        fi
        verify_ok "$dist/InRelease is signed with the expected key"

        if verify_fetch "$dist/Release" && verify_fetch "$dist/Release.gpg" ; then
            if [[ "$(signed_by "$TMP/$dist/Release.gpg" "$TMP/$dist/Release")" != "$FPR" ]] ; then
                verify_error "$dist/Release.gpg isn't a valid signature of $dist/Release made with the expected key"
            elif ! cmp -s "$TMP/$dist/Release" "$TMP/$dist/InRelease.content" ; then
                verify_error "$dist/Release differs from the content of $dist/InRelease"
            else
                verify_ok "$dist/Release and Release.gpg match InRelease"
            fi
        else
            verify_error "Can't download $dist/Release or $dist/Release.gpg, used by older apt versions"
        fi

        # only the verified content of InRelease is used
        listed=0
        bad=0
        while read -r sha size path ; do
            case "$path" in
                Release|InRelease|Release.gpg)
                    verify_warn "$dist/InRelease lists the index file $path itself with an outdated hash. apt doesn't use it, the next buildRepo.sh doesn't list it any more"
                    continue
                    ;;
            esac
            listed=$(( listed + 1 ))
            if ! verify_fetch "$dist/$path" ; then
                verify_error "$dist/$path is listed in InRelease but can't be downloaded"
                bad=$(( bad + 1 ))
            elif [[ "$(file_sha256 "$TMP/$dist/$path")" != "$sha" || "$(stat -c %s "$TMP/$dist/$path")" != "$size" ]] ; then
                verify_error "$dist/$path doesn't match SHA256 and size of InRelease"
                bad=$(( bad + 1 ))
            fi
        done < <(awk '/^[^ ]/ { section = $1 } section == "SHA256:" && /^ / { print $1, $2, $3 }' "$TMP/$dist/InRelease.content")
        (( bad )) || verify_ok "$dist: the $listed files listed in InRelease match"

        # packages of all verified indices
        for packages in "$TMP/$dist"/main/binary-*/Packages ; do
            [[ -f "$packages" ]] || continue
            while IFS='|' read -r filename sha version ; do
                if [[ -n "${DEB_SHA[$filename]:-}" && "${DEB_SHA[$filename]}" != "$sha" ]] ; then
                    verify_error "$filename has different SHA256 in the package indices"
                fi
                DEB_SHA[$filename]="$sha"
                DEB_VERSION[$filename]="$version"
            done < <(awk 'BEGIN { RS = "" } { f = s = v = ""; n = split($0, l, "\n")
                        for (i = 1; i <= n; i++) {
                            if (l[i] ~ /^Filename: /) f = substr(l[i], 11)
                            if (l[i] ~ /^SHA256: /) s = substr(l[i], 9)
                            if (l[i] ~ /^Version: /) v = substr(l[i], 10) }
                        if (f != "") print f "|" s "|" v }' "$packages")
        done
    done

    # --- packages
    if (( ${#DEB_SHA[@]} == 0 )) ; then
        verify_warn "No packages published"
    elif (( CHECK_DEBS )) ; then
        bad=0
        for filename in "${!DEB_SHA[@]}"; do
            if ! verify_fetch "$filename" ; then
                verify_error "$filename is listed in the package index but can't be downloaded"
                bad=$(( bad + 1 ))
            elif [[ "$(file_sha256 "$TMP/$filename")" != "${DEB_SHA[$filename]}" ]] ; then
                verify_error "$filename doesn't match its SHA256 in the package index"
                bad=$(( bad + 1 ))
            elif [[ "$(dpkg-deb -f "$TMP/$filename" Version)" != "${DEB_VERSION[$filename]}" ]] ; then
                verify_error "$filename contains another version than listed in the package index"
                bad=$(( bad + 1 ))
            fi
            rm -f "$TMP/$filename"
        done
        (( bad )) || verify_ok "${#DEB_SHA[@]} packages match the signed package indices"
    else
        verify_ok "${#DEB_SHA[@]} packages listed, not downloaded (--no-debs)"
    fi

    # --- fixes for one tester, they are in no suite and signed one by one
    if [[ -n "$PAGES" ]] ; then
        while read -r dir ; do
            if ! verify_fetch "$dir/latest" ; then
                verify_error "$dir/latest can't be downloaded"
                continue
            fi
            latest="$(< "$TMP/$dir/latest")"
            fixes=0
            while read -r deb ; do
                fixes=$(( fixes + 1 ))
                if ! verify_fetch "$deb" || ! verify_fetch "$deb.sig" ; then
                    verify_error "$deb or its signature can't be downloaded"
                elif [[ "$(signed_by "$TMP/$deb.sig" "$TMP/$deb")" != "$FPR" ]] ; then
                    verify_error "$deb isn't signed with the expected key"
                fi
                rm -f "$TMP/$deb"
            done < <(git ls-tree -r --name-only "$PAGES" -- "$dir" | grep '\.deb$')
            if ! git cat-file -e "$PAGES:$dir/$latest" 2>/dev/null ; then
                verify_error "$dir/latest names $latest, which doesn't exist"
            fi
            verify_ok "$dir: $fixes fixes checked, latest $latest"
        done < <(git ls-tree -d --name-only "$PAGES" -- "$FIXES_DIR/")
    fi

    # --- installation script
    if verify_fetch "$INSTALLER" ; then
        builtin="$(grep -m1 'REPO_OWNER_GPG_FINGERPRINT=' "$TMP/$INSTALLER" | grep -oE '[0-9A-F]{40}' || true)"
        if [[ "$builtin" == "$FPR" ]] ; then
            verify_ok "$INSTALLER has the expected fingerprint built in"
        else
            verify_error "$INSTALLER has the fingerprint '${builtin:-none}' built in"
        fi
        if verify_fetch "$INSTALLER.asc" ; then
            if [[ "$(signed_by "$TMP/$INSTALLER.asc" "$TMP/$INSTALLER")" == "$FPR" ]] ; then
                verify_ok "$INSTALLER is signed with the expected key"
            else
                verify_error "$INSTALLER.asc isn't a valid signature of $INSTALLER made with the expected key"
            fi
        else
            verify_error "Can't download $INSTALLER.asc"
        fi
        branch="${BRANCH_TO_DEB:-$(git branch --show-current)}"
        blob="$(git hash-object "$TMP/$INSTALLER")"
        if [[ -n "$branch" && "$(git rev-parse -q --verify "$branch:$INSTALLER_SOURCE" 2>/dev/null)" == "$blob" ]] ; then
            verify_ok "$INSTALLER is the committed one of branch $branch"
        elif git cat-file -e "$blob" 2>/dev/null ; then
            verify_warn "$INSTALLER is a committed version but not the current one of branch ${branch:-none}"
        else
            verify_error "$INSTALLER isn't any version of the git history"
        fi
    else
        verify_error "Can't download $INSTALLER"
    fi

    if [[ -n "$PAGES" ]] ; then
        if (( ${#PAGES_DIFFER[@]} == 0 )) ; then
            verify_ok "All downloaded files are the ones of $PAGES_BRANCH ($(cut -c1-12 <<< "$PAGES"))"
        else
            verify_warn "${#PAGES_DIFFER[@]} files on GitHub Pages differ from $PAGES_BRANCH, e.g. ${PAGES_DIFFER[*]:0:3}"
            echo "         Right after a publish GitHub may not have deployed it yet, check again in a few minutes"
        fi
    fi

    show "Errors: $ERRORS, warnings: $WARNINGS"
    if [[ -n "${VERIFY_PENDING_RC:-}" && -n "$PAGES" ]] && (( ${#PAGES_DIFFER[@]} > 0 )); then
        return 3    # GitHub Pages doesn't serve the files of gh-pages yet, wait_until_published checks again
    fi
    (( ERRORS == 0 ))
}

wait_until_published() { # after 'build.sh release': waits until GitHub Pages serves the published files, then shows the result of verify
    local minutes=15 interval=30 deadline try=0 rc out
    deadline=$(( SECONDS + minutes * 60 ))
    echo "Waiting until GitHub Pages serves the new version and verifying it (build.sh verify, at most $minutes minutes)"
    while true; do
        try=$(( try + 1 ))
        rc=0
        # every check runs in a new process, exit code 3: the downloaded files aren't the ones of gh-pages yet
        out="$(VERIFY_PENDING_RC=1 ./build.sh verify 2>&1)" || rc=$?
        { echo "=== build.sh verify, check $try"; echo "$out"; } >> "$LOG"
        (( rc == 3 )) || break
        if (( SECONDS + interval > deadline )); then
            echo "Error: GitHub Pages doesn't serve the new version after $minutes minutes, check it later with 'build.sh verify'"
            return 1
        fi
        echo "    not online yet, next check in $interval seconds"
        sleep "$interval"
    done
    if (( VERBOSE )); then
        echo "$out"
    else
        grep -E '^(Warning|Error)' <<< "$out" | sed 's/^/    /' || true
    fi
    if (( rc )); then
        echo "Error: the new version is online, but 'build.sh verify' found errors, see $(readlink -f "$LOG")"
        return 1
    fi
    echo "Published: the new version is online and verified"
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
    package) cmd_package "$@" ;;
    publish) cmd_publish "$@" ;;
    remove) cmd_remove "$@" ;;
    list)
        case "${1:-}" in
            "") exec ./scripts/publishRepo.sh --list ;;
            -h|--help) usage_list ;;
            *) echo "list has no options"; usage_list; exit 1 ;;
        esac
        ;;
    verify) cmd_verify "$@" ;;
    *) echo "Unknown command $COMMAND"; usage; exit 1 ;;
esac

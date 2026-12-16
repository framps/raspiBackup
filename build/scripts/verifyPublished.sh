#!/bin/bash
# vim: set expandtab:
#######################################################################################################################
#
#    Verify the published apt repository of raspiBackup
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

        release.sh verify [--url <url>] [--fingerprint <fingerprint>] [--no-debs]

(scripts/verifyPublished.sh)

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

ok()    { echo "OK       $*"; }
warn()  { echo "Warning  $*"; WARNINGS=$(( WARNINGS + 1 )); }
error() { echo "Error    $*"; ERRORS=$(( ERRORS + 1 )); }

fetch() { # path - downloads URL/path to TMP/path and compares it with gh-pages, false if it can't be downloaded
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

# all paths are relative to build/, the parent directory, the script can be called from any directory
cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.."

# shellcheck disable=1091
source ./scripts/common.sh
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
        -h|--help) usage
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
                   usage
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
        ok "All $total commits of $PAGES_BRANCH are signed with the expected key"
    else
        error "${#unsigned[@]} of $total commits of $PAGES_BRANCH aren't signed with the expected key: ${unsigned[*]:0:10}"
        echo "         Status E means the key isn't in your keyring: gpg --import of your public key"
    fi
else
    warn "Can't fetch $PAGES_REMOTE/$PAGES_BRANCH, commits and files of the branch aren't checked"
fi

# --- signing key, everything else depends on it
KEYRING="$TMP/${PACKAGE_NAME}-archive-keyring.gpg"
if ! fetch "${PACKAGE_NAME}-archive-keyring.gpg" ; then
    error "Can't download ${PACKAGE_NAME}-archive-keyring.gpg"
    exit 1
fi
mapfile -t keys < <(primary_keys "$KEYRING")
if (( ${#keys[@]} == 1 )) && [[ "${keys[0]}" == "$FPR" ]] ; then
    ok "${PACKAGE_NAME}-archive-keyring.gpg contains only the expected key"
else
    error "${PACKAGE_NAME}-archive-keyring.gpg doesn't contain only the expected key but ${keys[*]:-no key}. Nothing else is checked."
    exit 1
fi
if fetch "${PACKAGE_NAME}-archive-keyring.asc" ; then
    if [[ "$(all_fingerprints "$TMP/${PACKAGE_NAME}-archive-keyring.asc")" == "$(all_fingerprints "$KEYRING")" ]] ; then
        ok "${PACKAGE_NAME}-archive-keyring.asc contains the same key"
    else
        error "${PACKAGE_NAME}-archive-keyring.asc contains other keys than ${PACKAGE_NAME}-archive-keyring.gpg"
    fi
else
    warn "Can't download ${PACKAGE_NAME}-archive-keyring.asc"
fi

# --- suites
declare -A DEB_SHA=()       # Filename -> SHA256 of all package indices
declare -A DEB_VERSION=()   # Filename -> Version

for suite in "${SUITES[@]}"; do
    dist="dists/$suite"
    if ! fetch "$dist/InRelease" ; then
        error "Can't download $dist/InRelease"
        continue
    fi
    signer="$(signed_by -o "$TMP/$dist/InRelease.content" "$TMP/$dist/InRelease")"
    if [[ "$signer" != "$FPR" ]] ; then
        error "$dist/InRelease isn't signed with the expected key${signer:+ but with $signer}"
        continue
    fi
    ok "$dist/InRelease is signed with the expected key"

    if fetch "$dist/Release" && fetch "$dist/Release.gpg" ; then
        if [[ "$(signed_by "$TMP/$dist/Release.gpg" "$TMP/$dist/Release")" != "$FPR" ]] ; then
            error "$dist/Release.gpg isn't a valid signature of $dist/Release made with the expected key"
        elif ! cmp -s "$TMP/$dist/Release" "$TMP/$dist/InRelease.content" ; then
            error "$dist/Release differs from the content of $dist/InRelease"
        else
            ok "$dist/Release and Release.gpg match InRelease"
        fi
    else
        error "Can't download $dist/Release or $dist/Release.gpg, used by older apt versions"
    fi

    # only the verified content of InRelease is used
    listed=0
    bad=0
    while read -r sha size path ; do
        case "$path" in
            Release|InRelease|Release.gpg)
                warn "$dist/InRelease lists the index file $path itself with an outdated hash. apt doesn't use it, the next buildRepo.sh doesn't list it any more"
                continue
                ;;
        esac
        listed=$(( listed + 1 ))
        if ! fetch "$dist/$path" ; then
            error "$dist/$path is listed in InRelease but can't be downloaded"
            bad=$(( bad + 1 ))
        elif [[ "$(file_sha256 "$TMP/$dist/$path")" != "$sha" || "$(stat -c %s "$TMP/$dist/$path")" != "$size" ]] ; then
            error "$dist/$path doesn't match SHA256 and size of InRelease"
            bad=$(( bad + 1 ))
        fi
    done < <(awk '/^[^ ]/ { section = $1 } section == "SHA256:" && /^ / { print $1, $2, $3 }' "$TMP/$dist/InRelease.content")
    (( bad )) || ok "$dist: the $listed files listed in InRelease match"

    # packages of all verified indices
    for packages in "$TMP/$dist"/main/binary-*/Packages ; do
        [[ -f "$packages" ]] || continue
        while IFS='|' read -r filename sha version ; do
            if [[ -n "${DEB_SHA[$filename]:-}" && "${DEB_SHA[$filename]}" != "$sha" ]] ; then
                error "$filename has different SHA256 in the package indices"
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
    warn "No packages published"
elif (( CHECK_DEBS )) ; then
    bad=0
    for filename in "${!DEB_SHA[@]}"; do
        if ! fetch "$filename" ; then
            error "$filename is listed in the package index but can't be downloaded"
            bad=$(( bad + 1 ))
        elif [[ "$(file_sha256 "$TMP/$filename")" != "${DEB_SHA[$filename]}" ]] ; then
            error "$filename doesn't match its SHA256 in the package index"
            bad=$(( bad + 1 ))
        elif [[ "$(dpkg-deb -f "$TMP/$filename" Version)" != "${DEB_VERSION[$filename]}" ]] ; then
            error "$filename contains another version than listed in the package index"
            bad=$(( bad + 1 ))
        fi
        rm -f "$TMP/$filename"
    done
    (( bad )) || ok "${#DEB_SHA[@]} packages match the signed package indices"
else
    ok "${#DEB_SHA[@]} packages listed, not downloaded (--no-debs)"
fi

# --- fixes for one tester, they are in no suite and signed one by one
if [[ -n "$PAGES" ]] ; then
    while read -r dir ; do
        if ! fetch "$dir/latest" ; then
            error "$dir/latest can't be downloaded"
            continue
        fi
        latest="$(< "$TMP/$dir/latest")"
        fixes=0
        while read -r deb ; do
            fixes=$(( fixes + 1 ))
            if ! fetch "$deb" || ! fetch "$deb.sig" ; then
                error "$deb or its signature can't be downloaded"
            elif [[ "$(signed_by "$TMP/$deb.sig" "$TMP/$deb")" != "$FPR" ]] ; then
                error "$deb isn't signed with the expected key"
            fi
            rm -f "$TMP/$deb"
        done < <(git ls-tree -r --name-only "$PAGES" -- "$dir" | grep '\.deb$')
        if ! git cat-file -e "$PAGES:$dir/$latest" 2>/dev/null ; then
            error "$dir/latest names $latest, which doesn't exist"
        fi
        ok "$dir: $fixes fixes checked, latest $latest"
    done < <(git ls-tree -d --name-only "$PAGES" -- "$FIXES_DIR/")
fi

# --- installation script
if fetch "$INSTALLER" ; then
    builtin="$(grep -m1 'REPO_OWNER_GPG_FINGERPRINT=' "$TMP/$INSTALLER" | grep -oE '[0-9A-F]{40}' || true)"
    if [[ "$builtin" == "$FPR" ]] ; then
        ok "$INSTALLER has the expected fingerprint built in"
    else
        error "$INSTALLER has the fingerprint '${builtin:-none}' built in"
    fi
    if fetch "$INSTALLER.asc" ; then
        if [[ "$(signed_by "$TMP/$INSTALLER.asc" "$TMP/$INSTALLER")" == "$FPR" ]] ; then
            ok "$INSTALLER is signed with the expected key"
        else
            error "$INSTALLER.asc isn't a valid signature of $INSTALLER made with the expected key"
        fi
    else
        error "Can't download $INSTALLER.asc"
    fi
    branch="${BRANCH_TO_DEB:-$(git branch --show-current)}"
    blob="$(git hash-object "$TMP/$INSTALLER")"
    if [[ -n "$branch" && "$(git rev-parse -q --verify "$branch:$INSTALLER_SOURCE" 2>/dev/null)" == "$blob" ]] ; then
        ok "$INSTALLER is the committed one of branch $branch"
    elif git cat-file -e "$blob" 2>/dev/null ; then
        warn "$INSTALLER is a committed version but not the current one of branch ${branch:-none}"
    else
        error "$INSTALLER isn't any version of the git history"
    fi
else
    error "Can't download $INSTALLER"
fi

if [[ -n "$PAGES" ]] ; then
    if (( ${#PAGES_DIFFER[@]} == 0 )) ; then
        ok "All downloaded files are the ones of $PAGES_BRANCH ($(cut -c1-12 <<< "$PAGES"))"
    else
        warn "${#PAGES_DIFFER[@]} files on GitHub Pages differ from $PAGES_BRANCH, e.g. ${PAGES_DIFFER[*]:0:3}"
        echo "         Right after a publish GitHub may not have deployed it yet, check again in a few minutes"
    fi
fi

show "Errors: $ERRORS, warnings: $WARNINGS"
(( ERRORS == 0 ))

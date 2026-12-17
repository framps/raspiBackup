#!/bin/bash
# vim: set expandtab:
#######################################################################################################################
#
#    Test repository on the build machine: build test versions and serve them to a test system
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

MYSELF="$(basename "$0")"
readonly MYSELF
# the git checkout this script belongs to, its build/settings.conf is the template of the test settings.conf
GIT_TOP="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
readonly GIT_TOP
TEST_DIR="${TEST_REPO_DIR:-$HOME/raspiBackup-testRepo}"
DEFAULT_PORT=8000

usage() {
    cat <<EOF_USAGE
Usage:

    $MYSELF [-d <dir>] init [<branch>]
    $MYSELF [-d <dir>] build [<version>] [<makePackage.sh options>]
    $MYSELF [-d <dir>] withdraw <version>...
    $MYSELF [-d <dir>] list
    $MYSELF [-d <dir>] serve [<port>] [<host>]
    $MYSELF [-d <dir>] remove

Builds test versions of raspiBackup into a separate signed apt repository and serves it to a
test system. The real repository build/repo isn't touched, nothing is published.

    init       creates the test build directory <dir> (a git worktree) with a settings.conf copied
               from build/settings.conf. <branch> is the branch to build, default the current branch.
    build      builds <version> of the latest commit of the branch, signs it and adds it to the
               test repository, e.g. 0.9.1 or 0.9.2-beta1. A fix for one tester is built without
               <version>, with the VERSION of raspiBackup.sh: $MYSELF build --fix 1
    withdraw   removes these Debian versions from the test repository like publishRepo.sh --remove,
               e.g. 0.9.1 0.9.2~beta1. raspiBackup on the test system reports an installed version
               which was removed as deprecated. Build it again to add it back.
    list       lists the versions and fixes in the test repository
    serve      serves the test repository on http://<host>:<port> (default <ip address>:$DEFAULT_PORT,
               the address of the interface of the default route)
               until Ctrl-C and prints the command for the test system
    remove     removes the test build directory with its test repository

    -d <dir>   test build directory, default \$TEST_REPO_DIR or $HOME/raspiBackup-testRepo
    -h         display this help

On the test system the repository is used with useTestRepo.sh, which 'serve' offers for download.
EOF_USAGE
}

error() {
    echo "Error: $*" >&2
    exit 1
}

default_host() { # IP address of the interface of the default route, a host name often can't be resolved on the test system
    local ip
    ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{ for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit } }')"
    echo "${ip:-$(hostname)}"
}

set_conf() { # name value - sets a variable in the test settings.conf
    local conf="$TEST_DIR/build/settings.conf"
    if grep -q "^$1=" "$conf"; then
        sed -i "s|^$1=.*|$1=\"$2\"|" "$conf"
    else
        echo "$1=\"$2\"" >> "$conf"
    fi
}

get_conf() { # name - value of a variable in the test settings.conf
    # shellcheck disable=1090,1091
    (source "$TEST_DIR/build/settings.conf" && eval "echo \"\${$1:-}\"")
}

check_initialized() {
    [[ -f "$TEST_DIR/build/settings.conf" ]] || error "$TEST_DIR isn't initialized, call '$MYSELF init' first"
}

update_worktree() { # use the build scripts of the latest commit of the branch too
    local branch saved
    branch="$(get_conf BRANCH_TO_DEB)"
    [[ -n "$branch" ]] || error "BRANCH_TO_DEB isn't set in $TEST_DIR/build/settings.conf"
    # settings.conf is committed and changed here, keep the test settings across the checkout.
    # -f only discards them, repo/ and deb/ are ignored and stay
    saved="$(mktemp)"
    cp "$TEST_DIR/build/settings.conf" "$saved"
    git -C "$TEST_DIR" checkout -q -f --detach "$branch"
    cp "$saved" "$TEST_DIR/build/settings.conf"
    rm -f "$saved"
}

cmd_init() { # [branch]
    local branch="${1:-$(git -C "$GIT_TOP" branch --show-current)}"
    [[ -n "$branch" ]] || error "No branch checked out in $GIT_TOP, pass the branch to build"
    git -C "$GIT_TOP" rev-parse -q --verify "$branch^{commit}" > /dev/null || error "Unknown branch $branch"
    [[ -f "$GIT_TOP/build/settings.conf" ]] || error "$GIT_TOP/build/settings.conf with GPG_KEYID is missing"
    [[ ! -e "$TEST_DIR" ]] || error "$TEST_DIR exists already. Remove it with '$MYSELF remove' or use -d"

    # detached: a branch can't be checked out in two worktrees
    git -C "$GIT_TOP" worktree add -q --detach "$TEST_DIR" "$branch"
    cp "$GIT_TOP/build/settings.conf" "$TEST_DIR/build/settings.conf"
    set_conf BRANCH_TO_DEB "$branch"
    set_conf VERSION_RASPIBACKUP ""

    echo "Test build directory $TEST_DIR created, it builds branch $branch."
    echo "Next: $MYSELF build <version>, then $MYSELF serve"
}

cmd_build() { # [version] [makePackage.sh options]
    check_initialized
    local version=""
    if (( $# > 0 )) && [[ "$1" != -* ]]; then
        version="$1"
        shift
    fi
    # without a version VERSION of raspiBackup.sh is used, on a fix branch (e.g. 0.7.4-m_972) that's possible only for a fix
    if [[ -z "$version" && " $* " != *" --fix "* ]]; then
        error "Pass the version to build, e.g. '$MYSELF build 1.1'. Without a version only a fix can be built: '$MYSELF build --fix 1'"
    fi
    update_worktree
    set_conf VERSION_RASPIBACKUP "$version"
    (cd "$TEST_DIR/build" && ./scripts/makePackage.sh "$@")
}

cmd_withdraw() { # versions
    check_initialized
    (( $# > 0 )) || error "Pass the Debian versions to remove, e.g. '$MYSELF withdraw 0.9.1 0.9.2~beta1'"
    local version debs
    for version in "$@"; do
        debs="$(find "$TEST_DIR/build/repo/pool" -name "*_${version}_*.deb" 2>/dev/null)"
        [[ -n "$debs" ]] || error "$version isn't in the test repository, see '$MYSELF list'"
        xargs rm -f <<< "$debs"
        echo "$version removed"
    done
    update_worktree
    (cd "$TEST_DIR/build" && ./scripts/buildRepo.sh --allow-empty)
}

cmd_list() {
    check_initialized
    local repo="$TEST_DIR/build/repo"
    echo "Versions in the test repository $repo:"
    find "$repo/pool" -name '*.deb' -printf '    %f\n' 2>/dev/null | sort -V || true
    if [[ -d "$repo/fixes" ]]; then
        echo "Fixes:"
        find "$repo/fixes" -name '*.deb' -printf '    %P\n' | sort -V
    fi
}

cmd_serve() { # [port] [host]
    check_initialized
    local port="${1:-$DEFAULT_PORT}" host="${2:-$(default_host)}"
    local repo="$TEST_DIR/build/repo" url
    url="http://$host:$port"
    compgen -G "$repo/dists/*/InRelease" > /dev/null || error "The test repository is empty, call '$MYSELF build <version>' first"

    # offered for download to the test system, with the URL of this repository
    sed "s|@TEST_REPO_URL@|$url|" "$GIT_TOP/build/test/useTestRepo.sh" > "$repo/useTestRepo.sh"
    cp "$GIT_TOP/installation/raspiBackupInstall.sh" "$repo/raspiBackupInstall.sh"

    cat <<EOF_SERVE

Serving the test repository $repo on $url until Ctrl-C

On the test system:

    curl -fsSL $url/useTestRepo.sh | sudo bash -s -- on        # use the test repository, installs useTestRepo
    sudo useTestRepo refresh                                    # after a new build here
    sudo useTestRepo off                                        # back to the real repository, removes useTestRepo

On a test system switched before: curl -fsSL $url/useTestRepo.sh | sudo bash -s -- install

If the test system can't reach $host, call '$MYSELF serve $port <ip address or name>'.

EOF_SERVE
    exec python3 -m http.server "$port" --directory "$repo"
}

cmd_remove() {
    [[ -e "$TEST_DIR" ]] || error "$TEST_DIR doesn't exist"
    git -C "$GIT_TOP" worktree remove --force "$TEST_DIR"
    echo "$TEST_DIR removed"
}

while getopts ":d:h" opt; do
    case "$opt" in
        d) TEST_DIR="$OPTARG" ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done
shift $((OPTIND - 1))
TEST_DIR="$(realpath -m "$TEST_DIR")"
readonly TEST_DIR

(( $# > 0 )) || { usage; exit 1; }
command="$1"
shift

case "$command" in
    init)      cmd_init "$@" ;;
    build)     cmd_build "$@" ;;
    withdraw)  cmd_withdraw "$@" ;;
    list)      cmd_list ;;
    serve)     cmd_serve "$@" ;;
    remove)    cmd_remove ;;
    *)         usage; exit 1 ;;
esac

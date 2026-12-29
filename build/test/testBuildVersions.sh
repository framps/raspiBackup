#!/bin/bash
# vim: set expandtab:
#######################################################################################################################
#
#    Test which versions makePackage.sh builds: releases, pre-releases, hotfixes, fixes of a branch,
#    errors and the warnings of the dry run. See buildVersionScenarios.html for the scenarios.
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

set -uo pipefail

usage() {
    cat <<"EOF_USAGE"
Usage: testBuildVersions.sh [-k] [-v]

Runs makePackage.sh --dry-run of the working tree (also uncommitted changes of makePackage.sh and
scripts/common.sh) in a throwaway git repository. Its Pages branch and local repository hold fake published
versions. Every scenario checks the package version, the version raspiBackup --version shows, where
the package goes and the messages. Nothing is built, signed or published, no network is used.

    -k    keep the throwaway repository
    -v    display the output of makePackage.sh of every scenario
EOF_USAGE
}

KEEP=0
VERBOSE=0
while (( $# > 0 )); do
    case "$1" in
        -k) KEEP=1 ;;
        -v) VERBOSE=1 ;;
        -h|--help) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
    shift
done

BUILD_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.."
SANDBOX="$(mktemp -d --tmpdir raspiBackupBuildTest.XXXXXX)"
SRC="$SANDBOX/src"
PAGES="$SANDBOX/pages.git"
POOL_PATH="pool/main/r/raspibackup"
GIT=(git -c user.name=test -c user.email=test@invalid -c init.defaultBranch=work -c advice.detachedHead=false)

cleanup() {
    git -C "$SRC" worktree prune 2>/dev/null
    if (( KEEP )); then
        echo "Kept $SANDBOX"
    else
        rm -rf "$SANDBOX"
    fi
}
trap cleanup EXIT

CHECKS=0
FAILED=0
FAILED_IDS=()

# fake published versions: on the Pages branch and only in the local repository (built, not published yet)
PAGES_VERSIONS="0.7.4 0.7.5 0.7.5-1 0.7.5-m1 0.7.5.1 0.7.50 5.8 5.8-12 5.8.1~rc1"
LOCAL_VERSIONS="0.7.6 5.9~beta1"

setup() {
    mkdir -p "$SRC/build/scripts"
    "${GIT[@]}" init -q "$SRC"
    cp "$BUILD_DIR/scripts/makePackage.sh" "$SRC/build/scripts/"
    cp "$BUILD_DIR/scripts/common.sh" "$SRC/build/scripts/"
    echo 'VERSION="5.9"' > "$SRC/raspiBackup.sh"
    printf '%s\n' "build/settings.conf" "build/logs/" "build/repo/" > "$SRC/.gitignore"
    "${GIT[@]}" -C "$SRC" add -A
    "${GIT[@]}" -C "$SRC" commit -q -m "initial"

    # Pages branch with the published packages, fetched by makePackage.sh from origin
    "${GIT[@]}" init -q --bare "$PAGES"
    local pages_work="$SANDBOX/pages" v
    "${GIT[@]}" init -q "$pages_work"
    mkdir -p "$pages_work/$POOL_PATH"
    for v in $PAGES_VERSIONS; do
        touch "$pages_work/$POOL_PATH/raspibackup_${v}_all.deb"
    done
    "${GIT[@]}" -C "$pages_work" add -A
    "${GIT[@]}" -C "$pages_work" commit -q -m "pages"
    "${GIT[@]}" -C "$pages_work" push -q "$PAGES" HEAD:gh-pages
    "${GIT[@]}" -C "$SRC" remote add origin "$PAGES"

    mkdir -p "$SRC/build/repo/$POOL_PATH"
    for v in $LOCAL_VERSIONS; do
        touch "$SRC/build/repo/$POOL_PATH/raspibackup_${v}_all.deb"
    done
}

# settings.conf with the defaults of makePackage.sh and a fake key, arguments VAR=value override them
conf() {
    local VERSION_RASPIBACKUP="" DEB_REVISION="" a
    for a in "$@"; do
        local "$a"
    done
    cat > "$SRC/build/settings.conf" <<EOF_CONF
BRANCH_TO_DEB=""
VERSION_RASPIBACKUP="$VERSION_RASPIBACKUP"
DEB_REVISION="$DEB_REVISION"
FIXES=""
export PACKAGE_NAME="raspibackup"
export DIR_BIN="/usr/local/bin"
export DIR_ETC="/usr/local/etc"
export DIR_LIB="/usr/local/lib"
export DIR_SHARE="/usr/local/share"
LINTIAN_CHECK=""
VERBOSITY=normal
GPG_KEYID="0000000000000000000000000000000000000000"
GPG_KEY_UID=
REPO_SUITE=stable
REPO_PRE_RELEASE_SUITE=prerelease
REPO_COMPONENT=main
REPO_ARCHITECTURES="armhf arm64 amd64 i386"
EOF_CONF
}

# VERSION of raspiBackup.sh, committed: makePackage.sh builds only committed code
script_version() {
    echo "VERSION=\"$1\"" > "$SRC/raspiBackup.sh"
    "${GIT[@]}" -C "$SRC" commit -q -a -m "VERSION $1" --allow-empty
}

# runs makePackage.sh --dry-run with the arguments, sets OUT and RC
makepackage() {
    OUT="$(cd "$SRC" && build/scripts/makePackage.sh --dry-run "$@" 2>&1)"
    RC=$?
    if (( VERBOSE )); then
        echo "--- makePackage.sh --dry-run $*"
        sed 's/^/    /' <<< "$OUT"
    fi
}

field() { # name - value of a line of the dry run summary
    sed -n -E "s/^$1: +//p" <<< "$OUT" | head -n 1
}

ok() { # id description
    (( CHECKS++ ))
    printf '  ok      %-4s %s\n' "$1" "$2"
}

fail() { # id description details
    (( CHECKS++ ))
    (( FAILED++ ))
    FAILED_IDS+=("$1")
    printf '  FAILED  %-4s %s\n' "$1" "$2"
    printf '          %s\n' "$3"
    sed 's/^/          | /' <<< "$OUT" | grep -E 'Package:|raspiBackup\(Config\)|Repository:|Warning|Error|Note|\?\?\?' | head -n 12
}

# expect a successful dry run: package version, script version, repository (regex) and a message (regex,
# empty: "No problems found.")
expect_build() { # id description package script repository [message]
    local id="$1" desc="$2" package script repo
    package="$(field Package | cut -d' ' -f2)"
    script="$(field 'raspiBackup\(Config\)')"
    repo="$(field Repository)"
    if (( RC != 0 )); then
        fail "$id" "$desc" "rc $RC, expected 0"
    elif [[ "$package" != "$3" ]]; then
        fail "$id" "$desc" "package version '$package', expected '$3'"
    elif [[ "$script" != "$4" ]]; then
        fail "$id" "$desc" "raspiBackup --version '$script', expected '$4'"
    elif [[ ! "$repo" =~ $5 ]]; then
        fail "$id" "$desc" "repository '$repo', expected /$5/"
    elif [[ -n "${6:-}" ]] && ! grep -qE "$6" <<< "$OUT"; then
        fail "$id" "$desc" "no message /$6/"
    elif [[ -z "${6:-}" ]] && ! grep -q '^No problems found.' <<< "$OUT"; then
        fail "$id" "$desc" "unexpected warning: $(grep -m1 '^Warning' <<< "$OUT")"
    else
        ok "$id" "$desc -> $package"
    fi
}

expect_error() { # id description message
    if (( RC == 0 || RC == 42 )); then     # 42: unexpected error, see err() of common.sh
        fail "$1" "$2" "rc $RC, expected an error"
    elif ! grep -qE "$3" <<< "$OUT"; then
        fail "$1" "$2" "no message /$3/"
    else
        ok "$1" "$2 -> error"
    fi
}

expect_order() { # id versions... - each lower than the next one, as apt sorts them
    local id="$1" prev="" v
    shift
    for v in "$@"; do
        if [[ -n "$prev" ]] && ! dpkg --compare-versions "$prev" lt "$v"; then
            OUT=""
            fail "$id" "order" "$prev isn't lower than $v"
            return
        fi
        prev="$v"
    done
    ok "$id" "$(sed 's/ / < /g' <<< "$*")"
}

setup
echo "Published on the Pages branch: $PAGES_VERSIONS"
echo "Only in the local repository:  $LOCAL_VERSIONS"

echo ""
echo "Releases, pre-releases and hotfixes"
conf;                                                   script_version 5.9;           makepackage
expect_build A1 "raspiBackup.sh VERSION 5.9" 5.9 5.9 "suite stable"
conf VERSION_RASPIBACKUP=5.9.1;                                                       makepackage
expect_build A2 "VERSION_RASPIBACKUP 5.9.1 overrides raspiBackup.sh" 5.9.1 5.9.1 "suite stable"
conf DEB_REVISION=3;                                                                  makepackage
expect_build A3 "DEB_REVISION 3" 5.9-3 5.9-3 "suite stable"
conf DEB_REVISION=3;                                                                  makepackage 5.9.2
expect_build A4 "argument 5.9.2: package and scripts, DEB_REVISION ignored" 5.9.2 5.9.2 "suite stable"
conf;                                                                                 makepackage 5.9.3-beta1
expect_build A4 "argument 5.9.3-beta1: pre-release in package and scripts" 5.9.3~beta1 5.9.3-beta1 "suite prerelease"
conf;                                                   script_version 5.9-m1;        makepackage
expect_build A5 "hotfix 5.9-m1" 5.9-m1 5.9-m1 "suite stable"
conf;                                                   script_version 5.9.1-beta1;   makepackage
expect_build A6 "beta 5.9.1-beta1" 5.9.1~beta1 5.9.1-beta1 "suite prerelease"
conf;                                                   script_version 5.9.1-RC2;     makepackage
expect_build A7 "release candidate 5.9.1-RC2" 5.9.1~rc2 5.9.1-RC2 "suite prerelease"
conf DEB_REVISION=2;                                    script_version 5.9.1-beta2;   makepackage
expect_build A8 "beta 5.9.1-beta2, DEB_REVISION 2" 5.9.1~beta2-2 5.9.1-beta2-2 "suite prerelease"
conf;                                                   script_version 5.9-dev;       makepackage
expect_build A9 "development version 5.9-dev" 5.9-dev 5.9-dev "suite stable"
conf DEB_REVISION=x;                                    script_version 5.9;           makepackage
expect_error A10 "DEB_REVISION x" "DEB_REVISION has to be a number"
conf;                                                   script_version 5.9.1-alpha1;  makepackage
expect_error A11 "alpha 5.9.1-alpha1: a beta is the first pre-release" "Error: alphas aren't supported"
conf;                                                                                 makepackage 5.9.1-Alpha2
expect_error A12 "argument 5.9.1-Alpha2: a beta is the first pre-release" "Error: alphas aren't supported"

echo ""
echo "Build of a fix branch without --fix"
conf;                                                   script_version 5.8-m_972;     makepackage
expect_build B1 "VERSION 5.8-m_972" 5.8-m-972 5.8-m_972 "suite stable" "^Warning: 5.8-m-972 is a build of a fix branch"
conf;                                                                                 makepackage --no-repo
expect_build B2 "VERSION 5.8-m_972 --no-repo" 5.8-m-972 5.8-m_972 "not added"

FIX_REPO="in no suite, \./repo/fixes"
echo ""
echo "Fixes: the release in VERSION picks the base"
conf;                                                   script_version 5.8-m_972;     makepackage --fix 1
expect_build C1 "VERSION 5.8-m_972 --fix 1: base only on the Pages branch, 5.8.1~rc1 ignored" \
    5.8-12+m972.1 5.8-m_972 "$FIX_REPO/m_972/raspibackup_5.8-12\+m972.1_all.deb"
conf VERSION_RASPIBACKUP=0.7.5-m_972;                                                 makepackage --fix 2
expect_build C2 "VERSION 0.7.5-m_972 --fix 2: not 0.7.5.1 or 0.7.50, older than newest" \
    0.7.5-m1+m972.2 0.7.5-m_972 "$FIX_REPO/m_972/" "^Note: The fix is based on 0.7.5-m1, the newest release is 5.8-12"
conf VERSION_RASPIBACKUP=0.7.4-m_972;                                                 makepackage --fix 1
expect_build C3 "VERSION 0.7.4-m_972 --fix 1: base without revision gets -0" \
    0.7.4-0+m972.1 0.7.4-m_972 "$FIX_REPO/m_972/" "^Note: The fix is based on 0.7.4,"
conf VERSION_RASPIBACKUP=0.7.6-m_972;                                                 makepackage --fix 1
expect_build C4 "VERSION 0.7.6-m_972 --fix 1: base only in the local repository" \
    0.7.6-0+m972.1 0.7.6-m_972 "$FIX_REPO/m_972/" "^Note: The fix is based on 0.7.6,"
conf VERSION_RASPIBACKUP=5.9-m_972;                                                   makepackage --fix 1
expect_error C5 "VERSION 5.9-m_972 --fix 1: 5.9 is only a pre-release" \
    "Error: Release 5.9 of VERSION 5.9-m_972 isn't published"
grep -qE "Published releases: 0.7.4 0.7.5 0.7.5-1 0.7.5-m1 .*5.8-12" <<< "$OUT" \
    && ok C5 "lists the published releases" || fail C5 "lists the published releases" "list missing or wrong"
conf DEB_REVISION=5;                                    script_version 5.8-m_972;     makepackage --fix 3
expect_build C6 "VERSION 5.8-m_972, DEB_REVISION 5 --fix 3: revision ignored" \
    5.8-12+m972.3 5.8-m_972 "$FIX_REPO/m_972/raspibackup_5.8-12\+m972.3_all.deb"
mkdir -p "$SRC/build/repo/fixes/m_972"
touch "$SRC/build/repo/fixes/m_972/raspibackup_5.8-12+m972.1_all.deb"
conf;                                                                                 makepackage --fix 1
expect_error C7 "VERSION 5.8-m_972 --fix 1, try 1 exists" "Error: Try 1 of m_972 exists already"
rm -rf "$SRC/build/repo/fixes"
conf VERSION_RASPIBACKUP=5.8-m_1001;                                                  makepackage --fix 1
expect_build C8 "VERSION 5.8-m_1001 --fix 1: other branch" \
    5.8-12+m1001.1 5.8-m_1001 "$FIX_REPO/m_1001/raspibackup_5.8-12\+m1001.1_all.deb"

echo ""
echo "Wrong use of --fix"
conf;                                                   script_version 5.8;           makepackage --fix 1
expect_error D1 "VERSION 5.8 --fix 1" "Error: --fix requires VERSION of a fix branch"
conf;                                                   script_version 5.8-m_972;     makepackage --fix 1 5.8.5
expect_error D2 "--fix 1 with version argument 5.8.5" "Error: --fix computes the version"
for try in 0 abc ""; do
    if [[ -n "$try" ]]; then makepackage --fix "$try"; else makepackage --fix; fi
    expect_error D3 "--fix '${try}'" "Error: --fix requires the number of the try"
done

echo ""
echo "Warnings of the dry run (local repository)"
conf;                                                   script_version 0.7.6;         makepackage
expect_build E1 "0.7.6 is in the local repository" 0.7.6 0.7.6 "suite stable" "^Warning: 0.7.6 is already in"
conf;                                                   script_version 0.7.5.2;       makepackage
expect_build E2 "0.7.5.2 is lower than 0.7.6" 0.7.5.2 0.7.5.2 "suite stable" "^Warning: 0.7.5.2 is lower than 0.7.6 in suite stable"
conf;                                                   script_version 5.8.1-rc2;     makepackage
expect_build E3 "5.8.1-rc2 is lower than 5.9~beta1" 5.8.1~rc2 5.8.1-rc2 "suite prerelease" "^Warning: 5.8.1~rc2 is lower than 5.9~beta1 in suite prerelease"
conf;                                                   script_version 0.7.7;         makepackage
expect_build E4 "0.7.7, the higher pre-release 5.9~beta1 is in another suite" 0.7.7 0.7.7 "suite stable"

echo ""
echo "Published versions aren't built again (Pages branch)"
conf;                                                   script_version 0.7.5;         makepackage
expect_error G1 "0.7.5 is published" "Error: 0.7.5 is already published"
conf DEB_REVISION=12;                                   script_version 5.8;           makepackage
expect_error G2 "5.8-12 (DEB_REVISION 12) is published" "Error: 5.8-12 is already published"
conf DEB_REVISION=13;                                   script_version 5.8;           makepackage
expect_build G3 "5.8-13 (DEB_REVISION 13) isn't published" 5.8-13 5.8-13 "suite stable"
conf;                                                   script_version 0.7.5;         makepackage --no-repo
expect_build G4 "0.7.5 with --no-repo: not added, not refused" 0.7.5 0.7.5 "not added"
conf;                                                   script_version 5.8.1-rc1;     makepackage
expect_error G5 "pre-release 5.8.1~rc1 is published" "Error: 5.8.1~rc1 is already published"
conf DEB_REVISION=11;                                   script_version 5.8;           makepackage
expect_error G6 "5.8-11 is lower than the published 5.8-12" "Error: 5.8-11 is lower than 5.8-12, which is already published"
conf;                                                   script_version 0.7.5;         makepackage 0.7.5
expect_error G7 "0.7.5 itself is published" "Error: 0.7.5 is already published"
conf DEB_REVISION=2;                                    script_version 0.7.5;         makepackage
expect_error G8 "0.7.5-2 is lower than the published hotfix 0.7.5-m1" "Error: 0.7.5-2 is lower than 0.7.5-m1, which is already published"
conf;                                                   script_version 0.7.4-m1;      makepackage
expect_build G9 "hotfix 0.7.4-m1 of the published 0.7.4, not refused" 0.7.4-m1 0.7.4-m1 "suite stable" "^Warning: 0.7.4-m1 is lower than 0.7.6"

echo ""
echo "Next free DEB_REVISION (release.sh release -n)"
next_revision() { # id description version current expected
    local next
    next="$(cd "$SRC/build" && source ./scripts/common.sh && next_deb_revision . "$3" "$4")"
    OUT="$next"
    if [[ "$next" == "$5" ]]; then ok "$1" "$2 -> $next"; else fail "$1" "$2" "$next, expected $5"; fi
}
next_revision N1 "5.8, current 3, 5.8-12 is published" 5.8 3 13
next_revision N2 "5.8, current 13, higher than the published ones" 5.8 13 14
next_revision N3 "5.8, current empty" 5.8 "" 13
next_revision N4 "0.7.5, the hotfix 0.7.5-m1 is no revision" 0.7.5 0 2
next_revision N5 "5.9, nothing published" 5.9 4 5
next_revision N6 "0.7.50 isn't a revision of 0.7.5" 0.7.5 1 2

echo ""
echo "Order of fixes (dpkg --compare-versions)"
expect_order F1 0.7.5 0.7.5-0+m972.1 0.7.5-0+m972.2 0.7.5-1
expect_order F2 0.7.5-1 0.7.5-1+m972.1 0.7.5-2
expect_order F3 0.7.5-m1 0.7.5-m1+m972.1 0.7.5-m1+m972.2 0.7.5-m2
expect_order F4 0.7.5-m1+m972.9 0.7.5-m1+m972.10
expect_order F5 0.7.5-m9+m972.1 0.7.5-m10
expect_order F6 5.8-12+m972.1 5.8-13 5.8-m1 5.8.1~beta1 5.8.1~rc1 5.8.1
expect_order F7 0.7.5-m1+m972.2 0.7.6~beta1 0.7.6 5.8-12

echo ""
if (( FAILED )); then
    echo "FAILED: $FAILED of $CHECKS checks (${FAILED_IDS[*]})"
    exit 1
fi
echo "PASSED: $CHECKS checks"

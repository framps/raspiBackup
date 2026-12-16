#!/bin/bash
# vim: set expandtab:
#######################################################################################################################
#
#    Publish the signed raspiBackup apt repository on GitHub Pages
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

        scripts/publishRepo.sh [options]

Called by release.sh: 'release.sh publish' and 'release.sh release' (--dry-run, --no-push),
'release.sh remove' (--remove, --remove-pattern, --remove-fix) and 'release.sh list' (--list).

Publishes the apt repository in 'repo' together with raspiBackupInstall.sh
on the GitHub Pages branch, i.e. https://<owner>.github.io/raspiBackup
raspiBackupInstall.sh is taken from the committed code of BRANCH_TO_DEB of settings.conf
(empty: current branch), like the packages. Local changes aren't published.

Steps:

    - fetch the Pages branch from GitHub (created on first use)
    - copy packages already published there but missing in 'repo' back into 'repo',
      so no published version gets lost when building on another system
    - delete the packages of the versions given with --remove or matched by --remove-pattern from 'repo'
    - delete the fixes of the branches given with --remove-fix from 'repo'
    - recreate and sign the repository index (buildRepo.sh)
    - sign raspiBackupInstall.sh (raspiBackupInstall.sh.asc), users verify it before running it
    - replace the contents of the Pages branch by 'repo' and push it. That includes the fixes
      of branches for one tester in 'repo/fixes/<branch>' (makePackage.sh --fix), which are in no suite

Git tags and GitHub releases aren't created, that's done manually.

GitHub Pages has to be enabled once for the Pages branch:
Repository settings -> Pages -> Deploy from a branch -> gh-pages, / (root)

Options:

    --dry-run            show what would be published and removed, then exit.
                         Nothing is signed, changed, committed or pushed.
    --list               list the versions published on the Pages branch with their suite
                         and the ones in 'repo' not yet published, then exit
    --no-push            create the commit but don't push it
    --remove <version>   unpublish this version, can be used multiple times
                         e.g. --remove 5.8.2-beta or --remove 5.8.2~beta
                         Systems which installed it keep it, raspiBackup warns them at the start of
                         every run that the version has a severe bug (RBK0135W). So remove only versions
                         with a severe bug and publish a higher version to replace it. A pre-release older
                         than a release can be removed without the warning, its users get the release.
                         Fixes for one tester (e.g. 5.8-12+m972.1) are in no suite, use --remove-fix.
    --remove-pattern <pattern>
                         unpublish all versions matching the pattern, can be used multiple times.
                         A pattern like for file names in the shell: '*' any text, '?' one character,
                         '[0-9]' one of the characters, everything else is literal, also the dot.
                         It has to match the whole Debian version as listed by --list, e.g.
                         '*beta*' removes all betas, '5.8-*' 5.8-1, 5.8-2, ... but not 5.8 and 5.8.1,
                         '5.8.1~*' all pre-releases of 5.8.1. Quote it, otherwise the shell may
                         replace it by file names. Check it with --dry-run first.
                         Removing all versions is refused.
    --remove-fix <branch>
                         unpublish all fixes of a fix branch, e.g. --remove-fix m_972, after the
                         tester installed the release with the fix. Can be used multiple times.
    -h | --help          display this short help

EOF_USAGE
}

# sort Debian versions read from stdin in the order of apt, sort -V doesn't (it sorts 0.7.5 after 0.7.5-m1)
sort_debian_versions() {
    local v i sorted=()
    while read -r v; do
        [[ -z "$v" ]] && continue
        i=${#sorted[@]}
        while (( i > 0 )) && dpkg --compare-versions "${sorted[i-1]}" gt "$v"; do
            sorted[i]="${sorted[i-1]}"
            i=$(( i - 1 ))
        done
        sorted[i]="$v"
    done
    if (( ${#sorted[@]} > 0 )) ; then
        printf '%s\n' "${sorted[@]}"
    fi
}

# list fixes of branches read from stdin as "<branch>/<deb file name>", one per line, as "<version> <branch> [<note>]"
list_fixes() {
    local note="${1:-}" path
    sort -V | while read -r path; do
        [[ -z "$path" ]] && continue
        printf '%-24s %-10s %s\n' "$(sed -E 's/^[^_]*_([^_]*)_.*/\1/' <<< "${path##*/}")" "${path%%/*}" "$note"
    done
}

# fixes in 'repo' as "<branch>/<deb file name>"
local_fixes() {
    if [[ -d "$REPO/$FIXES_DIR" ]] ; then
        (cd "$REPO/$FIXES_DIR" && find . -mindepth 2 -maxdepth 2 -name '*.deb' | sed 's|^\./||')
    fi
}

# fixes published on the fetched Pages branch (FETCH_HEAD) as "<branch>/<deb file name>"
published_fixes() {
    { git ls-tree -r --name-only --full-tree FETCH_HEAD "$FIXES_DIR" 2>/dev/null || true; } | sed -n "s|^$FIXES_DIR/||; /\.deb\$/p"
}

# list deb file names (one per line, without path) as "<version> <suite> [<note>]"
list_versions() {
    local note="${1:-}"
    sed -E 's/^[^_]*_([^_]*)_.*/\1/' | sort -u | sort_debian_versions | while read -r version; do
        if [[ "$version" == *~* ]] ; then
            printf '%-24s %-10s %s\n' "$version" "${REPO_PRE_RELEASE_SUITE:-prerelease}" "$note"
        else
            printf '%-24s %-10s %s\n' "$version" "${REPO_SUITE:-stable}" "$note"
        fi
    done
}

# fix branches with a fix (published or in 'repo') whose version matches the shell pattern $1, separated by blanks
fix_branches_matching() {
    local pattern="$1" path version
    # grep fails without any fix, with pipefail the function would fail and set -e end the script silently
    { published_fixes; local_fixes; } | { grep -v '^$' || true; } | sort -u | while read -r path; do
        version="$(sed -E 's/^[^_]*_([^_]*)_.*/\1/' <<< "${path#*/}")"
        # shellcheck disable=SC2053 # the pattern isn't quoted, it's a pattern
        if [[ "$version" == $pattern ]] ; then
            echo "${path%%/*}"
        fi
    done | sort -u | tr '\n' ' ' | sed 's/ $//'
}

# adds the versions of the packages in directory $1 matching the shell patterns of --remove-pattern to REMOVE,
# the whole version has to match
resolve_remove_patterns() {
    local dir="$1" pattern versions matched version branches
    (( ${#REMOVE_PATTERNS[@]} > 0 )) || return 0
    versions="$(find "$dir" -name '*.deb' -printf '%f\n' | sed -E 's/^[^_]*_([^_]*)_.*/\1/' | sort -u | sort_debian_versions)"
    for pattern in "${REMOVE_PATTERNS[@]}"; do
        matched=""
        while read -r version; do
            # shellcheck disable=SC2053 # the pattern isn't quoted, it's a pattern
            [[ -n "$version" && "$version" == $pattern ]] && matched+="$version"$'\n'
        done <<< "$versions"
        matched="${matched%$'\n'}"
        if [[ -z "$matched" ]] ; then
            branches="$(fix_branches_matching "$pattern")"
            if [[ -n "$branches" ]] ; then
                echo "Error: '$pattern' matches only fixes for one tester of $branches, which are in no suite."
                echo "       Remove the fixes of a branch with 'release.sh remove --fix-branch <branch>', e.g. --fix-branch ${branches%% *}"
                exit 1
            fi
            echo "Error: No version matches '$pattern'. Available versions:"
            find "$dir" -name '*.deb' -printf '%f\n' | list_versions
            exit 1
        fi
        echo "Versions matching '$pattern': $(tr '\n' ' ' <<< "$matched")"
        while read -r version; do
            grep -qxF -- "$version" <<< "$(printf '%s\n' "${REMOVE[@]}")" || REMOVE+=("$version")
        done <<< "$matched"
    done
    # nothing would be left, buildRepo.sh would publish an empty repository
    if [[ -z "$(grep -vxF -f <(printf '%s\n' "${REMOVE[@]}") <<< "$versions" || true)" ]] ; then
        echo "Error: the patterns would remove all versions of the repository"
        exit 1
    fi
}

installer_check() { # tells where raspiBackupInstall.sh comes from, false if the branch doesn't have it
    local commit
    if [[ -z "$INSTALLER_BRANCH" ]] || ! commit="$(git rev-parse -q --verify "$INSTALLER_BRANCH^{commit}" 2>/dev/null)" \
        || ! git cat-file -e "$commit:$INSTALLER_SOURCE" 2>/dev/null ; then
        echo "Error: No committed $INSTALLER_SOURCE in branch '${INSTALLER_BRANCH:-none, detached HEAD}'. Set BRANCH_TO_DEB in 'settings.conf'."
        return 1
    fi
    echo "$INSTALLER from branch $INSTALLER_BRANCH, commit $(cut -c1-12 <<< "$commit")"
    if ! git diff --quiet "$commit" -- "../$INSTALLER_SOURCE" ; then
        echo "Warning: The local $INSTALLER differs from branch $INSTALLER_BRANCH. Only the committed one is published."
    fi
}

# show what a run would publish and remove without signing, changing or pushing anything
dry_run() {
    local name path version note suite
    local published_names=() removed_versions=()

    DRY_RUN_DIR="$(mktemp --tmpdir -d raspiBackup_dryrun.XXXXXX)"
    trap 'rm -rf "$DRY_RUN_DIR"' EXIT

    show "Dry run: nothing is signed, changed, committed or pushed"

    # the packages a run would publish: the published ones, the ones in 'repo' and minus the removed ones
    if git fetch -q "$PAGES_REMOTE" "$PAGES_BRANCH" 2>/dev/null ; then
        while read -r path; do
            name="${path##*/}"
            git show "FETCH_HEAD:$path" > "$DRY_RUN_DIR/$name"
            published_names+=("$name")
        done < <({ git ls-tree -r --name-only --full-tree FETCH_HEAD pool 2>/dev/null || true; } | grep '\.deb$' || true)
        echo "Published on $PAGES_REMOTE/$PAGES_BRANCH: ${#published_names[@]} packages"
    else
        echo "$PAGES_BRANCH doesn't exist yet and would be created"
    fi
    if [[ -d "$REPO/pool" ]] ; then
        find "$REPO/pool" -name '*.deb' -exec cp -f -t "$DRY_RUN_DIR" {} +
    fi

    resolve_remove_patterns "$DRY_RUN_DIR"
    for version in "${REMOVE[@]}"; do
        mapfile -t debs < <(find "$DRY_RUN_DIR" -name "${PACKAGE_NAME}_${version}_*.deb")
        if (( ${#debs[@]} == 0 )) ; then
            echo "Error: Version $version isn't in the repository. Available versions:"
            find "$DRY_RUN_DIR" -name '*.deb' -printf '%f\n' | list_versions
            exit 1
        fi
        rm -f "${debs[@]}"
        removed_versions+=("$version")
    done

    echo ""
    echo "Would publish:"
    echo ""
    while read -r version; do
        name="$(find "$DRY_RUN_DIR" -name "${PACKAGE_NAME}_${version}_*.deb" -printf '%f\n' | head -n 1)"
        suite="${REPO_SUITE:-stable}"
        [[ "$version" == *~* ]] && suite="${REPO_PRE_RELEASE_SUITE:-prerelease}"
        note=""
        grep -qxF -- "$name" <<< "$(printf '%s\n' "${published_names[@]}")" || note="(new)"
        printf '%-24s %-10s %s\n' "$version" "$suite" "$note"
    done < <(find "$DRY_RUN_DIR" -name '*.deb' -printf '%f\n' | sed -E 's/^[^_]*_([^_]*)_.*/\1/' | sort -u | sort_debian_versions)
    if (( ${#removed_versions[@]} > 0 )) ; then
        echo ""
        echo "Would remove: ${removed_versions[*]}"
    fi

    # fixes of branches for one tester: the published ones and the ones in 'repo' minus the removed branches
    local fixes_published path branch
    fixes_published="$(published_fixes)"
    for branch in "${REMOVE_FIXES[@]}"; do
        if ! grep -q "^$branch/" <<< "$fixes_published"$'\n'"$(local_fixes)" ; then
            echo "Error: There are no fixes of branch $branch"
            exit 1
        fi
    done
    { echo "$fixes_published"; local_fixes; } | { grep -v '^$' || true; } | sort -u | sort -V | while read -r path; do
        grep -qxF -- "${path%%/*}" <<< "$(printf '%s\n' "${REMOVE_FIXES[@]}")" && continue
        if grep -qxF -- "$path" <<< "$fixes_published" ; then
            list_fixes <<< "$path"
        else
            list_fixes "(new)" <<< "$path"
        fi
    done > "$DRY_RUN_DIR/fixes"
    if [[ -s "$DRY_RUN_DIR/fixes" ]] ; then
        echo ""
        echo "Would publish fixes for testers (in no suite, installed with raspiBackupConfig -F <branch>):"
        echo ""
        cat "$DRY_RUN_DIR/fixes"
    fi
    if (( ${#REMOVE_FIXES[@]} > 0 )) ; then
        echo ""
        echo "Would remove the fixes of: ${REMOVE_FIXES[*]}"
    fi

    echo ""
    installer_check || exit 1

    echo ""
    echo "A real run asks for the passphrase of key $GPG_KEYID to sign the repository and $INSTALLER."
}

# all paths are relative to build/, the parent directory, the script can be called from any directory
cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.."

# shellcheck disable=1091
source ./scripts/common.sh
# shellcheck disable=1091
source ./settings.conf

PAGES_REMOTE="${PAGES_REMOTE:-origin}"
PAGES_BRANCH="${PAGES_BRANCH:-gh-pages}"

PUSH=1
LIST=0
DRY_RUN=0
REMOVE=()
REMOVE_PATTERNS=()
REMOVE_FIXES=()
while (( $# > 0 )); do
    case "$1" in
        -h|--help) usage
                   exit
                   ;;
        --dry-run) DRY_RUN=1
                   shift
                   ;;
        --list) LIST=1
                shift
                ;;
        --no-push) PUSH=0
                   shift
                   ;;
        --remove) if (( $# < 2 )) || [[ -z "$2" ]] ; then
                      echo "Error: Missing version for --remove!"
                      exit 1
                  fi
                  # same conversion as makePackage.sh: 0.7.5-beta1 -> 0.7.5~beta1, 0.7.4-m_972 -> 0.7.4-m-972
                  version="$(sed -E 's/-(beta|rc)/~\L\1/I; s/_/-/g' <<< "$2")"
                  # a fix for one tester (makePackage.sh --fix) is in no suite, --remove-fix removes it
                  if is_fix_version "$version" ; then
                      branch="m_$(sed -E 's/.*\+m([0-9]+)\.[0-9]+$/\1/' <<< "$version")"
                      echo "Error: $version is a fix of branch $branch for one tester, which is in no suite."
                      echo "       Remove the fixes of the branch with 'release.sh remove --fix-branch $branch'"
                      exit 1
                  fi
                  REMOVE+=("$version")
                  shift 2
                  ;;
        --remove-pattern) if (( $# < 2 )) || [[ -z "$2" ]] ; then
                            echo "Error: Missing pattern for --remove-pattern!"
                            exit 1
                        fi
                        REMOVE_PATTERNS+=("$2")
                        shift 2
                        ;;
        --remove-fix) if (( $# < 2 )) || [[ ! "$2" =~ ^m_[0-9]+$ ]] ; then
                          echo "Error: --remove-fix requires a fix branch like m_972!"
                          exit 1
                      fi
                      REMOVE_FIXES+=("$2")
                      shift 2
                      ;;
        *) echo "Error: Unknown option '$1'!"
           exit 1
           ;;
    esac
done

trap 'err $?' ERR

# raspiBackupInstall.sh is published from the branch the packages are built from (BRANCH_TO_DEB, empty = current branch),
# committed code only like makePackage.sh: every new user runs it, so an uncommitted change must never be published
INSTALLER="raspiBackupInstall.sh"                       # published in the root of the Pages branch
INSTALLER_SOURCE="installation/$INSTALLER"              # in the git repository
INSTALLER_BRANCH="${BRANCH_TO_DEB:-$(git branch --show-current)}"

if (( DRY_RUN )) ; then
    dry_run
    exit 0
fi

if (( LIST )) ; then
    published=""
    if git fetch -q "$PAGES_REMOTE" "$PAGES_BRANCH" 2>/dev/null ; then
        published="$({ git ls-tree -r --name-only --full-tree FETCH_HEAD pool 2>/dev/null || true; } | sed -n 's|.*/||; /\.deb$/p')"
        echo "Published on $PAGES_REMOTE/$PAGES_BRANCH ($(git log -1 --format=%cd FETCH_HEAD)):"
        echo ""
        if [[ -n "$published" ]] ; then
            list_versions <<< "$published"
        else
            echo "none"
        fi
    else
        echo "$PAGES_BRANCH doesn't exist yet, nothing published"
    fi
    if [[ -d "$REPO/pool" ]] ; then
        local_only="$(comm -13 <(sort <<< "$published") <(find "$REPO/pool" -name '*.deb' -printf '%f\n' | sort))"
        if [[ -n "$local_only" ]] ; then
            echo ""
            echo "In $REPO but not yet published:"
            echo ""
            list_versions "(local)" <<< "$local_only"
        fi
    fi
    fixes_published="$(published_fixes)"
    fixes_local_only="$(comm -13 <(sort <<< "$fixes_published") <(local_fixes | sort) | grep -v '^$' || true)"
    if [[ -n "$fixes_published$fixes_local_only" ]] ; then
        echo ""
        echo "Fixes for testers (in no suite, installed with raspiBackupConfig -F <branch>):"
        echo ""
        if [[ -n "$fixes_published" ]] ; then
            list_fixes <<< "$fixes_published"
        fi
        if [[ -n "$fixes_local_only" ]] ; then
            list_fixes "(local)" <<< "$fixes_local_only"
        fi
    fi
    exit 0
fi

# before anything is signed or changed
installer_check || exit 1

PAGES=$(mktemp --tmpdir -d raspiBackup_pages.XXXXXX)
readonly PAGES
trap 'git worktree remove --force "$PAGES" 2>/dev/null || true; rm -rf "$PAGES"' EXIT

show "Fetch $PAGES_REMOTE/$PAGES_BRANCH"

parent=""
if git fetch "$PAGES_REMOTE" "$PAGES_BRANCH" 2>/dev/null ; then
    parent="$(git rev-parse FETCH_HEAD)"
    git worktree add --detach "$PAGES" "$parent"
    # get back published packages and by-hash files missing locally
    mkdir -p "$REPO"
    # keep local files, -n is deprecated since coreutils 9.3 which added --update=none
    cp_keep=(-n)
    if cp --update=none --help > /dev/null 2>&1 ; then
        cp_keep=(--update=none)
    fi
    for dir in pool dists "$FIXES_DIR" ; do
        if [[ -d "$PAGES/$dir" ]] ; then
            cp -a "${cp_keep[@]}" "$PAGES/$dir" "$REPO/"
        fi
    done
else
    echo "$PAGES_BRANCH doesn't exist yet and will be created"
    git worktree add --detach "$PAGES"
fi

removed=""
resolve_remove_patterns "$REPO/pool"
if (( ${#REMOVE[@]} > 0 )) ; then
    show "Remove versions ${REMOVE[*]}"
    for version in "${REMOVE[@]}"; do
        mapfile -t debs < <(find "$REPO/pool" -name "${PACKAGE_NAME}_${version}_*.deb")
        if (( ${#debs[@]} == 0 )) ; then
            echo "Error: Version $version isn't in the repository. Available versions:"
            find "$REPO/pool" -name '*.deb' -printf '%f\n' | list_versions
            exit 1
        fi
        rm -v "${debs[@]}"
    done
    removed="${REMOVE[*]}"
fi

for branch in "${REMOVE_FIXES[@]}"; do
    show "Remove fixes of $branch"
    if [[ ! -d "$REPO/$FIXES_DIR/$branch" ]] ; then
        echo "Error: There are no fixes of branch $branch. Branches with fixes:"
        local_fixes | list_fixes
        exit 1
    fi
    rm -rv "${REPO:?}/$FIXES_DIR/$branch"
    removed="${removed:+$removed }fixes of $branch"
done

# removing the last version leaves an empty pool, which buildRepo.sh refuses otherwise
./scripts/buildRepo.sh ${removed:+--allow-empty}

show "Create commit for $PAGES_BRANCH"

git -C "$PAGES" rm -r -q --ignore-unmatch .
git -C "$PAGES" clean -fdxq
cp -a "$REPO/." "$PAGES/"
git show "$INSTALLER_BRANCH:$INSTALLER_SOURCE" > "$PAGES/$INSTALLER"
chmod 755 "$PAGES/$INSTALLER"
# Users verify the installer before running it, with the key also published apart from GitHub. The key built into the
# installer then verifies everything else
show "Sign $INSTALLER"
gpg --yes --local-user "$GPG_KEYID" --digest-algo SHA512 --armor --detach-sign --output "$PAGES/$INSTALLER.asc" "$PAGES/$INSTALLER"
if ! gpgv --keyring "$REPO/${PACKAGE_NAME}-archive-keyring.gpg" "$PAGES/$INSTALLER.asc" "$PAGES/$INSTALLER" ; then
    echo "Error: The signature of $INSTALLER can't be verified with the published key"
    exit 1
fi
# serve all files as they are
touch "$PAGES/.nojekyll"

git -C "$PAGES" add -A -f
versions="$(cd "$REPO" && find pool -name '*.deb' -printf '%f\n' | sed -E 's/^[^_]*_([^_]*)_.*/\1/' | sort_debian_versions | tr '\n' ' ')"
fixes="$(local_fixes | list_fixes | awk '{ print $1 }' | tr '\n' ' ')"
tree="$(git -C "$PAGES" write-tree)"
# signed, so users can verify the published raspiBackupInstall.sh (commit-tree ignores commit.gpgsign)
commit="$(git -C "$PAGES" commit-tree -S"$GPG_KEYID" "$tree" ${parent:+-p "$parent"} -m "Publish raspiBackup apt repository" -m "Versions: $versions" ${fixes:+-m "Fixes for testers: $fixes"} ${removed:+-m "Removed: $removed"})"
git log --stat -1 "$commit" | tail -n 25

if (( PUSH )) ; then
    show "Push to $PAGES_REMOTE/$PAGES_BRANCH"
    git push "$PAGES_REMOTE" "$commit:refs/heads/$PAGES_BRANCH"
else
    echo ""
    echo "Not pushed. To push use: git push $PAGES_REMOTE $commit:refs/heads/$PAGES_BRANCH"
fi

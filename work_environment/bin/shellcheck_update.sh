#!/bin/bash

myname=$(basename "$0")
readonly myname

ver_dir=~/.shellcheck
readonly ver_dir

list=false
version='latest'
delete='unset'

usage() {
  cat << EO_USAGE

Usage: $myname [options]

Manage shellcheck local availability with symlink in ~/bin.
Uses the linux.x86_64.tar.xz version.

OPTIONS:
  -v, --version VER  Use specific version of shellcheck.
                     Current: ${version}

  -l, --list         Show available downloaded versions and exit.
                     Current: ${list}

  -d, --delete VER   Delete specific version of shellcheck.
                     Current: ${delete}

  -h, --help         Show this message and exit

NOTES:
* Will download specific version if not available locally (including latest).
* Stores extracted versions in ~/.shellcheck/
* Creates symlink at ~/.shellcheck/selected pointing to selected version.
* When deleting, will point symlink at newest remaining version.

EXAMPLE:
  Simply ensure latest:    $myname
  Use specific version:    $myname --version v0.11.0
  Delete a version:        $myname --delete v0.11.0
  List available versions: $myname --list

EO_USAGE
  exit
}

exit_err() { echo -e "$@" 1>&2 ; exit 1 ; }

while (( $# > 0 )); do
  ARG=$1 ; shift
  case "$ARG" in
    *=* ) ARGV=${ARG#*=} ; myshift=':'     ;;
    *   ) ARGV=${1:-}    ; myshift='shift' ;;
  esac
  case "$ARG" in
    -v | --version* ) version=$ARGV ; $myshift     ;;
    -l | --list     ) list=true                    ;;
    -d | --delete*  ) delete=$ARGV  ; $myshift     ;;
    -h | --help*    ) usage                        ;;
    *               ) exit_err "Unknown arg: $ARG" ;;
  esac
done

# Ensure version is in expected format.
grep -Eq -e '^latest$' -e '^v[0-9]+\.[0-9]+\.[0-9]$' <<<"$version" \
|| exit_err "Version is not in correct format: vN.N.N"

# #############################################################################
# Function junction
#

declare -a current_versions=()
get_local_versions() {
  mapfile -t current_versions < <(
    find "${ver_dir}" -maxdepth 1 -mindepth 1 -type d \
    | sed 's/.*shellcheck-//' \
    | while IFS= read -r line ; do
        [[ $line =~ (^|/)v[0-9]+\.[0-9]+\.[0-9]+$ ]] && echo "${line##*/}"
      done
  )
}

have_ver() {
  local ver_search=${1:-}
  [ -z "${ver_search}" ] && return 1
  for ((x=0;x<${#current_versions[@]};x++)) ; do
    [ "${ver_search}" == "${current_versions[$x]}" ] && return 0
  done
  return 1
}

# #############################################################################
# Work it
#

# Ensure directory exists
mkdir -p "${ver_dir}"
cd "${ver_dir}"

get_local_versions

if $list ; then
  echo 'Locally available versions:'
  printf -- '- %s\n' "${current_versions[@]}"
  exit
fi

# Convert 'latest' to real version.

# Delete or download
if [ "$delete" == 'unset' ] ; then
  if [ "${version}" == 'latest' ] ; then
    version=$(
      curl -s https://api.github.com/repos/koalaman/shellcheck/releases/latest \
      | jq -r .tag_name
    )
    echo "Latest is ${version}."
  fi
  if have_ver "$version" ; then
    echo "Shellcheck version ${version} already available."
  else
    echo "Downloading shellcheck version ${version}"
    download_url=$(
      curl -sq "https://api.github.com/repos/koalaman/shellcheck/releases/${version}" \
      | jq -r '.assets[] | select(.name | contains("linux.x86_64.tar.xz")) | .browser_download_url'
    )
    curl -sqLo- "${download_url}" | tar -xJ
  fi
else
  delete="shellcheck-${delete}"
  if [ -d "${ver_dir}/${delete}" ] ; then
    echo "Deleteing ${delete} ..."
    rm -rf "${ver_dir:?}/${delete}"
  else
    exit_err "Version ${delete} not found in ~/.shellcheck."
  fi
fi

get_local_versions

if (( ${#current_versions[@]} == 0 )) ; then
  echo "No versions to setup symlinks for."
  exit
fi

if [ "$delete" == 'unset' ] ; then
  echo "Setting shellcheck to version ${version} ..."
  ln -Tfs "shellcheck-${version}" selected
else
  echo "Setting shellcheck to newest available version ${current_versions[-1]} ..."
  ln -Tfs "shellcheck-${current_versions[-1]}" selected
fi
ln -fs "${ver_dir}/selected/shellcheck" ~/bin/shellcheck

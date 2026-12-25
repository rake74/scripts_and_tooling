#!/bin/bash

myname=$(basename "$0")
readonly myname

home=~
[ -z "${home}" ] && home=$(getent passwd "$USER" | cut -d: -f6)
readonly home

gitlab_group_clone=gitlab_group_clone.sh

# ------------------------------------
# Var Wrangling Begins
#
GITLAB_SERVERS=()
ALL_BRANCHES=false
DEBUG=false
conf_file="${home}/.config/${gitlab_group_clone%.*}"
[ -e "${conf_file}" ] && source "${conf_file}"
#
# Var Wrangling Ends.
# ------------------------------------

# To make help output here more useful.
avail_orgs=$(
  ${gitlab_group_clone} --help | grep -o 'Available orgs:.*'
)
branch_list=$(
  ${gitlab_group_clone} --help | grep -o 'Branch list:.*'
)

usage() {
  cat << EO_USAGE

Usage: $myname [OPTIONS]

Uses ${gitlab_group_clone} to update group(s) repos.

OPTIONS:
  -g, gitlab ORG      Select predefined GitLab organization(s),
                      Comma separated, may be repeated.
                      ${avail_orgs}
                      (See ${gitlab_group_clone} --help)
                      Will default to 'TBD' if unset.

  -a, --all-branches  Update remote branches that match below list and the
                      current branch:
                      ${branch_list}
                      (See ${gitlab_group_clone} --help)

  -d, --debug         Pass --debug argument to ${gitlab_group_clone}
                      Current: $DEBUG

  -h, --help          Show this message and exit

This script will:
  Get the list of groups from from each server, ${GITLAB_SERVER}:
    ${gitlab_group_clone} --list --gitlab ${GITLAB_SERVER}
  .. and for each to clone/update:
    ${gitlab_group_clone} --update --no-subgroups --gitlab ${GITLAB_SERVER} --group GROUP
  .. with the additional argument --all-branch if set here.

EO_USAGE
  exit
}

exit_err() { echo -e "$@" ; exit 1 ; }

add_server() {
  mapfile -t GITLAB_SERVERS < <(
    ( echo -e "${1//,/\\n}"
      echo -e "${1// /\\n}"
      printf '%s\n' "${GITLAB_SERVERS[@]}"
    ) | sort -Vu | grep -v '^$'
  )
}

while (( $# > 0 )); do
  ARG=$1 ; shift
  case "$ARG" in
    *=* ) ARGV=${ARG#*=} ; myshift=':'     ;;
    *   ) ARGV=${1:-}    ; myshift='shift' ;;
  esac
  case "$ARG" in
    -g | --gitlab*      ) add_server "${ARGV}" ; $myshift ;;
    -a | --all-branches ) ALL_BRANCHES=true               ;;
    -d | --debug        ) DEBUG=true                      ;;
    -h | --help*        ) usage                           ;;
    *                   ) exit_err "Unknown arg: $ARG"    ;;
  esac
done

MAIN_START=$(date +%s)

(( ${#GITLAB_SERVERS[@]} == 0 )) \
&& add_server 'TBD'

if [ "$ALL_BRANCHES" == 'true' ]
  then all_branches='--all-branches'
  else all_branches=''
fi

if $DEBUG
  then debug_opt='--debug'
  else debug_opt=''
fi

for ((G=0;G<${#GITLAB_SERVERS[@]};G++)) ; do
  GITLAB_SERVER=${GITLAB_SERVERS[$G]}
  if (( ${#GITLAB_SERVERS[@]} > 1 )) ; then
    G_START=$(date +%s)
    G_prompt="[${GITLAB_SERVER} - $((G+1))/${#GITLAB_SERVERS[@]}]"
  else
    G_prompt="[${GITLAB_SERVER}]"
  fi

  set -o pipefail
  mapfile -t GL_GROUPS < <(
    ${gitlab_group_clone} --list --quiet ${debug_opt} --no-headers --no-subgroups --gitlab "${GITLAB_SERVER}" \
    | awk '{print $2}'
  ) || exit 1

  (( ${#GL_GROUPS[@]} == 0 )) && continue

  COUNT=${#GL_GROUPS[@]}

  echo "${myname^^} ${G_prompt} Found ${#GL_GROUPS[@]} groups: ${GL_GROUPS[*]}"

  for (( x=0;x<COUNT;x++ )) ; do
    GL_GROUP=${GL_GROUPS[$x]}
    START=$(date +%s)

    echo "[$((x+1))/$COUNT] ${myname^^} ${G_prompt} Starting update for group ${GL_GROUP}"

    ${gitlab_group_clone} --update --quiet ${debug_opt} --no-headers --no-subgroups --gitlab "${GITLAB_SERVER}" --group "${GL_GROUP}" ${all_branches}

    END=$(date +%s)
    SECONDS=$(( END - START ))

    echo "[$((x+1))/$COUNT] ${myname^^} ${G_prompt} Finished update for group ${GL_GROUP} in $(( END - START )) seconds."
  done
  if (( ${#GITLAB_SERVERS[@]} > 1 )) ; then
    G_END=$(date +%s)
    echo "${myname^^} ${G_prompt} Elapsed time $(( G_END - G_START )) seconds."
  fi
done

MAIN_END=$(date +%s)

echo "Total elapsed time: $(( MAIN_END - MAIN_START )) seconds."

#!/bin/bash

# Define gitlab parameters, supporting env vars.

# Ensure we know where home is.
home=~
[ -z "${home}" ] && home=$(getent passwd "$USER" | cut -d: -f6)
readonly home

# Set script name for help output.
myname=$(basename "$0")
readonly myname

# ------------------------------------
# Var Wrangling Begins
#
# GITLAB_SERVERS must be an associative array.
if [[ ! "$(declare -p GITLAB_SERVERS 2>/dev/null)" == "declare -A" ]] ; then
  # All elements here based on name to use and the gitlab url
  # e.g.: [NAME]="gitlab.url.here" [NAME2]="gitlab2.url.here"
  declare -A GITLAB_SERVERS=(
  )
fi
# GITLAB_USERS must be an associative array.
if [[ ! "$(declare -p GITLAB_USERS 2>/dev/null)" == "declare -A" ]] ; then
  # All elements here based on name to use and the git clone ssh username to
  # use via ssh.
  # e.g: [NAME]="git" [NAME2]="gitlab"
  declare -A GITLAB_USERS=(
  )
fi
# Support being set by env vars.
GITLAB_SERVER=${GITLAB_SERVER:-TBD}
GITLAB=${GITLAB:-}
GROUP_ID=${GROUP_ID:-TBD_puppet}
REPO_ROOT=${REPO_ROOT:-~/repos}
TOKEN_FILE=${TOKEN_FILE:-~/.ssh/gitlab-${GITLAB_SERVER}-token}
ALL_BRANCHES_LIST=(
  main
  master
  production
  develop
  test
)
# Define booleans.
DISABLE_SUBGROUPS=${DISABLE_SUBGROUPS:-false}
LIST_GROUPS=${LIST_GROUPS:-false}
LIST_REPOS=${LIST_REPOS:-false}
SKIP_HEADERS=${SKIP_HEADERS:-false}
QUIET=${QUIET:-false}
UPDATE=${QUIET:-false}
DEBUG=false
ALL_BRANCHES=${ALL_BRANCHES:-false}
BOOL_VARS=(
  DISABLE_SUBGROUPS
  LIST_GROUPS
  LIST_REPOS
  QUIET
  DEBUG
  UPDATE
  ALL_BRANCHES
)
conf_file="${home}/.config/${myname%.*}"
[ -e "${conf_file}" ] && source "${conf_file}"
#
# Var Wrangling Ends.
# ------------------------------------

usage() {
  cat <<EO_USAGE

Usage: $myname [OPTIONS]

Clone and optionally update all GitLab repositories in a group.
Includes subgroups and sets up a matching directory structure.
Supports listing groups available to token owner, and listing repos per group.

OPTIONS:
  -g, --gitlab ORG          Use predefined GitLab organization
                            Available orgs: ${!GITLAB_SERVERS[@]}
                            Auto-sets token to ~/.ssh/gitlab-ORG-token
                            Current: ${GITLAB_SERVER:-none}

  -s, --server HOST         GitLab server hostname (overrides --gitlab)
                            Current: ${GITLAB:-none}

  -U, --user USER           GitLab server username (overrides --gitlab)
                            Current: ${GITLAB_USER:-none}

  -G, --group ID            Group path, name, or numeric ID to clone
                            Supports subgroups (e.g., parent/subgroup)
                            Current: ${GROUP_ID:-none}

  -n, --no-subgroups        Disable including subgroups.
                            Current: ${DISABLE_SUBGROUPS}

  -r, --root PATH           Local root directory for cloned repos
                            Current: $REPO_ROOT

  -t, --token FILE|VALUE    GitLab API token or path to token file
                            Current: ${TOKEN_FILE:-none}

  -u, --update              Update existing repositories (git pull)
                            Will not change branch from current unless
                              --all-branches is set.
                            Current: $UPDATE

  -a, --all-branches        Update remote branches that match below list and the
                            current branch:
                            Branch list: ${ALL_BRANCHES_LIST[@]}
                            Current: $ALL_BRANCHES

  -l, --list                List groups available to token owner and exit
                            Current: $LIST_GROUPS

  -L, --list-repos          List repos in group and exit
                            Current: $LIST_REPOS

  -H, --no-headers          Skip printing headers in output.
                            Current: $SKIP_HEADERS
  -q, --quiet               Only print requested output or repo progress.
                            Current: $QUIET

  -d, --debug               Print debug output.
                            Current: $DEBUG

  -h, --help                Show this help message and exit

EXAMPLES:
  # List available groups
  $myname --gitlab TBD --list

  # Clone all repos from a group
  $myname --gitlab TBD --group TBD_puppet

  # Clone and update existing repos
  $myname --gitlab TBD --group TBD_puppet --update

  # Use subgroup with custom root
  $myname -g TBD -G TBD_puppet/modules -r ~/my-repos

NOTES:
  Variables at the start of script can be set by env vars or defined in config:
    ~/.config/${myname%.*}

EO_USAGE
  exit 0
}

exit_err() { echo -e "$@" 1>&2 ; exit 1 ; }
quiet() { $QUIET || echo -e "$@" ; }
header() { $SKIP_HEADERS || echo -e "$@" ; }
debug() { $DEBUG && echo -e "DEBUG: $*" 1>&2 ; }
dumpvar() {
  declare -p "$1" | cut -d= -f2- | sed 's/^(\(.*\)[[:space:]]*)/\1/'
}

while (( $# > 0 )); do
  ARG=$1 ; shift
  case "$ARG" in
    *=* ) ARGV=${ARG#*=} ; myshift=':'     ;;
    *   ) ARGV=${1:-}    ; myshift='shift' ;;
  esac
  case "$ARG" in
    -g | --gitlab*      ) GITLAB_SERVER=${ARGV} ; $myshift ;;
    -U | --user*        ) GITLAB_USER=${ARGV}   ; $myshift ;;
    -G | --group*       ) GROUP_ID=${ARGV}      ; $myshift ;;
    -l | --list         ) LIST_GROUPS=true                 ;;
    -L | --list-repos   ) LIST_REPOS=true                  ;;
    -H | --no-headers   ) SKIP_HEADERS=true                ;;
    -n | --no-subgroups ) DISABLE_SUBGROUPS=true           ;;
    -q | --quiet        ) QUIET=true                       ;;
    -d | --debug        ) DEBUG=true                       ;;
    -r | --root*        ) REPO_ROOT=${ARGV}     ; $myshift ;;
    -s | --server*      ) GITLAB=${ARGV}        ; $myshift ;;
    -t | --token*       ) TOKEN_FILE=${ARGV}    ; $myshift ;;
    -u | --update       ) UPDATE=true                      ;;
    -a | --all-branches ) ALL_BRANCHES=true                ;;
    -h | --help*        ) usage                            ;;
    *                   ) exit_err "Unknown arg: $ARG"     ;;
  esac
done

#
# PRE-STARTUP
#

# Validate boolean vars - used later via direct execution in logic.

for V in "${BOOL_VARS[@]}" ; do
  case "${!V:-}" in
    true|false ) ;;
    *          ) exit_err "Var ${V} is not true|false, has: ${!V:-}"
  esac
done

# Identify GITLAB server.
if [ -z "${GITLAB}" ] ; then
  if [[ -v GITLAB_SERVERS[$GITLAB_SERVER] ]] ; then
    GITLAB=${GITLAB_SERVERS[$GITLAB_SERVER]}
    TOKEN_FILE=~/.ssh/gitlab-${GITLAB_SERVER}-token
  else
    exit_err "Provided --gitlab (${GITLAB_SERVER}) not defined in server list."
  fi
fi
quiet "Gitlab server: ${GITLAB}"

# Identify GITLAB_USER
if [ -z "${GITLAB_USER}" ] ; then
  if [[ -v GITLAB_USERS[$GITLAB_SERVER] ]] ; then
    GITLAB_USER=${GITLAB_USERS[$GITLAB_SERVER]}
  else
    exit_err "Provided --gitlab (${GITLAB_SERVER}) not defined in user list."
  fi
fi
quiet "Gitlab user: ${GITLAB_USER}"

# If TOKEN_FILE is a file get contents, if not assume is the TOKEN.
if [ -e "${TOKEN_FILE}" ]
  then TOKEN="$(cat "$TOKEN_FILE")"
  else TOKEN=$TOKEN_FILE
fi

if $DEBUG ; then
  vars_dump=(
    REPO_ROOT
    GITLAB_SERVERS GITLAB_USERS
    GITLAB         GITLAB_USER
    GROUP_ID
    TOKEN
  )
  MAX=$(
    for x in "${vars_dump[@]}" ; do
      echo "${x//?/-}"
    done | sort | tail -n1
  )
  MAX=${#MAX}
  for V in "${vars_dump[@]}" ; do
    debug "$(printf "%-${MAX}s %s" "$V" "$(dumpvar "$V")")"
  done
fi

#
# FUNCTIONS
#

# Curl wrapper with built-in cache busting.
gitlab_api_call() {
  local ENDPOINT=${1:-} ; shift
  local PARAMS=()
  local CURL_OPTS=()
  # Parse remaining arguments
    while (( $# > 0 )) ; do
      case $1 in
        --header-only|-I) CURL_OPTS+=("-I") ; shift   ;;
        --param         ) PARAMS+=("$2")    ; shift 2 ;;
        *) shift ;;
      esac
    done
  # Add cache busting method.
    PARAMS+=("_=$(date +%s%N)")
  # Build URL with parameters
    local URL="https://${GITLAB}/api/v4/${ENDPOINT}"
    if (( ${#PARAMS[@]} > 0 )); then
      URL="${URL}?$(IFS='&'; echo "${PARAMS[*]}")"
    fi
  debug "Gitlab API params: ${PARAMS[*]}"
  debug "Gitlab API url: ${URL}"
  curl -s "${CURL_OPTS[@]}"      \
    -H "Private-Token: ${TOKEN}" \
    -H "Cache-Control: no-cache" \
    -H "Pragma: no-cache"        \
    "$URL"
}

get_total_pages() {
  local ENDPOINT=$1
  shift
  gitlab_api_call "$ENDPOINT" --header-only "$@" --param "per_page=100" --param "page=1" \
    | grep -i "x-total-pages:" \
    | awk '{print $2}' \
    | tr -d '\r'
}

if $LIST_GROUPS ; then
  quiet "Fetching groups from ${GITLAB}..."

  TOTAL_PAGES=$(get_total_pages "groups")
  debug "TOTAL_PAGES: $(dumpvar TOTAL_PAGES)"

  if [ -z "${TOTAL_PAGES}" ] || [ "${TOTAL_PAGES}" -eq 0 ]; then
    exit_err "No groups found at ${GITLAB}"
  fi

  quiet "Total pages: ${TOTAL_PAGES}"

  ALL_GROUPS=()

  for ((PAGE=1; PAGE<=TOTAL_PAGES; PAGE++)); do
    RESPONSE=$(gitlab_api_call "groups" --param "per_page=100" --param "page=${PAGE}")

    # Parse groups from this page
    PAGE_GROUPS=$(echo "${RESPONSE}" | jq -r '.[] | "\(.id)|\(.full_path)|\(.name)|\(.visibility)"')

    while IFS= read -r group; do
      [ -n "${group}" ] && ALL_GROUPS+=("${group}")
    done <<< "${PAGE_GROUPS}"
  done

  # Sort by full_path (field 2)
  SORTED_GROUPS=()
  while read -r G ; do
    SORTED_GROUPS+=( "$G" )
  done < <( printf '%s\n' "${ALL_GROUPS[@]}" | sort -t'|' -k2 )

  # Calculate column widths
  MAX_ID_LEN=2
  MAX_PATH_LEN=4
  MAX_NAME_LEN=4

  for group in "${SORTED_GROUPS[@]}"; do
    IFS='|' read -r id path name vis <<< "$group"
    (( ${#id}   > MAX_ID_LEN ))   && MAX_ID_LEN=${#id}
    (( ${#path} > MAX_PATH_LEN )) && MAX_PATH_LEN=${#path}
    (( ${#name} > MAX_NAME_LEN )) && MAX_NAME_LEN=${#name}
  done

  # Print header
  header "$(
    printf "%-${MAX_ID_LEN}s  %-${MAX_PATH_LEN}s  %-${MAX_NAME_LEN}s  %s\n" \
      "ID" "PATH" "NAME" "VISIBILITY"
  )"
  header "$(
    printf "%${MAX_ID_LEN}s  %${MAX_PATH_LEN}s  %${MAX_NAME_LEN}s  %s\n" \
      "$(printf '%*s' "${MAX_ID_LEN}"   '' | tr ' ' '-')" \
      "$(printf '%*s' "${MAX_PATH_LEN}" '' | tr ' ' '-')" \
      "$(printf '%*s' "${MAX_NAME_LEN}" '' | tr ' ' '-')" \
      "----------"
  )"

  # Print groups
  for group in "${SORTED_GROUPS[@]}"; do
    IFS='|' read -r id path name vis <<< "$group"
    printf "%-${MAX_ID_LEN}s  %-${MAX_PATH_LEN}s  %-${MAX_NAME_LEN}s  %s\n" \
      "$id" "$path" "$name" "$vis"
  done
  quiet "Note: use 'PATH' value with --group argument"

  exit 0
fi

# Default behavior is to include subgroups, controlled by negating boolean.
if $DISABLE_SUBGROUPS
  then INC_SUBS=false
  else INC_SUBS=true
fi

# Get total pages from first request (slashes url encoded)
GROUP_ID_ENCODED="${GROUP_ID//\//%2F}"  # Bash parameter expansion
TOTAL_PAGES=$(get_total_pages "groups/${GROUP_ID_ENCODED}/projects" --param "include_subgroups=${INC_SUBS}")
debug "TOTAL_PAGES: $(dumpvar TOTAL_PAGES)"

if [ -z "${TOTAL_PAGES}" ] || [ "${TOTAL_PAGES}" -eq 0 ]; then
  exit_err "No groups found at ${GITLAB}"
fi

quiet "Pages to fetch: ${TOTAL_PAGES}"

# Fetch all repos across all pages, including subgroups
REPOS_SSH_URLS=()

for ((PAGE=1; PAGE<=TOTAL_PAGES; PAGE++)); do
  quiet "Fetching page ${PAGE}..."

  RESPONSE=$(gitlab_api_call "groups/${GROUP_ID_ENCODED}/projects" \
    --param "include_subgroups=${INC_SUBS}"                        \
    --param "per_page=100"                                         \
    --param "page=${PAGE}")

  # Extract SSH URLs from this page
  PAGE_URLS=$(echo "${RESPONSE}" | jq -r '.[].ssh_url_to_repo' | cut -d':' -f2-)

  # Add to array
  while IFS= read -r url; do
    [ -n "${url}" ] && REPOS_SSH_URLS+=("${url}")
  done <<< "${PAGE_URLS}"
done

quiet "Found ${#REPOS_SSH_URLS[@]} repositories total."
quiet ""

# Sort repos by name (extract repo name from URL for sorting)
mapfile -t REPOS_SSH_URLS < <(
  printf '%s\n' "${REPOS_SSH_URLS[@]}" \
  | sort | grep -v '^$'
)

# Calculate max repo name length for formatting
MAX_NAME_LEN=0
for url in "${REPOS_SSH_URLS[@]}"; do
  REPO_NAME_git=${url##*/}
  REPO_NAME=${REPO_NAME_git%.git}
  NAME_LEN=${#REPO_NAME}
  (( NAME_LEN > MAX_NAME_LEN )) && MAX_NAME_LEN=${NAME_LEN}
done

# Calculate counter width (e.g., "113" = 3 digits)
COUNTER_WIDTH=${#REPOS_SSH_URLS[@]}
COUNTER_WIDTH=${#COUNTER_WIDTH}

SHORT_GITLAB=$(echo "${GITLAB}" | awk -F'.' '{
  printf "%s.", $1
  for (i=2; i<=NF; i++) printf substr($i,1,1)
}')

# Test if argument is in ALL_BRANCHES_LIST array.
in_ALL_BRANCHES_LIST() {
  local in_b=$1
  local check_b
  for check_b in "${ALL_BRANCHES_LIST[@]}" ; do
    [[ "$in_b" == "$check_b" ]] && return 0
  done
  return 1
}

do_git_pull() {
  local git_pull_out
  local git_pull_err
  git_pull_out=$( git pull --ff-only )
  git_pull_err=$?
  if (( git_pull_err > 0 )) ; then
    errors_seen+=( "REPO: ${REPO_NAME}, BRANCH: ${branch}, pull error: ${git_pull_out%|}" )
    echo "Failed to pull branch '$branch', skipping."
    return 1
  fi
  if [[ $git_pull_out =~ 'Already up to date' ]]
    then echo "Already up to date."
    else echo "Pulled latest changes."
  fi
}

do_repo_updates() {
  local -a AVAIL_BRANCHES
  local -a UPDATE_THESE_BRANCHES
  local branch
  local CURRENT_BRANCH
  local branches_print
  local git_checkout_out
  local git_checkout_err

  cd "${REPO_PATH}"

  # Ensure we're updated on branch list
  if ! git fetch --prune --all --quiet ; then
    echo "Failed to fetch all branches"
    return 1
  fi

  if ! git diff-index --quiet HEAD -- 2>/dev/null; then
    echo "Has local changes or no commits, skipping."
    return
  fi

  if ! $ALL_BRANCHES ; then
    do_git_pull
    return
  fi

  # Identify current branch
  CURRENT_BRANCH=$( git symbolic-ref --quiet --short HEAD )

  # Build list of branches we will cycle through
  mapfile -t AVAIL_BRANCHES< <(
    git for-each-ref --format='%(refname:short)' \
      refs/heads                                 \
      refs/remotes/origin                        \
    | sed 's,origin/,,;s/^origin$//;/^$/d'       \
    | sort -Vu
  )
  UPDATE_THESE_BRANCHES=()
  # Loop through branches, if in list and not current (added last later)
  for branch in "${AVAIL_BRANCHES[@]}" ; do
    in_ALL_BRANCHES_LIST "$branch"        \
    && [ "$branch" != "$CURRENT_BRANCH" ] \
    && UPDATE_THESE_BRANCHES+=( "$branch" )
  done
  # Ensure current branch is in the list - at the end.
  UPDATE_THESE_BRANCHES+=( "$CURRENT_BRANCH" )
  debug "CURRENT_BRANCH:        $(dumpvar CURRENT_BRANCH)"
  debug "AVAIL_BRANCHES:        $(dumpvar AVAIL_BRANCHES)"
  debug "UPDATE_THESE_BRANCHES: $(dumpvar UPDATE_THESE_BRANCHES)"

  # # If just one branch found, do the simple job.
  # if (( ${#UPDATE_THESE_BRANCHES[@]} == 1 )) ; then
  #   do_git_pull
  #   return
  # fi

  # Print branches to end current status line before proceding thru each.
  printf -v branches_print '%s, ' "${UPDATE_THESE_BRANCHES[@]}"

  MAX_BRANCH_LEN=0
  for ((x=0;x<${#UPDATE_THESE_BRANCHES[@]};x++)) ; do
    (( ${#UPDATE_THESE_BRANCHES[$x]} > MAX_BRANCH_LEN )) \
    && MAX_BRANCH_LEN=${#UPDATE_THESE_BRANCHES[$x]}
  done

  if (( ${#UPDATE_THESE_BRANCHES[@]} > 1 )) ; then
    branches_print=${branches_print%, }
    echo "${#UPDATE_THESE_BRANCHES[@]} Branches to pull: ${branches_print}"
  fi

  for ((x=0;x<${#UPDATE_THESE_BRANCHES[@]};x++)) ; do
    branch=${UPDATE_THESE_BRANCHES[$x]}
    branch_str=$(printf "%-${MAX_BRANCH_LEN}s" "$branch")
    echo -n "${current_prefix}[$((x+1))/${#UPDATE_THESE_BRANCHES[@]}]: Branch: ${branch_str} - "
    git_checkout_out=$(git checkout --quiet "$branch" 2>&1 | tr '\n' '|')
    git_checkout_err=$?
    if (( git_checkout_err > 0 )) ; then
      errors_seen+=( "REPO: ${REPO_NAME}, BRANCH: ${branch}, checkout error: ${git_checkout_out%|}" )
      echo "Failed to checkout branch '$branch', skipping repo."
      return 1
    fi
    do_git_pull
  done
}

# List or Clone/update repos
$LIST_REPOS && declare -A repo_list=()
errors_seen=()
for ((x=0;x<${#REPOS_SSH_URLS[@]};x++)) ; do
  REPO_URL="${REPOS_SSH_URLS[$x]}"
  REPO_NAME_git=${REPO_URL##*/}
  REPO_NAME=${REPO_NAME_git%.git}
  REPO_PATH="${REPO_ROOT}/${SHORT_GITLAB}/${REPO_URL%/*}/${REPO_NAME}"
  CLONE_URL="${GITLAB_USER}@${GITLAB}:${REPO_URL}"

  if $LIST_REPOS ; then
    # Add repo = url to hash
    repo_list[$REPO_NAME]=${CLONE_URL}
  else
    # Format counter and repo name
    COUNTER=$(printf "%${COUNTER_WIDTH}d" $((x + 1)))
    FORMATTED_NAME=$(printf "%-${MAX_NAME_LEN}s" "${REPO_NAME}")

    # Ensure cloned, optionally update existing.
    current_prefix="[${COUNTER}/${#REPOS_SSH_URLS[@]}] ${FORMATTED_NAME} - "
    echo -n "$current_prefix"
    if [ -d "${REPO_PATH}/.git" ]; then
      if $UPDATE ; then
        ( do_repo_updates )
      else
        echo "Already exists, skipping."
      fi
    else
      # Clone new repo
      mkdir -p "${REPO_PATH%/*}"
      git clone -q "${CLONE_URL}" "${REPO_PATH}" 2>&1 && echo "Cloned." || echo "Clone failed."
    fi
  fi
done

debug "errors_seen: $(dumpvar errors_seen)"
if (( ${#errors_seen[@]} > 0 )) ; then
  echo "WARNING, ERRORS ENCOUNTERED:"
  for ((x=0;x<${#errors_seen[@]};x++)) ; do
    echo "[$((x+1))/${#errors_seen[@]}] ${errors_seen[$x]}"
  done
fi

if $LIST_REPOS ; then
  if (( ${#repo_list[@]} > 0 )) ; then
    header "$(printf "%-${MAX_NAME_LEN}s %s\n" "REPO" "URL")"
    # Beware spaces, just in case.
    mapfile -t sorted_keys < <(printf '%s\n' "${!repo_list[@]}" | sort)
    for key in "${sorted_keys[@]}"; do
      printf "%-${MAX_NAME_LEN}s %s\n" "$key" "${repo_list[$key]}"
    done
    quiet "Total: ${#repo_list[@]}"
  else
    echo "No repos identified."
  fi
fi

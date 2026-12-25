# shellcheck shell=bash

repo_usage() {
  cat <<EO_USAGE

Usage: repo [OPTIONS]

Repo is a shell function that changes the current directory to a git repository
based on a partial name.

This function finds git repositories, allowing specific repos or entire
directories to be ignored via a semaphore file named '.repoignore'.
It selects the "best" match and can navigate into a sub-path.

--- Best Match Logic ---
1. Prioritizes repositories where the name STARTS WITH the search term.
2. Falls back to repositories where the name CONTAINS the search term.
3. Within each group, the shortest full path is preferred.

--- Ignoring Repositories ---
1. To ignore a SINGLE repository:
 $ touch path/to/my-repo/.git/.repoignore

2. To ignore an ENTIRE directory of repositories:
 $ touch path/to/archive/.repoignore

OPTIONS:
  -a, --all      List all repos and exit.
                 Default: false

  -v, --verbose  Be a bit more verbose on non-selected but matching repos.
                 Default: false

  -h, --help     Show this message and return.

  Anything else is treated as a repo pattern.

EXAMPLES:
  repo <pattern>                # Find and cd to best match for <pattern>
  repo <pattern/sub/path>       # cd into a sub-path of the best match
  repo --all                    # List all visible (non-ignored) repos
  repo --all <pattern>          # List visible repos filtered by <pattern>
  repo [-v|--verbose] <pattern> # Verbose mode for multiple matches
  repo                          # cd to repo root.

NOTE:
  repo is a function sourced from same file as this repo_usage, and is
  intended to be sourced in shell startup scripts (written for Bash).

EO_USAGE
  return
}

repo() {
  local REPO_ROOT="${HOME}/repos"
  local verbose=false
  local list_all=false
  local user_input
  local search_pattern
  local sub_path
  local discovered_paths
  local ignored_parents
  local ignored_singles
  local all_repos
  local repos
  local output
  local all_matches
  local sorted_matches
  local best_match
  local other_matches
  local other_count
  local remaining_count
  local final_dir

  # --- Argument Parsing ---
  while (( $# > 0 )); do
    ARG=$1 ; shift
    case "$ARG" in
      -a | --all     ) list_all=true     ; shift  ;;
      -v | --verbose ) verbose=true      ; shift  ;;
      -h | --help    ) repo_usage        ; return ;;
      *              ) user_input="$ARG" ; shift  ;;
    esac
  done

  if (! $list_all) && [ -z "${user_input}" ] ; then
    echo "Moving to repo root ${REPO_ROOT}"
    cd "${REPO_ROOT}"
    return
  fi

  # --- Optimized Repository Discovery (Single Pass) ---
  discovered_paths=$(find "${REPO_ROOT}" -name ".git" -o -name ".repoignore" 2>/dev/null)

  ignored_parents=$(echo "${discovered_paths}" | grep '/\.repoignore$' | grep -v '/\.git/' | sed 's#/\.repoignore##')
  ignored_singles=$(echo "${discovered_paths}" | grep '/\.git/\.repoignore$' | sed 's#/\.git/\.repoignore##')
  all_repos=$(echo "${discovered_paths}" | grep '/\.git$' | sed 's#/\.git##')

  if [ -n "${ignored_parents}" ] || [ -n "${ignored_singles}" ]; then
    repos=$(echo "${all_repos}" | grep -vFf <(echo -e "${ignored_parents}\n${ignored_singles}" | sed '/^$/d'))
  else
    repos="${all_repos}"
  fi

  # --- Handle --all (List-Only Mode) ---
  if [ "$list_all" = true ]; then
    output="${repos}"
    if [ -n "${user_input}" ]; then
      output=$(echo "${repos}" | grep -i "${user_input}")
    fi

    if [ -n "${output}" ]; then
      echo "${output}"
    else
      echo "No visible repositories found."
    fi
    return 0
  fi

  # --- Input Processing ---
  if [[ "${user_input}" == */* ]]; then
    search_pattern="${user_input%%/*}"
    sub_path="${user_input#*/}"
  else
    search_pattern="${user_input}"
    sub_path=""
  fi

  if [ -z "${repos}" ]; then
    echo "No git repositories found in ${REPO_ROOT}"
    return 1
  fi

  all_matches=$(echo "${repos}" | grep -i "${search_pattern}")

  if [ -z "${all_matches}" ]; then
    echo "No repository found matching '${search_pattern}'"
    return 1
  fi

  # --- Best Match Selection (with Scoring) ---
  sorted_matches=$(echo "${all_matches}" | \
    awk -v term="${search_pattern}" '
    {
      n = split($0, parts, "/");
      basename = parts[n];
      low_basename = tolower(basename);
      low_term = tolower(term);

      score = 2; # Default score for a "contains" match
      if (index(low_basename, low_term) == 1) {
        score = 1; # Better score for a "starts with" match
      }
      print score, length($0), $0;
    }' | \
    sort -n -k1,1 -k2,2 | \
    cut -d' ' -f3-)

  best_match=$(echo "${sorted_matches}" | head -n 1)
  other_matches=$(echo "${sorted_matches}" | tail -n +2)

  # --- Output and User Feedback ---
  if [ -n "${other_matches}" ]; then
    if $verbose ; then
      echo "Other possible matches:"
      echo "${other_matches}"
    else
      other_count=$(echo "${other_matches}" | grep -c .)
      echo "Other possible matches:"
      echo "${other_matches}" | head -n 3
      if [ "${other_count}" -gt 3 ]; then
        remaining_count=$((other_count - 3))
        echo "... and ${remaining_count} more."
      fi
    fi
    echo ""
  fi

  # --- Final Navigation ---
  final_dir="${best_match}"
  if [ -n "${sub_path}" ]; then
    if [ -d "${best_match}/${sub_path}" ]; then
      final_dir="${best_match}/${sub_path}"
    else
      >&2 echo "Warning: Directory '${sub_path}' not found. Using repo root."
    fi
  fi

  echo Using:
  echo "${final_dir}"
  cd "${final_dir}"
}

# Being ran like a script.
[[ "${BASH_SOURCE[0]}" == "${0}" ]] && repo "$@"

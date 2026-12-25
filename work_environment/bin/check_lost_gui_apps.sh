# shellcheck shell=bash
## Defines shell function to check for potentially lost WSL GUI applications.
## It used a default list of common GUI terminal applications.
## Flexibility is made available by:
##   Overriding the default list by defining array WIN_TOOLS.
##   Adding to the WIN_TOOLS by defining array WIN_TOOLS_EXTRA.
##   Always report found processes by defining var CHECK_LOST_GUI_VERBOSE.
##
## Intended to be sourced in shell startup scripts (written for Bash).

check_lost_gui_apps() {
  # Create local copy of array if already set.
  [[ -v WIN_TOOLS[@] ]] && local WIN_TOOLS=("${WIN_TOOLS[@]}")
  [[ ! -v WIN_TOOLS[@] ]] && local WIN_TOOLS=(
    konsole       gnome-terminal xfce4-terminal
    mate-terminal lxterminal     qterminal
    tilix         alacritty      kitty
  )
  # Support additional elements.
  [[ -v WIN_TOOLS_EXTRA[@] ]] && WIN_TOOLS+=( "${WIN_TOOLS_EXTRA[@]}" )

  # Helper function to find root /init for a given PID
  find_root_init() {
    local search_pid=$1
    local current_pid=$search_pid
    local ppid
    while true; do
      ppid=$(awk '/^PPid:/ {print $2}' "/proc/$current_pid/status" 2>/dev/null)
      [[ $ppid -eq 1 ]] && break
      [[ $ppid -eq 0 ]] && break
      current_pid=$ppid
    done
    echo "$current_pid"
  }

  # Find my root /init
  local my_root_init proc_root_init
  my_root_init=$(find_root_init $$)

  local tool pids
  for tool in "${WIN_TOOLS[@]}"; do
    pids=$(pgrep "^${tool}$" 2>/dev/null)
    [[ -z "$pids" ]] && continue

    local flagged=()
    local in_my_tree=()

    local pid
    while read -r pid; do
      # Find this process's root /init
      proc_root_init=$(find_root_init "$pid")

      if [[ $proc_root_init -ne $my_root_init ]]
        then flagged+=("$pid")
        else in_my_tree+=("$pid")
      fi
    done <<< "$pids"
    # Build report string
    local report=""
    local total_count=$(( ${#flagged[@]} + ${#in_my_tree[@]} ))
    local all_pids=("${flagged[@]}" "${in_my_tree[@]}")

    (( ${#all_pids[0]} > 0 ))  && report="Found ${#all_pids[@]} instances of $tool (PIDs: ${all_pids[*]})"
    [[ ${#flagged[@]} -gt 0 ]] && report+=", some in different session (${flagged[*]})"

    # Print if multiple instances OR verbose mode OR any flagged instances.
    if [[ -n "$report" && ( $total_count -gt 1 || -n "$CHECK_LOST_GUI_VERBOSE" || ${#flagged[@]} -gt 0 ) ]]
      then echo "$report" 1>&2
    fi
  done

  # Undefine helper function
  unset -f find_root_init
}

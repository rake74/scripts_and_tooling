#!/bin/bash

## Manage/extend resolv.conf in WSL environment.
## (Author recommends against trying to fight WSL networking configuration).
##
## Redefine/refine resolv.conf search setting from user's ssh config
## CanonicalDomains parameter, and appending unique elements in resolv.conf
## to the end.
## Also ensures resolv.conf options timeout:1 and attempts:1 are set, while
## retaining any options that may have been found in resolv.conf.
##
## Implmentation will result in the original /etc/resolv.conf - a symlink
## being moved to /etc/resolv.conf-real, and a file (not symlink) managed
## at /etc/resolv.conf.
##
## Will also create systemd user unit file and timer to ensure any changes
## to /etc/resolv.conf-real are updated in /etc/resolv.conf.
## The systemd unit file will run this script, which will skip systemd
##
## Intended to be sourced in shell startup scripts (written for Bash).

SSH_CONFIG=~/.ssh/config
RESOLV_CONF=/etc/resolv.conf
RESOLV_REAL=/etc/resolv.conf-real

TIMER_INTERVAL=${TIMER_INTERVAL:-15min}
DEBUG=${DEBUG:-false}
case $DEBUG in 1|true|TRUE ) DEBUG=true ;; * ) DEBUG=false ; esac

echo_err() { echo -e "$@" 1>&2 ; }
exit_err() { echo_err "$@" ; exit 1 ; }
debug()    { $DEBUG && echo_err "DEBUG [${FUNCNAME[1]}]: $*" ; }

if [ "$EUID" -ne 0 ]
  then debug 'EUID is not 0, using sudo.'   ; SUDO="sudo"
  else debug 'EUID is 0, sudo unnecessary.' ; SUDO=''
fi

# Global vars
declare -a canonical_domains=()
declare -A resolv_options=(
  [timeout]=1
  [attempts]=1
)

setup_systemd_timer() {
  local script_path
  local user_systemd_dir
  local service_file
  local timer_file
  local timer_interval
  local needs_reload
  # Do not run this when being executed by systemd.
  if [ -n "$JOURNAL_STREAM" ] || grep -q "/system.slice/" /proc/self/cgroup 2>/dev/null; then
    return
  fi

  script_path=$(readlink -f "$0")
  user_systemd_dir="${HOME}/.config/systemd/user"
  service_file="${user_systemd_dir}/resolv-wrangler.service"
  timer_file="${user_systemd_dir}/resolv-wrangler.timer"
  timer_interval="${TIMER_INTERVAL:-15min}"
  needs_reload=false

  debug "Setting up systemd timer with interval: $timer_interval"
  debug "Script path: $script_path"

  # Create user systemd directory if it doesn't exist
  if [ ! -d "$user_systemd_dir" ] ; then
    mkdir -p "$user_systemd_dir"
    debug "Created $user_systemd_dir"
  fi

  # Generate service file content
  local service_content="[Unit]
Description=DNS resolv.conf wrangler
After=network-online.target

[Service]
Type=oneshot
ExecStart=$script_path

[Install]
WantedBy=default.target"

  # Generate timer file content
  local timer_content="[Unit]
Description=Run DNS resolv.conf wrangler every $timer_interval
Requires=resolv-wrangler.service

[Timer]
OnBootSec=1min
OnUnitActiveSec=$timer_interval
AccuracySec=1min

[Install]
WantedBy=timers.target"

  # Check if service file needs updating
  if [ ! -e "$service_file" ] ; then
    echo "$service_content" > "$service_file"
    debug "Created $service_file"
    needs_reload=true
  else
    if ! diff -q <(echo "$service_content") "$service_file" >/dev/null 2>&1 ; then
      echo "$service_content" > "$service_file"
      debug "Updated $service_file"
      needs_reload=true
    else
      debug "Service file unchanged"
    fi
  fi

  # Check if timer file needs updating
  if [ ! -e "$timer_file" ] ; then
    echo "$timer_content" > "$timer_file"
    debug "Created $timer_file"
    needs_reload=true
  else
    if ! diff -q <(echo "$timer_content") "$timer_file" >/dev/null 2>&1 ; then
      echo "$timer_content" > "$timer_file"
      debug "Updated $timer_file"
      needs_reload=true
    else
      debug "Timer file unchanged"
    fi
  fi

  # Reload systemd if needed
  if $needs_reload ; then
    debug "Reloading systemd user daemon"
    systemctl --user daemon-reload
  fi

  # Enable and start timer if not already active
  if ! systemctl --user is-enabled resolv-wrangler.timer >/dev/null 2>&1 ; then
    debug "Enabling resolv-wrangler.timer"
    systemctl --user enable resolv-wrangler.timer
  fi

  if ! systemctl --user is-active resolv-wrangler.timer >/dev/null 2>&1 ; then
    debug "Starting resolv-wrangler.timer"
    systemctl --user start resolv-wrangler.timer
  elif $needs_reload ; then
    debug "Restarting resolv-wrangler.timer due to changes"
    systemctl --user restart resolv-wrangler.timer
  fi

  # Show timer status
  if $DEBUG ; then
    systemctl --user list-timers resolv-wrangler.timer
  fi
}

# Ensure RESOLV_CONF and RESOLV_REAL are correct.
# RESOLV_REAL should be a symlink pointing to the resolv.conf managed by WSL.
# RESOLV_CONF should be a regular file, built from RESOLV_REAL and this tool.
resolv_wrangler() {
  # Get state of both files before starting.
  # Results will be one of: symlink, file, or missing.
  local -A RESOLVS=()
  update_resolvs_state() {
    for x in REAL CONF ; do
      local v=RESOLV_${x}
      if [ ! -e "${!v}" ] ; then
        local z='missing'
      else
        if [ -L "${!v}" ]
          then local z='symlink'
          else local z='file'
        fi
      fi
      debug "Found ${!v} as ${z}."
      RESOLVS[$x]=$z
    done
  }
  debug "Getting current ${RESOLV_CONF} and ${RESOLV_REAL} state."
  update_resolvs_state

  # If RESOLV_CONF missing, then we're stuck.
  if [ "${RESOLVS[CONF]}" == 'missing' ] ; then
    exit_err "Found $RESOLV_CONF entirely absent. Manual intervention required."
  fi

  # Ensure RESOLV_REAL is correct.
  if [ "${RESOLVS[REAL]}" == 'file' ] ; then
    debug "Removing bad ${RESOLV_REAL} (is file, should be symlink)."
    $SUDO rm -f "${RESOLV_REAL}"
    RESOLVS[REAL]='missing'
  fi
  if [ "${RESOLVS[REAL]}" == 'missing' ] ; then
    debug "Creating ${RESOLV_REAL} from ${RESOLV_CONF}."
    $SUDO rsync -a "${RESOLV_CONF}" "${RESOLV_REAL}"
  fi

  # Ensure RESOLV_CONF is correct.
  if [ "${RESOLVS[CONF]}" == 'symlink' ] ; then
    debug "Removing bad ${RESOLV_CONF} (is symlink, should be file)."
    $SUDO rm -f "${RESOLV_CONF}"
    RESOLVS[CONF]='missing'
  fi
  if [ "${RESOLVS[CONF]}" == 'missing' ] ; then
    debug "Creating ${RESOLV_CONF} from ${RESOLV_REAL} content."
    $SUDO rsync -aL "$RESOLV_REAL" "$RESOLV_CONF"
  fi

  # Validate state.
  local failure=false
  debug "Validating ${RESOLV_CONF} and ${RESOLV_REAL} state."
  update_resolvs_state
  if [ "${RESOLVS[REAL]}" != 'symlink' ] ; then
    echo_err "File ${RESOLV_REAL} not a symlink, found: ${RESOLVS[REAL]}"
    failure=true
  fi
  if [ "${RESOLVS[CONF]}" != 'file' ] ; then
    echo_err "File ${RESOLV_CONF} not a file, found: ${RESOLVS[CONF]}"
    failure=true
  fi
  $failure && exit_err "Exiting due to previous errors"
}

build_domain_search() {
  local source_search
  # Extract current search domains from resolv.conf-real
  debug "Adding to current_search found in source_search."
  mapfile -t source_search < <(
    sed -n '/^search[[:space:]]/{s/^search[[:space:]]\+//; s/[[:space:]]\+/\n/g; p}' "$RESOLV_REAL"
  )
  debug "source_search: ${source_search[*]}"

  if [ -e "$SSH_CONFIG" ] ; then
    # Extract CanonicalDomains from ssh config
    mapfile -t canonical_domains < <(
      sed -n '/^[[:space:]]*CanonicalDomains/I{s/^[[:space:]]*CanonicalDomains[[:space:]]\+//i; s/[[:space:]]\+/\n/g; p}' "$SSH_CONFIG"
    )
    debug "canonical_domains (start): ${canonical_domains[*]}"
    if (( ${#canonical_domains[@]} == 0 )) ; then
      echo_err "CanonicalDomains not found in user ssh config."
      return
    fi

    # Track seen domains
    local -A seen
    for ((x=0;x<${#canonical_domains[@]};x++)) ; do
      seen[${canonical_domains[$x]}]=1
    done

    # Add new items from source_search to canonical_domains list.
    for ((x=0;x<${#source_search[@]};x++)) ; do
      if [[ ! -v seen[${source_search[$x]}] ]] ; then
        canonical_domains+=( "${source_search[$x]}" )
        seen[${source_search[$x]}]=1
        debug "Adding: ${source_search[$x]}"
      else
        debug "Already exists: ${source_search[$x]}"
      fi
    done

    debug "canonical_domains (end): ${canonical_domains[*]}"
  else
    echo_err "No user ssh config file found."
  fi
}

build_resolv_options() {
  mapfile -t current_options < <(
    sed -n '/^options[[:space:]]/{s/^options[[:space:]]\+//; s/[[:space:]]\+/\n/g; p}' $RESOLV_REAL
  )

  for ((x=0;x<${#current_options[@]};x++)) ; do
    if [[ -v resolv_options[${current_options[$x]%%:*}] ]] ; then
      debug "Found ${current_options[$x]%%:*}, already defined: ${current_options[$x]%%:*}:${resolv_options[${current_options[$x]%%:*}]}"
    else
      debug "Found ${current_options[$x]}, adding."
      resolv_options[${current_options[$x]%%:*}]=${current_options[$x]#*:}
    fi
  done
}

# Run the wrangler first to ensure resolv.conf and resolv.conf-real state.
resolv_wrangler

build_domain_search
build_resolv_options
resolv_opts=$(
  for key in "${!resolv_options[@]}" ; do
    echo "$key:${resolv_options[$key]}"
  done | tr '\n' ' ' | sed 's/ *$//'
)

debug "Final canonical_domains: ${canonical_domains[*]}"
debug "Final resolv_opts: ${resolv_opts}"

$SUDO gawk -i inplace                        \
  -v search="search ${canonical_domains[*]}" \
  -v options="options ${resolv_opts}"        \
  '
  !/^search[[:space:]]/ && !/^options[[:space:]]/ { print }
  ENDFILE {
    print search
    print options
  }
  ' ${RESOLV_CONF}

setup_systemd_timer

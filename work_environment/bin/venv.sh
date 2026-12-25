#!/bin/bash

venv_usage() {
 cat << EO_USAGE

Usage: venv [OPTION]

Manage local Python virtual environment at .venv

(none)          Create .venv if missing, then activate
-f, --force     Force re-activation even if venv already active
-d, --destroy   Deactivate and remove .venv directory
-h, --help      Show this help message

EO_USAGE
}

venv() {
  local arg=${1:-}
  
  # Help text
  if [[ $arg == '-h' || $arg == '--help' ]] ; then
    venv_usage
    return
  fi
  
  # Destroy mode
  if [[ $arg == '-d' || $arg == '--destroy' ]] ; then
    echo -n 'Destroying .venv: '
    
    # Deactivate if active
    if [ -n "${VIRTUAL_ENV}" ] && type deactivate &>/dev/null ; then
      deactivate
      echo -n 'deactivated, '
    fi
    
    # Remove directory
    if [ -d .venv ] ; then
      rm -rf .venv
      echo 'removed.'
    else
      echo 'not found (nothing to do).'
    fi
    return
  fi
  
  # Create venv if needed
  if [ -d .venv ] ; then
    echo -n 'Virtual environment exists. '
  else
    echo -n 'Creating .venv ... '
    if ! python3 -m venv .venv ; then
      echo 'FAILED.'
      return 1
    fi
    (
      source .venv/bin/activate
      echo "Updating pip..."
      pip install --upgrade pip
      echo "Support system CA bundles..."
      pip install pip-system-certs
    )
    echo 'done. '
  fi
  
  # Handle activation
  if [ -n "${VIRTUAL_ENV}" ] ; then
    if [[ $arg == '-f' || $arg == '--force' ]] ; then
      echo -n 'Force re-activation: '
      if type deactivate &>/dev/null ; then
        deactivate
      fi
    else
      echo 'Already active (use -f to force re-activation).'
      return
    fi
  fi
  
  echo -n 'Activating ... '
  source .venv/bin/activate
  echo 'done.'
}
[[ "${BASH_SOURCE[0]}" == "${0}" ]] && venv "$@"

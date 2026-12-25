# shellcheck shell=bash
## Defines shell functions to load and delete credentials as env vars.
## This relies on:
##   package: age (from epel currently)
##   env var: SSH_KEY_NAMES=~/.ssh/id_ed25519 # default
##   env var: CRED_FILE=~/.ssh/creds          # default
## Notes:
##   Decrypted output must be in format var=value - on a single line.
##   To create new file:
##     age -e -R ${SSH_KEY_NAME}.pub -a -o ${CRED_FILE} [source file]
##     be sure to clear up source file.
##
## Intended to be sourced in shell startup scripts (written for Bash).

if [[ $(declare -p cred_vars 2> /dev/null) != "declare -a cred_vars="* ]] ; then
  unset cred_vars
  export cred_vars=()
fi

load_creds(){
  if ! command -v age &> /dev/null ; then
    echo 'ERROR: age command not found.' 1>&2
    return 1
  fi
  [ -z "$CRED_FILE" ] && local CRED_FILE=~/.ssh/creds
  if [ ! -e "$CRED_FILE" ] ; then
    echo "ERROR: Cred file '${CRED_FILE}' is missing" 1>&2
    return 1
  fi
  local mode
  mode=$(stat -c "%a" "$CRED_FILE")
  if (( ${mode:1:2} > 0 )) ; then
    echo "ERROR: file ${CRED_FILE} has wrong perms. (try chmod go-rwx ${CRED_FILE})" 1>&2
    return 1
  fi
  # Load decrypted data
  local decrypted
  [ -z "${SSH_KEY_NAMES}" ] && local SSH_KEY_NAMES=~/.ssh/id_ed25519
  decrypted=$(age -d -i "${SSH_KEY_NAMES}" "${CRED_FILE}")
  cred_vars=()
  while read -r L ; do
    [[ ! $L == *=* ]] && continue
    printf -v "${L%%=*}" '%s' "${L#*=}"
    export "${L%%=}"
    cred_vars+=( "${L%%=*}" )
  done <<<"$decrypted"
  echo "Loaded vars ${cred_vars[*]}, use unset_creds to clear."
}

unset_creds() { unset "${cred_vars[@]}" ; export cred_vars=() ;}

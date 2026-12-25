#!/bin/bash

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

# Configuration
CERT_DIR=${CERT_DIR:-/etc/pki/ca-trust/source/anchors}
TARGET=${TARGET:-}
DRY_PREFIX=''

# Define booleans
DRY_RUN=${DRY_RUN:-false}
VERBOSE=${VERBOSE:-false}
QUIET=${QUIET:-false}

# Config file support
conf_file="${home}/.config/${myname%.*}"
[ -e "${conf_file}" ] && source "${conf_file}"

#
# Var Wrangling Ends.
# ------------------------------------

usage() {
  cat <<EO_USAGE

Usage: $myname [OPTIONS] <target>

Extract CA certificates from an HTTPS endpoint and install to system trust store.

ARGUMENTS:
  target                    Target server (hostname:port or https://url)
                            Examples: example.com:443
                                     https://internal-server.corp.local:8443

OPTIONS:
  -d, --dry-run             Show what would be installed without installing
                            Current: $DRY_RUN

  -v, --verbose             Show detailed output
                            Current: $VERBOSE

  -q, --quiet               Only show errors and final summary
                            Current: $QUIET

  -c, --cert-dir PATH       System certificate directory
                            Current: $CERT_DIR

  -h, --help                Show this help message and exit

EXAMPLES:
  # Install CA certs from endpoint
  sudo $myname example.com:443

  # Preview what would be installed
  $myname --dry-run --verbose internal-ca.corp.local

  # Use custom cert directory
  sudo $myname --cert-dir /usr/local/share/ca-certificates example.com

PROCESS:
  1. Retrieve the full certificate chain from the endpoint
  2. Extract individual certificates
  3. Identify CA certificates by subject and Basic Constraints
  4. Install matching certificates to $CERT_DIR
  5. Run update-ca-trust to refresh the system trust store

NOTES:
  - Requires root/sudo privileges to install certificates
  - Variables can be set by env vars or defined in config:
      ~/.config/${myname%.*}

EO_USAGE
  exit 0
}

log() {
  local line
  echo -e "$@" | while read -r line ; do
    echo "${DRY_PREFIX}${line}"
  done
}
exit_err() { log "$@" 1>&2 ; exit 1 ; }
quiet() { $QUIET || log "$@" ; }
verbose() { $VERBOSE && log "$@" ; }

while (( $# > 0 )); do
  ARG=$1 ; shift
  case "$ARG" in
    *=* ) ARGV=${ARG#*=} ; myshift=':'     ;;
    *   ) ARGV=${1:-}    ; myshift='shift' ;;
  esac
  case "$ARG" in
    -d | --dry-run*  ) DRY_RUN=true ; DRY_PREFIX='[DRY-RUN] ' ;;
    -v | --verbose*  ) VERBOSE=true                           ;;
    -q | --quiet*    ) QUIET=true                             ;;
    -c | --cert-dir* ) CERT_DIR=${ARGV} ; $myshift            ;;
    -h | --help*     ) usage                                  ;;
    -*               ) exit_err "Unknown arg: $ARG"           ;;
    *                ) TARGET=${ARG}                          ;;
  esac
done

#
# PRE-STARTUP
#

# Validate boolean vars
for V in DRY_RUN VERBOSE QUIET ; do
  case "${!V:-}" in
    true|false ) ;;
    *          ) exit_err "Var ${V} is not true|false, has: ${!V:-}"
  esac
done

# Validate target provided
[ -z "${TARGET}" ] && exit_err "No target specified. Use --help for usage."

# Create temp directory
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT

#
# FUNCTIONS
#

# Parse target to extract hostname and port
parse_target() {
  local target="$1"
  local host port
  target="${target#https://}"           # Strip https:// if present
  target="${target%%/*}"                # Remove path if present
  IFS=: read -r host port <<<"$target"     # Split on :
  [[ "$port" =~ ^[0-9]+$ ]] || port=443 # Default port to 443
  echo "$host" "$port"
}

# Fetch certificate chain from endpoint
fetch_cert_chain() {
  local host="$1"
  local port="$2"
  local chain_file="$3"
  local content

  verbose "Connecting to $host:$port to retrieve certificate chain..."

  content=$(
    echo | openssl s_client -showcerts \
    -connect "$host:$port"             \
    -servername "$host"                \
    2>/dev/null
  ) || exit_err "Failed to connect to $host:$port"
  echo "$content" > "$chain_file" \
    || exit_err "Failed to write to $chain_file"

  verbose "Certificate chain retrieved successfully"
}

# Split PEM chain into individual certificate files
split_certificates() {
  local chain_file="$1"
  local output_dir="$2"
  local -a cert_files

  verbose "Splitting certificate chain into individual certificates..."

  # Extract each certificate block
  awk '
    /-----BEGIN CERTIFICATE-----/ { cert = $0 "\n"; in_cert = 1; next }
    in_cert { cert = cert $0 "\n" }
    /-----END CERTIFICATE-----/ {
      in_cert = 0
      print cert > "'"$output_dir"'/cert_" NR ".pem"
      cert = ""
    }
  ' "$chain_file"

  cert_files=( "$output_dir"/cert_*.pem )
  [[ -f "${cert_files[0]}" ]] || exit_err "No certificates found in chain"
  verbose "Found ${#cert_files[@]} certificate(s) in chain"
}

# Check if certificate is a CA
is_ca_cert() {
  local cert_file="$1"
  local subject

  # Get certificate subject
  subject=$(openssl x509 -in "$cert_file" -noout -subject 2>/dev/null || echo "")

  [[ -z "$subject" ]] && return 1

  # Also check Basic Constraints for CA:TRUE
  local basic_constraints
  basic_constraints=$(openssl x509 -in "$cert_file" -noout -ext basicConstraints 2>/dev/null || echo "")

  if echo "$basic_constraints" | grep -qi "CA:TRUE"; then
    verbose "  Found CA:TRUE in Basic Constraints"
    return 0
  fi

  return 1
}

# Generate filename from certificate subject
generate_filename() {
  local cert_file="$1"
  local subject filename

  # Get CN from subject
  subject=$(openssl x509 -in "$cert_file" -noout -subject 2>/dev/null)

  # Extract CN value
  if [[ "$subject" =~ CN[[:space:]]*=[[:space:]]*([^,]+) ]]
    then filename="${BASH_REMATCH[1]}"
    else filename=$(openssl x509 -in "$cert_file" -noout -hash 2>/dev/null)
  fi

  # Sanitize filename
  filename=$(echo "$filename" | tr -cs '[:alnum:]._-' '_' | sed 's/_*$//')

  echo "${filename}.pem"
}

# Install certificate to system trust store
install_cert() {
  local cert_file="$1"
  local filename dest_file

  filename=$(generate_filename "$cert_file")
  dest_file="$CERT_DIR/$filename"

  quiet "Installing: $filename"
  quiet "$(
    openssl x509 -in "$cert_file" -noout -subject -issuer \
    | sed 's/subject=/- Subject: /;s/^issuer=/- Issuer:  /'
  )"

  if $DRY_RUN ; then
    quiet "Would install to: $dest_file"
    return 0
  fi

  # Check if we have write permissions
  [[ -w "$CERT_DIR" ]] \
    || exit_err "No write permission to $CERT_DIR - run with sudo"

  # Copy certificate
  chmod 644 "$cert_file"
  cp -a "$cert_file" "$dest_file" \
    || exit_err "Failed to install certificate to $dest_file"
  quiet "  Installed to: $dest_file"
}

# Update system trust store
update_trust_store() {
  if $DRY_RUN ; then
    quiet "Would run: update-ca-trust"
    return 0
  fi

  quiet "Updating system trust store..."
  if update-ca-trust 2>/dev/null
    then quiet "Trust store updated successfully"
    else exit_err "Failed to update trust store"
  fi
}

#
# MAIN EXECUTION
#

# Parse target
read -r host port < <(parse_target "$TARGET")
log "Target: $host:$port"

# Fetch certificate chain
chain_file="$TEMP_DIR/chain.pem"
fetch_cert_chain "$host" "$port" "$chain_file"

# Split into individual certificates
split_certificates "$chain_file" "$TEMP_DIR"

# Process each certificate
quiet "Processing certificates..."
ca_count=0

for cert_file in "$TEMP_DIR"/cert_*.pem; do
  [[ ! -f "$cert_file" ]] && continue

  verbose "Checking: $(basename "$cert_file")"

  if ! is_ca_cert "$cert_file" ; then
    verbose "  Skipping (not a CA certificate)"
    continue
  fi

  install_cert "$cert_file"
  ((ca_count++))
done

# Update trust store if any CAs were installed
if [[ "$ca_count" -gt 0 ]]; then
  update_trust_store
  log "Successfully installed $ca_count CA certificate(s)"
else
  log "No CA certificates found in chain"
fi

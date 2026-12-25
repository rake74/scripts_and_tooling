#!/bin/bash

# Set script name for help output.
myname=$(basename "$0")
readonly myname

# Set directory for working files.
mydir=$(dirname "$(readlink -f "$0")")
readonly mydir
# Set dir name for help output.
IFS='/' read -ra parts <<< "$mydir"
showdir="${parts[-2]}/${parts[-1]}"
readonly showdir

COMMIT=false
COMMIT_MSG="Rebuild ${showdir}/README.md"
GLOW_TEST=false
VERBOSE=false

usage() {
  cat <<EO_USAGE

Usage: $myname [OPTIONS]

Builds $showdir/README.md from scripts self-documentation.
* Scripts with '--help' will have their usage output used.
* Scripts with lines that start with '##' will be used otherwise.
* Scripts missing both will not included.

OPTIONS:

  -c, --commit   Commit and push changes to README.md.
                 Current: ${COMMIT}

  -m, --message  Commit message to use when commiting.
                 Current: ${COMMIT_MSG}

  -g, --glow     Show results with glow using terminal width and pager.
                 When glow exists non-zero, --commit will reset to false:
                 * When 0 - e.g.: user pressed 'q', commit unchanged.
                 * When 130 - e.g.: user pressed 'Ctrl-C', commit skipped.
                 Current: ${GLOW_TEST}

  -v, --verbose  Be chatty while working, helpful when debugging.
                 Current: ${VERBOSE}

  -h, --help     Show this message and exit.

NOTES:
  GIT:
    git and local repo are assumed to be fully setup and ready.
  GLOW:
    glow supports a configuration file and would use PAGER if set so it is
    micro-managed by running:
      PAGER='less -r' glow --config /dev/null -p -w \$(tput cols) README.md

EO_USAGE
  exit 0
}

exit_err() { echo -e "$@" 1>&2 ; exit 1 ; }
verbose()  { $VERBOSE && echo -e "$@" 1>&2 ; }

while (( $# > 0 )); do
  ARG=$1 ; shift
  case "$ARG" in
    *=* ) ARGV=${ARG#*=} ; myshift=':'     ;;
    *   ) ARGV=${1:-}    ; myshift='shift' ;;
  esac
  case "$ARG" in
    -c | --commit  ) COMMIT=true                   ;;
    -m | --message ) COMMIT_MSG="$ARGV" ; $myshift ;;
    -g | --glow    ) GLOW_TEST=true                ;;
    -v | --verbose ) VERBOSE=true                  ;;
    -h | --help    ) usage                         ;;
    *              ) exit_err "Unknown arg: $ARG"  ;;
  esac
done

cd "${mydir}"

verbose "--- Starting identification of scripts ---"

dump_list_sorted() { printf -- '- %s\n' "$@" | sort -V ; }

mapfile -t help_providing_scripts < <(
  grep -l -E '(--help|argparse|ArgumentParser)' --exclude='*.md' -- * \
  | sort -V
)
verbose "Help providing scripts:\n$(dump_list_sorted "${help_providing_scripts[@]}")"

mapfile -t self_doc_dbl_hash < <(
  grep '^##' -l --exclude='*.md' -- * \
  | sort -V
)
verbose "Self documenting with double hash (##) scripts:\n$(dump_list_sorted "${self_doc_dbl_hash[@]}")"

# To prevent a script from being included twice, remove from self_doc_dbl_hash
# those scripts that exist in help_providing_scripts
verbose "Check if help providing scripts are duplicated in self document scripts list..."
item_removed=false
for ((s=0;s<${#self_doc_dbl_hash[@]};s++)) ; do
  sddh=${self_doc_dbl_hash[$s]}
  verbose "... checking ${sddh} ..."
  for hps in "${help_providing_scripts[@]}" ; do
    if [ "${sddh}" == "${hps}" ] ; then
      verbose "... removing ${sddh} from self documentating scripts."
      self_doc_dbl_hash[s]=''
      item_removed=true
      break
    fi
  done
done
if $item_removed ; then
  mapfile -t self_doc_dbl_hash < <(
    printf '%s\n' "${self_doc_dbl_hash[@]}" | grep -v '^$'
  )
  verbose "Scrubbed self documenting with double hash (##) scripts:\n$(dump_list_sorted "${self_doc_dbl_hash[@]}")"
fi

verbose "Collecting basic info for each script..."
declare -A short_desc

verbose "Help providing scripts ..."
for ((x=0;x<${#help_providing_scripts[@]};x++)) ; do
  this_script=${help_providing_scripts[$x]}
  this_short=$(
    "./$this_script" --help \
    | grep -A10 '^[uU]sage:' \
    | grep -v -e '^[uU]sage:' -e '^[[:space:]]' -e '^$' \
    | head -n1
  )
  verbose "... ${this_script} got: ${this_short}"
  short_desc[$this_script]=$this_short
done

verbose "Self documenting with double hash scripts ..."
for ((x=0;x<${#self_doc_dbl_hash[@]};x++)) ; do
  this_script=${self_doc_dbl_hash[$x]}
  this_short=$(grep '^##' "${this_script}" | head -n1 | cut -d' ' -f2-)
  verbose "... ${this_script} got: ${this_short}"
  short_desc[$this_script]=$this_short
done

verbose ''
verbose "--- Starting build of README.md ---"
ttt='```'
headerlink() {
  local inbound safe
  inbound=${1}
  safe=$(sed -e 's/[^a-zA-Z0-9 _-]//g' \
             -e 's/ /-/g'              \
             -e 's/-\+/-/g'            \
             -e 's/^-//'               \
             -e 's/-$//' <<<"${inbound,,}")
  echo "* [${inbound}](#$safe) - ${short_desc[$inbound]}"
}

{
  cat << EO_HEADER
# Bin (Utilities)

Shell functions and scripts for workflow automation and system management.

Documentation is provided from each directly via --help output or lines that start with two hashes (##).
See: [Documentating Scripts](#documenting-scripts) below.

---

EO_HEADER

  # Build ToC here
  verbose "Building TOC ..."
  echo "## Contents"
  echo '<!-- TOC-Start -->'
  {
    for ((x=0;x<${#help_providing_scripts[@]};x++)) ; do
      headerlink "${help_providing_scripts[$x]}"
    done
    for ((x=0;x<${#self_doc_dbl_hash[@]};x++)) ; do
      headerlink "${self_doc_dbl_hash[$x]}"
    done
  } | sort -V
  echo '<!-- TOC-End -->'

  echo -e "\n---\n"

  verbose "- working through help providing scripts ..."
  echo '## Scripts with --help output'
  for ((x=0;x<${#help_providing_scripts[@]};x++)) ; do
    this_script=${help_providing_scripts[$x]}
    verbose "... ${this_script}"
    help_output=$("./${this_script}" --help 2> /dev/null)
    echo
    echo "### [${ttt}${this_script}${ttt}]($this_script)"
    echo "${ttt}"
    if [ -z "${help_output}" ]
      then echo '(fail to get --help output)'
      else echo "$help_output" | sed -e :a -e '/./,$!d;/^\n*$/{$d;N;};/\n$/ba'
    fi
    echo "${ttt}"
  done

  echo -e "\n---\n"

  verbose "- working through self documenting with double hash (##) scripts ..."
  echo '## Scripts self documented with double hashes'
  for ((x=0;x<${#self_doc_dbl_hash[@]};x++)) ; do
    this_script=${self_doc_dbl_hash[$x]}
    verbose "... ${this_script}"
    help_output=$(
      sed -nE '/^##/!d ; s/^##$// ; s/^## // ; p' "${this_script}" \
    )
    echo
    echo "### [${this_script}]($this_script)"
    echo "${ttt}"
    if [ -z "${help_output}" ]
      then echo '(fail to get self documentation)'
      else echo "$help_output" | sed -e :a -e '/./,$!d;/^\n*$/{$d;N;};/\n$/ba'
    fi
    echo "${ttt}"
  done

cat << EO_FOOTER

---

## Documenting scripts

The standard for this directory/repo to enable automated documentation is to ensure documentation is provided by the scripts themselves.

There are two primary methods use to get synopsis and documentation:
* When the script supports ${ttt}--help${ttt} that will be used.
* Otherwise, the script will be scanned for lines that start with double hashes ${ttt}^##${ttt}.

The full results are used in this ${ttt}README.md${ttt} as each script's documentation, and the synopsis is used here in Contents list and in ${ttt}../README.md${ttt}.

Once the script is ready to be commited update ${ttt}README.md${ttt} and ${ttt}../README.md${ttt} by running:
${ttt}
./readme-updates.sh
${ttt}

### Synopsis
For the synopsis the scripts should strictly follow the below:

### Scripts with --help
The usage output, obtained by running the script with ${ttt}--help${ttt} will be parsed by ${ttt}grep${ttt}ing for ${ttt}Usage:${ttt} followed by the next two lines, of which the last line is used:
${ttt}
Usage: ...

Short one line description here.
${ttt}

### Script using double hashes (##)
This is much simpler: the first line is used as the synopsis.
EO_FOOTER
} > README.md

verbose "Updating ../README.md with new synopsis..."
bin_toc_content=$(awk '
  /TOC-Start/,/TOC-End/ {
    if (!/TOC-Start/ && !/TOC-End/) {
      gsub(/\(#/, "(bin/README.md#")
      print
    }
  }' README.md
)
sed -i '/BIN-TOC-Start/,/BIN-TOC-End/{
  /BIN-TOC-Start/!{/BIN-TOC-End/!d;}
  /BIN-TOC-Start/r /dev/stdin
}' ../README.md <<< "$bin_toc_content"

if $GLOW_TEST ; then
  PAGER='less -r' glow --config /dev/null -p -w "$(tput cols)" README.md \
  || COMMIT=false
fi

if $COMMIT ; then
  verbose "Committing and pushing README.md and ../README.md ..."
  if git diff --quiet README.md ../README.md ; then
    verbose "No changes to README.md or ../README.md, skipping git add/commit/push."
  else
    verbose "... adding ..."
    git add README.md ../README.md
    verbose "... committing ..."
    git commit -m "${COMMIT_MSG}"
    verbose "... pushing ..."
    git push
  fi
fi

# Bin (Utilities)

Shell functions and scripts for workflow automation and system management.

Documentation is provided from each directly via --help output or lines that start with two hashes (##).
See: [Documentating Scripts](#documenting-scripts) below.

---

## Contents
<!-- TOC-Start -->
* [bash_strings.sh](#bash_stringssh) - Defines shell function to print bash string manipulation cheat sheet.
* [check_lost_gui_apps.sh](#check_lost_gui_appssh) - Defines shell function to check for potentially lost WSL GUI applications.
* [cred_mgmt.sh](#cred_mgmtsh) - Defines shell functions to load and delete credentials as env vars.
* [get_ca_certs.sh](#get_ca_certssh) - Extract CA certificates from an HTTPS endpoint and install to system trust store.
* [gitlab_group_clone.sh](#gitlab_group_clonesh) - Clone and optionally update all GitLab repositories in a group.
* [gitlab_update_all_groups.sh](#gitlab_update_all_groupssh) - Uses gitlab_group_clone.sh to update group(s) repos.
* [readme-builder.sh](#readme-buildersh) - Builds work_environment/bin/README.md from scripts self-documentation.
* [repo.sh](#reposh) - Repo is a shell function that changes the current directory to a git repository
* [resolv_wrangler.sh](#resolv_wranglersh) - Manage/extend resolv.conf in WSL environment.
* [sc-filter.sh](#sc-filtersh) - Define shell function sc that wraps shellcheck to show only location, code, and error messages
* [shellcheck_update.sh](#shellcheck_updatesh) - Manage shellcheck local availability with symlink in ~/bin.
* [ssh_agenter.sh](#ssh_agentersh) - Ensures ssh-agent running saving vars for reuse in other sessions.
* [venv.sh](#venvsh) - Manage local Python virtual environment at .venv
<!-- TOC-End -->

---

## Scripts with --help output

### [```get_ca_certs.sh```](get_ca_certs.sh)
```
Usage: get_ca_certs.sh [OPTIONS] <target>

Extract CA certificates from an HTTPS endpoint and install to system trust store.

ARGUMENTS:
  target                    Target server (hostname:port or https://url)
                            Examples: example.com:443
                                     https://internal-server.corp.local:8443

OPTIONS:
  -d, --dry-run             Show what would be installed without installing
                            Current: false

  -v, --verbose             Show detailed output
                            Current: false

  -q, --quiet               Only show errors and final summary
                            Current: false

  -c, --cert-dir PATH       System certificate directory
                            Current: /etc/pki/ca-trust/source/anchors

  -h, --help                Show this help message and exit

EXAMPLES:
  # Install CA certs from endpoint
  sudo get_ca_certs.sh example.com:443

  # Preview what would be installed
  get_ca_certs.sh --dry-run --verbose internal-ca.corp.local

  # Use custom cert directory
  sudo get_ca_certs.sh --cert-dir /usr/local/share/ca-certificates example.com

PROCESS:
  1. Retrieve the full certificate chain from the endpoint
  2. Extract individual certificates
  3. Identify CA certificates by subject and Basic Constraints
  4. Install matching certificates to /etc/pki/ca-trust/source/anchors
  5. Run update-ca-trust to refresh the system trust store

NOTES:
  - Requires root/sudo privileges to install certificates
  - Variables can be set by env vars or defined in config:
      ~/.config/get_ca_certs
```

### [```gitlab_group_clone.sh```](gitlab_group_clone.sh)
```
Usage: gitlab_group_clone.sh [OPTIONS]

Clone and optionally update all GitLab repositories in a group.
Includes subgroups and sets up a matching directory structure.
Supports listing groups available to token owner, and listing repos per group.

OPTIONS:
  -g, --gitlab ORG          Use predefined GitLab organization
                            Available orgs: 
                            Auto-sets token to ~/.ssh/gitlab-ORG-token
                            Current: 

  -s, --server HOST         GitLab server hostname (overrides --gitlab)
                            Current: none

  -U, --user USER           GitLab server username (overrides --gitlab)
                            Current: none

  -G, --group ID            Group path, name, or numeric ID to clone
                            Supports subgroups (e.g., parent/subgroup)
                            Current: TBD_puppet

  -n, --no-subgroups        Disable including subgroups.
                            Current: false

  -r, --root PATH           Local root directory for cloned repos
                            Current: /home/USERNAME/repos

  -t, --token FILE|VALUE    GitLab API token or path to token file
                            Current: /home/USERNAME/.ssh/gitlab-TBD-token

  -u, --update              Update existing repositories (git pull)
                            Will not change branch from current unless
                              --all-branches is set.
                            Current: false

  -a, --all-branches        Update remote branches that match below list and the
                            current branch:
                            Branch list: main master production develop test
                            Current: false

  -l, --list                List groups available to token owner and exit
                            Current: false

  -L, --list-repos          List repos in group and exit
                            Current: false

  -H, --no-headers          Skip printing headers in output.
                            Current: false
  -q, --quiet               Only print requested output or repo progress.
                            Current: false

  -d, --debug               Print debug output.
                            Current: false

  -h, --help                Show this help message and exit

EXAMPLES:
  # List available groups
  gitlab_group_clone.sh --gitlab TBD --list

  # Clone all repos from a group
  gitlab_group_clone.sh --gitlab TBD --group TBD_puppet

  # Clone and update existing repos
  gitlab_group_clone.sh --gitlab TBD --group TBD_puppet --update

  # Use subgroup with custom root
  gitlab_group_clone.sh -g TBD -G TBD_puppet/modules -r ~/my-repos

NOTES:
  Variables at the start of script can be set by env vars or defined in config:
    ~/.config/gitlab_group_clone
```

### [```gitlab_update_all_groups.sh```](gitlab_update_all_groups.sh)
```
Usage: gitlab_update_all_groups.sh [OPTIONS]

Uses gitlab_group_clone.sh to update group(s) repos.

OPTIONS:
  -g, gitlab ORG      Select predefined GitLab organization(s),
                      Comma separated, may be repeated.
                      Available orgs: TBD ARES MENTORG
                      (See gitlab_group_clone.sh --help)
                      Will default to 'TBD' if unset.

  -a, --all-branches  Update remote branches that match below list and the
                      current branch:
                      Branch list: main master production develop test
                      (See gitlab_group_clone.sh --help)

  -d, --debug         Pass --debug argument to gitlab_group_clone.sh
                      Current: false

  -h, --help          Show this message and exit

This script will:
  Get the list of groups from from each server, :
    gitlab_group_clone.sh --list --gitlab 
  .. and for each to clone/update:
    gitlab_group_clone.sh --update --no-subgroups --gitlab  --group GROUP
  .. with the additional argument --all-branch if set here.
```

### [```readme-builder.sh```](readme-builder.sh)
```
Usage: readme-builder.sh [OPTIONS]

Builds work_environment/bin/README.md from scripts self-documentation.
* Scripts with '--help' will have their usage output used.
* Scripts with lines that start with '##' will be used otherwise.
* Scripts missing both will not included.

OPTIONS:

  -c, --commit   Commit and push changes to README.md.
                 Current: false

  -m, --message  Commit message to use when commiting.
                 Current: Rebuild work_environment/bin/README.md

  -g, --glow     Show results with glow using terminal width and pager.
                 When glow exists non-zero, --commit will reset to false:
                 * When 0 - e.g.: user pressed 'q', commit unchanged.
                 * When 130 - e.g.: user pressed 'Ctrl-C', commit skipped.
                 Current: false

  -v, --verbose  Be chatty while working, helpful when debugging.
                 Current: false

  -h, --help     Show this message and exit.

NOTES:
  GIT:
    git and local repo are assumed to be fully setup and ready.
  GLOW:
    glow supports a configuration file and would use PAGER if set so it is
    micro-managed by running:
      PAGER='less -r' glow --config /dev/null -p -w $(tput cols) README.md
```

### [```repo.sh```](repo.sh)
```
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
```

### [```shellcheck_update.sh```](shellcheck_update.sh)
```
Usage: shellcheck_update.sh [options]

Manage shellcheck local availability with symlink in ~/bin.
Uses the linux.x86_64.tar.xz version.

OPTIONS:
  -v, --version VER  Use specific version of shellcheck.
                     Current: latest

  -l, --list         Show available downloaded versions and exit.
                     Current: false

  -d, --delete VER   Delete specific version of shellcheck.
                     Current: unset

  -h, --help         Show this message and exit

NOTES:
* Will download specific version if not available locally (including latest).
* Stores extracted versions in ~/.shellcheck/
* Creates symlink at ~/.shellcheck/selected pointing to selected version.
* When deleting, will point symlink at newest remaining version.

EXAMPLE:
  Simply ensure latest:    shellcheck_update.sh
  Use specific version:    shellcheck_update.sh --version v0.11.0
  Delete a version:        shellcheck_update.sh --delete v0.11.0
  List available versions: shellcheck_update.sh --list
```

---

## Scripts self documented with double hashes

### [bash_strings.sh](bash_strings.sh)
```
Defines shell function to print bash string manipulation cheat sheet.

Intended to be sourced in shell startup scripts (written for Bash).
```

### [check_lost_gui_apps.sh](check_lost_gui_apps.sh)
```
Defines shell function to check for potentially lost WSL GUI applications.
It used a default list of common GUI terminal applications.
Flexibility is made available by:
  Overriding the default list by defining array WIN_TOOLS.
  Adding to the WIN_TOOLS by defining array WIN_TOOLS_EXTRA.
  Always report found processes by defining var CHECK_LOST_GUI_VERBOSE.

Intended to be sourced in shell startup scripts (written for Bash).
```

### [cred_mgmt.sh](cred_mgmt.sh)
```
Defines shell functions to load and delete credentials as env vars.
This relies on:
  package: age (from epel currently)
  env var: SSH_KEY_NAMES=~/.ssh/id_ed25519 # default
  env var: CRED_FILE=~/.ssh/creds          # default
Notes:
  Decrypted output must be in format var=value - on a single line.
  To create new file:
    age -e -R ${SSH_KEY_NAME}.pub -a -o ${CRED_FILE} [source file]
    be sure to clear up source file.

Intended to be sourced in shell startup scripts (written for Bash).
```

### [resolv_wrangler.sh](resolv_wrangler.sh)
```
Manage/extend resolv.conf in WSL environment.
(Author recommends against trying to fight WSL networking configuration).

Redefine/refine resolv.conf search setting from user's ssh config
CanonicalDomains parameter, and appending unique elements in resolv.conf
to the end.
Also ensures resolv.conf options timeout:1 and attempts:1 are set, while
retaining any options that may have been found in resolv.conf.

Implmentation will result in the original /etc/resolv.conf - a symlink
being moved to /etc/resolv.conf-real, and a file (not symlink) managed
at /etc/resolv.conf.

Will also create systemd user unit file and timer to ensure any changes
to /etc/resolv.conf-real are updated in /etc/resolv.conf.
The systemd unit file will run this script, which will skip systemd

Intended to be sourced in shell startup scripts (written for Bash).
```

### [sc-filter.sh](sc-filter.sh)
```
Define shell function sc that wraps shellcheck to show only location, code, and error messages
Handles both colored and non-colored output
Preserves leading spaces for pointer hints, removes "Did you mean" sections
Collects all SC codes and generates links for all at the end.
Usage: sc [file list]
```

### [ssh_agenter.sh](ssh_agenter.sh)
```
Ensures ssh-agent running saving vars for reuse in other sessions.

This script starts ssh-agent if not running, saves its environment variables,
and dynamically loads all private keys that the ssh client would use, thus
enabling other shell instances to share usage of the ssh-agent.

Intended to be sourced in shell startup scripts (written for Bash).
```

---

## Documenting scripts

The standard for this directory/repo to enable automated documentation is to ensure documentation is provided by the scripts themselves.

There are two primary methods use to get synopsis and documentation:
* When the script supports ```--help``` that will be used.
* Otherwise, the script will be scanned for lines that start with double hashes ```^##```.

The full results are used in this ```README.md``` as each script's documentation, and the synopsis is used here in Contents list and in ```../README.md```.

Once the script is ready to be commited update ```README.md``` and ```../README.md``` by running:
```
./readme-updates.sh
```

### Synopsis
For the synopsis the scripts should strictly follow the below:

### Scripts with --help
The usage output, obtained by running the script with ```--help``` will be parsed by ```grep```ing for ```Usage:``` followed by the next two lines, of which the last line is used:
```
Usage: ...

Short one line description here.
```

### Script using double hashes (##)
This is much simpler: the first line is used as the synopsis.

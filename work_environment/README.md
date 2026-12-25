# Dotfiles

Configuration files for shell environment and development tools.

## Files

### [bash_profile](bash_profile)
Bash login shell configuration. Source this in your ```~/.bash_profile``` or create a symlink:
```bash
ln -s /path/to/repo/dotfiles/bash_profile ~/.bash_profile
```

### [gitconfig](gitconfig)
Git global configuration (user settings, aliases, etc.). Install to ```~/.gitconfig```:
```bash
ln -s /path/to/repo/dotfiles/gitconfig ~/.gitconfig
```

## [gitignore_global](gitignore_global)
Git global gitignore, works in tandem with repo specific .gitignore files.
```bash
ln -s /path/to/repo/dotfiles/gitignore_global ~/.gitignore_global
```

## [shellcheckrc](shellcheckrc)
shellcheck rc file, disables specific checks.
```bash
ln -s /path/to/repo/dotfiles/shellcheckrc ~/.shellcheckrc
```

### [ssh_config](ssh_config)
SSH client configuration with host aliases and settings. Install to ```~/.ssh/config```:
```bash
ln -s /path/to/repo/dotfiles/ssh_config ~/.ssh/config
```

### [vimrc](vimrc)
Vim editor configuration. Install to ```~/.vimrc```:
```bash
ln -s /path/to/repo/dotfiles/vimrc ~/.vimrc
```

## Installation

**Review each file before installing** to ensure settings match your preferences and environment.

Recommended approach using symlinks:
```bash
# Backup existing configs first
mkdir -p ~/.config/dotfiles-backup
cp ~/.bash_profile ~/.config/dotfiles-backup/ 2>/dev/null
cp ~/.vimrc ~/.config/dotfiles-backup/ 2>/dev/null
cp ~/.ssh/config ~/.config/dotfiles-backup/ 2>/dev/null
cp ~/.gitconfig ~/.config/dotfiles-backup/ 2>/dev/null

# Create symlinks
ln -sf /path/to/repo/dotfiles/bash_profile ~/.bash_profile
ln -sf /path/to/repo/dotfiles/vimrc ~/.vimrc
ln -sf /path/to/repo/dotfiles/ssh_config ~/.ssh/config
ln -sf /path/to/repo/dotfiles/gitconfig ~/.gitconfig
```

## Notes

- These dotfiles are tailored for a WSL/Linux environment
- ```ssh_config``` and ```gitconfig``` contain user- and host-specific configurations - review before use
- Symlinks allow you to keep configs in version control while using them system-wide

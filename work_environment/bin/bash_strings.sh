# shellcheck shell=bash
## Defines shell function to print bash string manipulation cheat sheet.
##
## Intended to be sourced in shell startup scripts (written for Bash).

bash_strings() {
  cat << 'EOF'
Syntax Pattern          | Meaning
------------------------|------------------------------------------
${var#pattern}          | Remove shortest match from start
${var##pattern}         | Remove longest match from start
${var%pattern}          | Remove shortest match from end
${var%%pattern}         | Remove longest match from end
${var/pattern/string}   | Replace first match
${var//pattern/string}  | Replace all matches
${var/#pattern/string}  | Replace match at start
${var/%pattern/string}  | Replace match at end
${var:offset}           | Substring from offset
${var:offset:length}    | Substring with length
${var^}                 | Uppercase first char
${var^^}                | Uppercase all
${var,}                 | Lowercase first char
${var,,}                | Lowercase all
${#var}                 | String length
${var:-default}         | Use default if unset/empty
${var:=default}         | Assign default if unset/empty
EOF
}

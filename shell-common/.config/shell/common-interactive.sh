# Shared interactive config (bash + zsh)

# eza-backed listings where eza is installed (Brewfile); plain ls otherwise.
if command -v eza >/dev/null 2>&1; then
  # eza 0.23+ reads a non-terminal stdin as its list of paths, so a bare `eza`
  # prints nothing under agents, scripts, and CI (eza-community/eza#1568).
  # There, list `.` unless a path argument is given. The word after a flag that
  # requires a value (-L 2, -I foo, -s size) is not a path; give optional
  # values with `=` (--color=never).
  _eza() {
    if [ ! -t 0 ]; then
      local arg is_value=
      for arg in "$@"; do
        if [ -n "$is_value" ]; then
          is_value=
          continue
        fi
        case "$arg" in
          --level | --width | --ignore-glob | --sort | --time | --time-style | \
            --color-scale-mode | -[LwIst] | -[!-]*[LwIst])
            is_value=1
            ;;
          -*) ;;
          *)
            command eza "$@"
            return
            ;;
        esac
      done
      set -- "$@" .
    fi
    command eza "$@"
  }

  alias ll='_eza -la --group-directories-first'
  alias la='_eza -a --group-directories-first'

  # List Tree: hidden files, type markers, directories first, one level deep,
  # skipping .git and anything gitignored. A leading number sets the depth:
  # `lst 3 src` shows three levels of src.
  lst() {
    local level=1
    case "${1:-}" in
      '' | *[!0-9]*) ;;
      *)
        level="$1"
        shift
        ;;
    esac
    _eza --tree --level="$level" -a --group-directories-first \
      --classify=always --git-ignore "$@"
  }
else
  alias ll='ls -alF'
  alias la='ls -A'
fi
alias l='ls -CF'

# git shortcuts
alias g='git'
alias gs='git st'
alias gf='git fetch'
alias gd='git diff'
alias gc='git commit'
alias gp='git push'
alias gl='git lg'

# lab
alias lab-fix-term='infocmp -x | ssh wk "tic -x /dev/stdin" && infocmp -x | ssh hermes "tic -x /dev/stdin"'

# secrets: macOS Keychain lookups (generic passwords, looked up by service name).
#   sec NAME      copy to the clipboard (cleared after 45 s if unchanged)
#   sec -p NAME   print to stdout, e.g. TOKEN=$(sec -p cf-token)
#   sec           list short names and every lab Keychain item
# NAME is a short name below or any full Keychain service name.
_sec_service() {
  case "$1" in
    sso-patrick) echo authelia-patrick ;;
    sso-cooper) echo authelia-cooper ;;
    sso-owui-client) echo authelia-oidc-open-webui ;;
    sso-todo-client) echo authelia-oidc-opentodo ;;
    todo-owner) echo opentodo-owner ;;
    owui-admin) echo open-webui-admin ;;
    llm-master) echo litellm-master-key ;;
    llm-*) echo "litellm-key-${1#llm-}" ;; # llm-cooper, llm-owui-patrick, llm-owui-images
    cf-token) echo cloudflare-dns-api-token ;;
    restic) echo restic-darkrock-copy1 ;;
    unifi) echo unifi-api ;;
    *) echo "$1" ;;
  esac
}
sec() {
  if [ "$(uname)" != Darwin ]; then echo "sec: macOS Keychain only" >&2; return 1; fi
  local print=0
  [ "$1" = "-p" ] && { print=1; shift; }
  if [ -z "$1" ]; then
    echo "short names: sso-patrick sso-cooper sso-owui-client sso-todo-client todo-owner owui-admin llm-master llm-<key> cf-token restic unifi"
    echo "keychain:"
    security dump-keychain 2>/dev/null | sed -n 's/.*"svce"<blob>="\(.*\)"/  \1/p' |
      grep -E 'authelia|litellm|open-webui|opendesign|opentodo|beszel|ses-smtp|cloudflare|restic|unifi' | sort -u
    return 0
  fi
  local svc val
  svc=$(_sec_service "$1")
  val=$(security find-generic-password -s "$svc" -w 2>/dev/null) || {
    echo "sec: no Keychain item '$svc'" >&2; return 1; }
  if [ "$print" = 1 ]; then printf '%s\n' "$val"; return 0; fi
  printf '%s' "$val" | pbcopy
  echo "copied $svc (clears in 45 s)"
  ( sleep 45; [ "$(pbpaste)" = "$val" ] && printf '' | pbcopy ) >/dev/null 2>&1 &
  disown 2>/dev/null
}

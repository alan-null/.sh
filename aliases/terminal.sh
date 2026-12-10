# terminal aliases

alias cls='clear'
# eza from diff-hub/eza via app-update; fall back to plain ls if missing
if command -v eza >/dev/null 2>&1; then
  alias ls='eza'
  alias lt='eza -T -L 3 --git-ignore'
fi

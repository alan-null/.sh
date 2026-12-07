# Inline history suggestions with a dropdown, similar to PowerShell PSReadLine's
# PredictionSource=History. As you type, the most recent history entries that
# start with the current buffer are listed under the prompt. The first one is
# also shown dimmed after the cursor.
#
# Keys (only while the list is shown):
#   Right (cursor at end)  accept the selected entry
#   Down / Up              move the selection
# Everything else behaves as before.
#
# Disable: export SH_AUTOSUGGEST=0 before this file is sourced.

[[ "${SH_AUTOSUGGEST:-1}" == 1 ]] || return 0
[[ -o interactive ]] || return 0

autoload -Uz add-zle-hook-widget
zle_highlight+=(postdisplay:fg=8)

typeset -gi SH_SUGGEST_MAX=8
typeset -gi SH_SUGGEST_SEL=0
typeset -gi SH_SUGGEST_NAV=0
typeset -g SH_SUGGEST_BUFFER=
typeset -g SH_SUGGEST_TEXT=
typeset -ga SH_SUGGEST_MATCHES=()

# Newest-first, de-duplicated history. Loaded once, on first use: zsh reads
# HISTFILE only after .zshrc finishes, so loading here would see nothing.
# New commands are added at the front when they run, so no re-read is needed.
typeset -ga SH_HIST_LIST=()
typeset -gi SH_HIST_LOADED=0
sh::hist-load() {
  local -aU lines
  lines=(${(Oa)${(f)"$(fc -ln 1 2>/dev/null)"}})
  SH_HIST_LIST=(${lines})
  SH_HIST_LOADED=1
}

# Build the dropdown: ghost text for the selected entry, then the list.
sh::suggest-render() {
  local i out
  if (( ${#SH_SUGGEST_MATCHES} == 0 )); then
    SH_SUGGEST_TEXT=
    POSTDISPLAY=
    return 0
  fi
  local sel=${SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
  SH_SUGGEST_TEXT=
  [[ $sel == "$BUFFER"* ]] && SH_SUGGEST_TEXT=${sel#"$BUFFER"}
  out=$SH_SUGGEST_TEXT
  for (( i = 1; i <= ${#SH_SUGGEST_MATCHES}; i++ )); do
    if (( i - 1 == SH_SUGGEST_SEL )); then
      # Zle prints POSTDISPLAY literally, so no ANSI styling here; the
      # marker is the only per-row highlight this approach can show.
      out+=$'\n❯ '$SH_SUGGEST_MATCHES[i]
    else
      out+=$'\n  '$SH_SUGGEST_MATCHES[i]
    fi
  done
  POSTDISPLAY=$out
}

# Typed text is bold; the dimmed suggestion after it comes from POSTDISPLAY.
sh::suggest-highlight() {
  if [[ -n $BUFFER ]] && (( ${#SH_SUGGEST_MATCHES} )); then
    region_highlight=("0 ${#BUFFER} bold")
  else
    region_highlight=()
  fi
}

sh::suggest-redraw() {
  (( SH_HIST_LOADED )) || sh::hist-load
  if [[ $BUFFER != $SH_SUGGEST_BUFFER ]]; then
    SH_SUGGEST_BUFFER=$BUFFER
    SH_SUGGEST_SEL=0
    SH_SUGGEST_NAV=0
    SH_SUGGEST_MATCHES=()
    if [[ -n $BUFFER ]]; then
      # Prefix matches first, then entries that merely contain the text.
      # (M) keeps matches; the outer filter drops the exact typed text.
      local -a prefix contains
      prefix=(${(M)SH_HIST_LIST:#${(b)BUFFER}*})
      contains=(${(M)SH_HIST_LIST:#*${(b)BUFFER}*})
      SH_SUGGEST_MATCHES=(${prefix} ${contains:#${(b)BUFFER}*})
      SH_SUGGEST_MATCHES=(${(u)SH_SUGGEST_MATCHES:#${(b)BUFFER}})
      SH_SUGGEST_MATCHES=(${SH_SUGGEST_MATCHES[1,SH_SUGGEST_MAX]})
    fi
  fi
  sh::suggest-render
  sh::suggest-highlight
}

sh::suggest-clear() {
  region_highlight=()
  if [[ -n $BUFFER ]]; then
    SH_HIST_LIST=("$BUFFER" "${(@)SH_HIST_LIST:#${(b)BUFFER}}")
  fi
  POSTDISPLAY=
  SH_SUGGEST_TEXT=
  SH_SUGGEST_MATCHES=()
  SH_SUGGEST_SEL=0
  SH_SUGGEST_NAV=0
  SH_SUGGEST_BUFFER=
}

# Right arrow at end of line accepts the selected entry, otherwise moves.
sh::suggest-accept() {
  if (( ${#SH_SUGGEST_MATCHES} )) && [[ $CURSOR == $#BUFFER ]]; then
    BUFFER=${SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
    CURSOR=$#BUFFER
    SH_SUGGEST_BUFFER=$BUFFER
    SH_SUGGEST_MATCHES=()
    SH_SUGGEST_SEL=0
    sh::suggest-render
  else
    zle key-right
  fi
}

# Enter runs the highlighted entry once the user has moved the selection with
# Up/Down; otherwise it runs exactly what was typed.
sh::suggest-enter() {
  if (( SH_SUGGEST_NAV && ${#SH_SUGGEST_MATCHES} )); then
    BUFFER=${SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
    CURSOR=$#BUFFER
  fi
  zle accept-line
}

# Tab fills in the selected entry without running it; with no list, it does
# the usual completion.
sh::suggest-tab() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    BUFFER=${SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
    CURSOR=$#BUFFER
    SH_SUGGEST_BUFFER=$BUFFER
    SH_SUGGEST_MATCHES=()
    SH_SUGGEST_SEL=0
    sh::suggest-render
  else
    zle expand-or-complete
  fi
}

sh::suggest-down() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    SH_SUGGEST_NAV=1
    (( SH_SUGGEST_SEL = (SH_SUGGEST_SEL + 1) % ${#SH_SUGGEST_MATCHES} ))
    sh::suggest-render
  else
    zle down-line-or-history
  fi
}

# Page Up / Page Down jump to the first / last entry while the list is open.
sh::suggest-first() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    SH_SUGGEST_NAV=1
    SH_SUGGEST_SEL=0
    sh::suggest-render
  fi
}

sh::suggest-last() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    SH_SUGGEST_NAV=1
    SH_SUGGEST_SEL=$(( ${#SH_SUGGEST_MATCHES} - 1 ))
    sh::suggest-render
  fi
}

sh::suggest-up() {
  if (( ${#SH_SUGGEST_MATCHES} && SH_SUGGEST_SEL > 0 )); then
    SH_SUGGEST_NAV=1
    (( SH_SUGGEST_SEL-- ))
    sh::suggest-render
  else
    zle up-line-or-history
  fi
}

add-zle-hook-widget line-pre-redraw sh::suggest-redraw
add-zle-hook-widget line-finish sh::suggest-clear

zle -N sh::suggest-accept
zle -N sh::suggest-down
zle -N sh::suggest-up
zle -N sh::suggest-enter
bindkey '^M' sh::suggest-enter
zle -N sh::suggest-tab
bindkey '^I' sh::suggest-tab

# Escape cancels the typed line like Ctrl+C while the list is open; with no
# list it keeps the existing Escape behaviour from .zshrc.
sh::suggest-escape() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    # Empty the line and drop the list without running or recording it.
    BUFFER=
    CURSOR=0
    sh::suggest-clear
    zle redisplay
  else
    zle key-esc
  fi
}
zle -N sh::suggest-escape
bindkey '^[' sh::suggest-escape
bindkey "$KEY_RIGHT" sh::suggest-accept
bindkey "^[[B" sh::suggest-down
bindkey "^[OB" sh::suggest-down
bindkey "^[[A" sh::suggest-up
bindkey "^[OA" sh::suggest-up
zle -N sh::suggest-first
zle -N sh::suggest-last
bindkey "^[[5~" sh::suggest-first
bindkey "^[[6~" sh::suggest-last

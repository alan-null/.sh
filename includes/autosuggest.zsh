# Inline history suggestions with a dropdown, similar to PowerShell PSReadLine's
# PredictionSource=History in ListView mode. As you type, the most recent
# history entries that match the current buffer are listed under the prompt.
# Nothing is selected until you press Down; the selected entry is then also
# shown dimmed after the cursor.
#
# Keys (only while the list is shown):
#   Right (cursor at end)  accept the selected entry
#   Down / Up              move the selection (Up from the first entry, or
#                          Down from the last, goes back to no selection)
# Everything else behaves as before.
#
# Disable: export SH_AUTOSUGGEST=0 before this file is sourced.

[[ "${SH_AUTOSUGGEST:-1}" == 1 ]] || return 0
[[ -o interactive ]] || return 0

autoload -Uz add-zle-hook-widget
zle_highlight+=(postdisplay:fg=8)

typeset -gi SH_SUGGEST_MAX=8
# Index of the selected entry; -1 means nothing is selected.
typeset -gi SH_SUGGEST_SEL=-1
typeset -g SH_SUGGEST_BUFFER=
typeset -g SH_SUGGEST_TEXT=
typeset -ga SH_SUGGEST_MATCHES=()
# Where the selection marker starts in POSTDISPLAY; -1 when nothing is selected.
typeset -gi SH_SUGGEST_MARK_POS=-1

# Selection marker: a Nerd Font chevron when one is installed, else the plain
# one. The shell cannot see the terminal's font, so this checks the installed
# fonts; set SH_NERD_FONT=1/0 to override (e.g. over SSH), or set
# SH_SUGGEST_MARKER to any glyph you like.
if [[ -z $SH_NERD_FONT ]]; then
  SH_NERD_FONT=0
  (( $+commands[fc-list] )) && fc-list : family 2>/dev/null | grep -qi 'nerd font' && SH_NERD_FONT=1
fi
if [[ -z $SH_SUGGEST_MARKER ]]; then
  if (( SH_NERD_FONT )); then
    SH_SUGGEST_MARKER=$'\uf061'  # nf-fa-arrow_right
  else
    SH_SUGGEST_MARKER='❯'
  fi
fi
# Styles use zle_highlight syntax: fg=, bg=, bold, underline.
: ${SH_SUGGEST_MARKER_STYLE:=fg=green,bold}  # same as the prompt's λ
: ${SH_SUGGEST_SELECTED_STYLE:=fg=default}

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
  SH_SUGGEST_TEXT=
  SH_SUGGEST_MARK_POS=-1
  if (( SH_SUGGEST_SEL >= 0 )); then
    local sel=${SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
    [[ $sel == "$BUFFER"* ]] && SH_SUGGEST_TEXT=${sel#"$BUFFER"}
  fi
  out=$SH_SUGGEST_TEXT
  for (( i = 1; i <= ${#SH_SUGGEST_MATCHES}; i++ )); do
    if (( i - 1 == SH_SUGGEST_SEL )); then
      # Zle prints POSTDISPLAY literally, so colour comes from
      # region_highlight in sh::suggest-highlight, using this position.
      SH_SUGGEST_MARK_POS=$(( ${#out} + 1 ))
      out+=$'\n'$SH_SUGGEST_MARKER' '$SH_SUGGEST_MATCHES[i]
    else
      out+=$'\n  '$SH_SUGGEST_MATCHES[i]
    fi
  done
  POSTDISPLAY=$out
}

# Typed text is bold; the dimmed suggestion after it comes from POSTDISPLAY.
# The selected row gets a coloured marker and normal (undimmed) text.
sh::suggest-highlight() {
  if [[ -n $BUFFER ]] && (( ${#SH_SUGGEST_MATCHES} )); then
    region_highlight=("0 ${#BUFFER} bold")
    # POSTDISPLAY positions follow straight on from the end of BUFFER.
    if (( SH_SUGGEST_MARK_POS >= 0 )); then
      local start=$(( ${#BUFFER} + SH_SUGGEST_MARK_POS ))
      local mlen=${#SH_SUGGEST_MARKER}
      local rlen=${#SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
      region_highlight+=(
        "$start $(( start + mlen )) $SH_SUGGEST_MARKER_STYLE"
        "$(( start + mlen + 1 )) $(( start + mlen + 1 + rlen )) $SH_SUGGEST_SELECTED_STYLE"
      )
    fi
  else
    region_highlight=()
  fi
}

sh::suggest-redraw() {
  (( SH_HIST_LOADED )) || sh::hist-load
  if [[ $BUFFER != $SH_SUGGEST_BUFFER ]]; then
    SH_SUGGEST_BUFFER=$BUFFER
    SH_SUGGEST_SEL=-1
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
  SH_SUGGEST_SEL=-1
  SH_SUGGEST_BUFFER=
}

# Right arrow at end of line accepts the selected entry, otherwise moves.
sh::suggest-accept() {
  if (( ${#SH_SUGGEST_MATCHES} && SH_SUGGEST_SEL >= 0 )) && [[ $CURSOR == $#BUFFER ]]; then
    BUFFER=${SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
    CURSOR=$#BUFFER
    SH_SUGGEST_BUFFER=$BUFFER
    SH_SUGGEST_MATCHES=()
    SH_SUGGEST_SEL=-1
    sh::suggest-render
  else
    zle key-right
  fi
}

# Enter runs the selected entry if there is one; otherwise it runs exactly
# what was typed.
sh::suggest-enter() {
  if (( SH_SUGGEST_SEL >= 0 && ${#SH_SUGGEST_MATCHES} )); then
    BUFFER=${SH_SUGGEST_MATCHES[SH_SUGGEST_SEL+1]}
    CURSOR=$#BUFFER
  fi
  zle accept-line
}

sh::suggest-down() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    # Past the last entry wraps back to no selection.
    (( SH_SUGGEST_SEL++ ))
    (( SH_SUGGEST_SEL < ${#SH_SUGGEST_MATCHES} )) || SH_SUGGEST_SEL=-1
    sh::suggest-render
  else
    zle down-line-or-history
  fi
}

# Page Up / Page Down jump to the first / last entry while the list is open.
sh::suggest-first() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    SH_SUGGEST_SEL=0
    sh::suggest-render
  fi
}

sh::suggest-last() {
  if (( ${#SH_SUGGEST_MATCHES} )); then
    SH_SUGGEST_SEL=$(( ${#SH_SUGGEST_MATCHES} - 1 ))
    sh::suggest-render
  fi
}

sh::suggest-up() {
  # Up from the first entry goes back to no selection; with nothing
  # selected it browses history as usual.
  if (( ${#SH_SUGGEST_MATCHES} && SH_SUGGEST_SEL >= 0 )); then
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

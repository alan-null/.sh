# add local bin to PATH
export PATH="$HOME/.local/bin:$PATH"

# Update the shell checkout and all pinned submodules in one command.
sh-update() { bash "$HOME/.sh/update.sh" "$@"; }

# Spotlight actions shipped with .sh (tmux popups get this from .tmux.conf).
[[ ":$SPOTLIGHT_EXTRA_ACTION_PATH:" == *":$HOME/.sh/actions:"* ]] ||
  export SPOTLIGHT_EXTRA_ACTION_PATH="$HOME/.sh/actions${SPOTLIGHT_EXTRA_ACTION_PATH:+:$SPOTLIGHT_EXTRA_ACTION_PATH}"

# KEYS
export KEY_ESC=$'^['

export KEY_LEFT=${terminfo[kcub1]:-$'^[[D'}
export KEY_RIGHT=${terminfo[kcuf1]:-$'^[[C'}
export KEY_HOME=${terminfo[khome]:-$'^[[H'}
export KEY_END=${terminfo[kend]:-$'^[[F'}
export KEY_BACKSPACE=$'^?'
export KEY_DELETE=${terminfo[kdch1]:-$'^[[3~'}

export KEY_CMD_A=$'^A'
export KEY_CMD_Z=$'^Z'
export KEY_CMD_Y=$'^Y'
export KEY_CMD_X=$'^X'
export KEY_CMD_LEFT=$'^[[1;5D'
export KEY_CMD_RIGHT=$'^[[1;5C'

export KEY_SHIFT_LEFT=${terminfo[kLFT]:-$'^[[1;2D'}
export KEY_SHIFT_RIGHT=${terminfo[kRIT]:-$'^[[1;2C'}
export KEY_SHIFT_UP=${terminfo[sup]:-$'^[[1;2A'}
export KEY_SHIFT_DOWN=${terminfo[sdown]:-$'^[[1;2B'}
export KEY_SHIFT_HOME=${terminfo[kHOM]:-$'^[[1;2H'}
export KEY_SHIFT_END=${terminfo[kEND]:-$'^[[1;2F'}

export KEY_SHIFT_CMD_LEFT=$'^[[1;6D'
export KEY_SHIFT_CMD_RIGHT=$'^[[1;6C'

export KEY_SHIFT_CMD_HOME=$'^[[1;6H'
export KEY_SHIFT_CMD_END=$'^[[1;6F'

# WIDGETS
# A block cursor sits on top of one character and inverts it, so a selection
# looks one character short (cursor inside it) or long (cursor just past it).
# Show a bar cursor between characters while selecting; restore the
# terminal's default cursor afterwards.
autoload -Uz add-zle-hook-widget
typeset -gi SH_BAR_CURSOR=0
widget::cursor-shape() {
  if ((REGION_ACTIVE && !SH_BAR_CURSOR)); then
    SH_BAR_CURSOR=1
    print -n '\e[6 q'
  elif ((!REGION_ACTIVE && SH_BAR_CURSOR)); then
    SH_BAR_CURSOR=0
    print -n '\e[0 q'
  fi
}
widget::cursor-reset() {
  ((REGION_ACTIVE = 0))
  widget::cursor-shape
}
add-zle-hook-widget line-pre-redraw widget::cursor-shape
add-zle-hook-widget line-init widget::cursor-reset
add-zle-hook-widget line-finish widget::cursor-reset

zle -N widget::select-all
widget::select-all() {
  zle beginning-of-line
  zle set-mark-command
  zle end-of-line
}

widget::select() {
  ((REGION_ACTIVE)) || zle set-mark-command
  local widget_name=$1
  shift
  zle $widget_name -- $@
}

widget::deselect() {
  ((REGION_ACTIVE = 0))
  local widget_name=$1
  shift
  zle $widget_name -- $@
}

widget::delete(){
  if ((REGION_ACTIVE)) then
     zle kill-region
  else
    local widget_name=$1
    shift
    zle $widget_name -- $@
  fi
}

# Copy text to the system clipboard with whatever tool is available.
widget::to-clipboard() {
  if [[ -n $WAYLAND_DISPLAY ]] && (( $+commands[wl-copy] )); then
    print -rn -- "$1" | wl-copy 2>/dev/null
  elif [[ -n $DISPLAY ]] && (( $+commands[xclip] )); then
    print -rn -- "$1" | xclip -selection clipboard 2>/dev/null
  elif (( $+commands[pbcopy] )); then
    print -rn -- "$1" | pbcopy
  fi
}

# Ctrl+X: cut the selection to the clipboard.
zle -N widget::cut
widget::cut() {
  ((REGION_ACTIVE)) || return
  zle kill-region
  widget::to-clipboard "$CUTBUFFER"
}

# Typing over a selection replaces it.
zle -N self-insert widget::self-insert
widget::self-insert() {
  ((REGION_ACTIVE)) && zle kill-region
  zle .self-insert
}

# BINDINGS
if [[ -x "$HOME/.sh/spotlight/bin/spotlight" ]]; then
  spotlight() {
    local selected
    zle -I
    selected=$("$HOME/.sh/spotlight/bin/spotlight" "${1:-}") || return
    LBUFFER+=$selected
    zle redisplay
  }
  zle -N spotlight
  spotlight-files() { spotlight --files; }
  zle -N spotlight-files
  bindkey '^@' spotlight
  bindkey '^P' spotlight-files
fi

bindkey               $KEY_CMD_Y              redo
bindkey               $KEY_CMD_Z              undo
bindkey               $KEY_CMD_A              widget::select-all

# Ctrl+X is a prefix for many emacs bindings; drop them so cut fires instantly.
for seq in ${(f)"$(bindkey -M main | awk '/^"\^X./ { print $1 }')"}; do
  bindkey -r -M main ${(Q)seq}
done
bindkey               $KEY_CMD_X              widget::cut

for key               seq                     mode            widget (
    esc               $KEY_ESC                deselect        vi-insert

    left              $KEY_LEFT               deselect        backward-char
    right             $KEY_RIGHT              deselect        forward-char

    ctrl-left         $KEY_CMD_LEFT           deselect        backward-word
    ctrl-right        $KEY_CMD_RIGHT          deselect        forward-word

    end               $KEY_END                deselect        end-of-line
    home              $KEY_HOME               deselect        beginning-of-line

    shift-left        $KEY_SHIFT_LEFT         select          backward-char
    shift-right       $KEY_SHIFT_RIGHT        select          forward-char
    shift-up          $KEY_SHIFT_UP           select          up-line-or-history
    shift-down        $KEY_SHIFT_DOWN         select          down-line-or-history

    shift-home        $KEY_SHIFT_HOME         select          beginning-of-line
    shift-end         $KEY_SHIFT_END          select          end-of-line

    ctrl-shift-left   $KEY_SHIFT_CMD_LEFT     select          backward-word
    ctrl-shift-right  $KEY_SHIFT_CMD_RIGHT    select          forward-word

    ctrl-shift-home   $KEY_SHIFT_CMD_HOME     select          beginning-of-line
    ctrl-shift-end    $KEY_SHIFT_CMD_END      select          end-of-line

    delete            $KEY_DELETE             delete          delete-char
    backspace         $KEY_BACKSPACE          delete          backward-delete-char
  )
{
  eval "key-$key() {
    widget::$mode $widget \$@
  }"
  zle -N key-$key
  bindkey $seq key-$key
}

# Inline history suggestions (set SH_AUTOSUGGEST=0 to disable).
[[ -f "$HOME/.sh/includes/autosuggest.zsh" ]] && source "$HOME/.sh/includes/autosuggest.zsh"

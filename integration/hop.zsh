[[ -o interactive ]] || return
autoload -Uz add-zsh-hook
_hop_preexec() {
	print -rn -- $'\e]133;C\a'
	_hop_running=1
	[[ $1 == ' '* ]] && _hop_running=2
}
_hop_precmd() {
	local rc=$? item
	if [[ -n $_hop_running ]]; then
		printf '\033]133;D;%d\a' "$rc"
		if [[ $HOP_TRAIL == 1 && $_hop_running == 1 && $HISTCMD -gt ${_hop_prev:-0} ]]; then
			item=$(builtin fc -ln -1 2>/dev/null)
			[[ -n $item && $item != *[[:cntrl:]]* && ${#item} -le 490 ]] && printf '\033]777;hop;%s\a' "$item"
		fi
	fi
	_hop_prev=$HISTCMD
	_hop_running=
	print -rn -- $'\e]133;A\a'
}
add-zsh-hook preexec _hop_preexec
add-zsh-hook precmd _hop_precmd

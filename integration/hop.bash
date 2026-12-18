# Source once in interactive Bash. Do not replace a user's DEBUG trap.
[[ $- == *i* && ! ${_hop_loaded-} ]] || return
_hop_loaded=1
_hop_prompt() {
	local rc=$? entry
	if [[ ${_hop_running-} ]]; then
		printf '\033]133;D;%s\a' "$rc"
		if [[ ${HOP_TRAIL-} == 1 && -o history ]]; then
			entry=$(HISTTIMEFORMAT= builtin history 1)
			if [[ $entry != "$_hop_last" && $entry =~ ^[[:space:]]*[0-9]+[[:space:]]+([^[:space:]].*)$ ]]; then
				entry=${BASH_REMATCH[1]}
				[[ $entry != *[[:cntrl:]]* && ${#entry} -le 490 ]] && printf '\033]777;hop;%s\a' "$entry"
			fi
		fi
	fi
	if [[ ${HOP_TRAIL-} == 1 && -o history ]]; then
		_hop_last=$(HISTTIMEFORMAT= builtin history 1)
	else
		unset _hop_last
	fi
	_hop_running=1
	printf '\033]133;A\a'
	return "$rc"
}
PROMPT_COMMAND=(_hop_prompt "${PROMPT_COMMAND[@]}")
PS0=$'\033]133;C\a'"${PS0-}"

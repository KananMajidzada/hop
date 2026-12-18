status is-interactive; or return
function __hop_start --on-event fish_preexec
    printf '\e]133;C\a'
end
function __hop_end --on-event fish_postexec
    set -l rc $status
    printf '\e]133;D;%d\a' $rc
    if test "$HOP_TRAIL" = 1; and not set -q fish_private_mode
        if not string match -rq '^[[:space:]]|[[:cntrl:]]' -- "$argv[1]"; and test (string length -- "$argv[1]") -le 490
            set -g __hop_pending "$argv[1]"
        end
    end
end
function __hop_prompt --on-event fish_prompt
    if set -q __hop_pending; and test "$HOP_TRAIL" = 1; and not set -q fish_private_mode; and test "$history[1]" = "$__hop_pending"
        printf '\e]777;hop;%s\a' "$history[1]"
    end
    set -e __hop_pending
    printf '\e]133;A\a'
end

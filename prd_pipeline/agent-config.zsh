# Keep one callable token per role for retries, diagnostics and supervisor routing.
# Parse only optional PI_* assignments followed by a wrapper name, never shell code.
typeset -gA _PRD_AGENT_SPECS _PRD_PROFILE_WRAPPERS _PRD_PROFILE_ENV

_prd_configure_agent() {
    local role=$1 spec=${(P)1} wrapper profile word key src
    local -a words settings
    # A child run-prd.sh (bugfix breakdown, delta re-exec, ...) inherits the
    # role variable as the PARENT's profile name, but not the profile function.
    # Recover the original spec, exported alongside it as _PRD_SPEC_<ROLE>.
    if [[ "$spec" == prd_agent_profile_* ]] && ! (( $+functions[$spec] )); then
        src="_PRD_SPEC_${(U)spec#prd_agent_profile_}"
        if [[ -n "${(P)src}" ]]; then
            spec=${(P)src}
            typeset -g "$role=$spec"
        else
            print -ru2 -- "[ERROR] Invalid $role: '$spec' is an internal agent profile of a parent run and its original setting was not passed on. Set $role explicitly."
            return 1
        fi
    fi
    # Keep the existing behavior for plain wrapper names (including optional roles).
    [[ -z "$spec" || "$spec" =~ '^[[:alnum:]_./+-]+$' ]] && return 0
    words=("${(@z)spec}")
    wrapper=${(Q)words[-1]}
    if [[ "$wrapper" =~ '^[[:alnum:]_][[:alnum:]_.+-]*$' && "$wrapper" != prd_agent_profile_* ]] &&
        (( $+functions[$wrapper] || $+commands[$wrapper] )); then
        for word in "${words[@]:0:${#words}-1}"; do
            word=${(Q)word}
            case "$word" in
                PI_PROVIDER=?*|PI_MODEL=?*|PI_THINKING=?*) settings+=("$word") ;;
                *) break ;;
            esac
        done
        if (( ${#settings} == ${#words} - 1 )); then
            profile="prd_agent_profile_${role:l}"
            _PRD_AGENT_SPECS[$role]=$spec
            _PRD_PROFILE_WRAPPERS[$profile]=$wrapper
            for word in "${settings[@]}"; do
                key=${word%%=*}
                _PRD_PROFILE_ENV[$profile:$key]=${word#*=}
            done
            functions[$profile]='_prd_run_profile "$0" "$@"'
            typeset -g "$role=$profile"
            typeset -gx "_PRD_SPEC_${role}=$spec"
            return 0
        fi
    fi
    print -ru2 -- "[ERROR] Invalid $role: expected optional PI_PROVIDER=..., PI_MODEL=..., PI_THINKING=... followed by one known wrapper name (e.g. PI_THINKING=high pioa)."
    return 1
}

_prd_run_profile() {
    local profile=$1 key value
    shift
    for key in PI_PROVIDER PI_MODEL PI_THINKING; do
        value=${_PRD_PROFILE_ENV[$profile:$key]}
        [[ -n "$value" ]] && local -x "$key=$value"
    done
    "${_PRD_PROFILE_WRAPPERS[$profile]}" "$@"
}

# Stage fallbacks (e.g. xhigh for initial breakdown) still apply to bare wrappers.
_prd_agent_thinking() {
    print -r -- "${_PRD_PROFILE_ENV[${1}:PI_THINKING]:-$2}"
}

# The built-in Claude Code wrappers (including when used through a profile).
_prd_agent_is_claude() {
    local wrapper=${_PRD_PROFILE_WRAPPERS[$1]:-$1}
    case "${wrapper:t}" in claude|ccf|cco|ccs|cch) return 0 ;; *) return 1 ;; esac
}

# Match _cc_agent in ~/.config/zsh/functions.zsh and prd-sv's resolver.
_prd_claude_session_path() {
    local hex project="${PWD//[^A-Za-z0-9]/-}"
    hex=$(print -rn -- "$PWD:$1" | md5sum) || return 1
    print -r -- "$HOME/.claude/projects/$project/${hex[1,8]}-${hex[9,12]}-4${hex[14,16]}-8${hex[18,20]}-${hex[21,32]}.jsonl"
}

# A fresh shell cannot inherit these functions. Give it the original specs.
_prd_restore_agent_specs() {
    local role
    for role in "${(@k)_PRD_AGENT_SPECS}"; do
        typeset -gx "$role=${_PRD_AGENT_SPECS[$role]}"
    done
}

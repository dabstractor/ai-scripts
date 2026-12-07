#!/usr/bin/env zsh
# Run with zsh -f; the test uses shell stubs, not live agents.
source "${0:A:h:h}/agent-config.zsh" || exit 1

assert_equal() {
    [[ "$1" == "$2" ]] || { print -ru2 -- "Expected ${(qq)2}, got ${(qq)1}"; exit 1; }
}

stub() {
    local prompt
    IFS= read -r prompt
    print -r -- "$PI_PROVIDER|$PI_MODEL|$PI_THINKING|$#|${(j:|:)@}|$prompt"
}

export PI_PROVIDER=outer PI_MODEL=default PI_THINKING=outer
export IMPL_AGENT='PI_PROVIDER=codex-2 PI_THINKING=low stub'
export BREAKDOWN_AGENT='PI_PROVIDER=codex-2 PI_MODEL="model name" PI_THINKING=high stub'
VALIDATION_AGENT=stub
for role in IMPL_AGENT BREAKDOWN_AGENT VALIDATION_AGENT; do
    _prd_configure_agent "$role" || exit 1
done

assert_equal "$VALIDATION_AGENT" stub
assert_equal "$(_prd_agent_thinking "$VALIDATION_AGENT" xhigh)" xhigh
assert_equal "$(_prd_agent_thinking "$BREAKDOWN_AGENT" xhigh)" high
assert_equal "$("$IMPL_AGENT" --session-id 'a session' '' <<<'prompt text')" \
    'codex-2|default|low|3|--session-id|a session||prompt text'
assert_equal "$("$BREAKDOWN_AGENT" --thinking high <<<'another prompt')" \
    'codex-2|model name|high|2|--thinking|high|another prompt'
"$IMPL_AGENT" <<<'no leak' >/dev/null
assert_equal "$PI_PROVIDER/$PI_MODEL/$PI_THINKING" outer/default/outer

for spec in 'PI_THINKING=high which stub' 'PI_THINKING=high ; stub' \
    'PI_UNKNOWN=x stub' 'PI_MODEL=x nonexistent_wrapper' 'stub --thinking high'; do
    BAD_AGENT=$spec
    if _prd_configure_agent BAD_AGENT 2>/dev/null; then
        print -ru2 -- "Unexpectedly accepted ${(qq)spec}"
        exit 1
    fi
done

LITERAL_AGENT='PI_MODEL="$(print unexpected)" stub'
_prd_configure_agent LITERAL_AGENT || exit 1
assert_equal "$("$LITERAL_AGENT" <<<'literal')" 'outer|$(print unexpected)|outer|0||literal'

assert_equal "$(_prd_restore_agent_specs; zsh -fc 'print -r -- "$BREAKDOWN_AGENT"')" \
    'PI_PROVIDER=codex-2 PI_MODEL="model name" PI_THINKING=high stub'
# A child run-prd.sh (bugfix breakdown, delta re-exec) inherits the role
# variable as the parent's profile name, without the profile function. It must
# recover the original spec, not fail with "command not found".
export BREAKDOWN_AGENT
child=$(zsh -fc '
    source "$1/agent-config.zsh" || exit 1
    stub() { local prompt; IFS= read -r prompt; print -r -- "$PI_PROVIDER|$PI_THINKING|$prompt"; }
    _prd_configure_agent BREAKDOWN_AGENT || exit 1
    "$BREAKDOWN_AGENT" <<<"child prompt"' zsh "${0:A:h:h}" 2>&1)
assert_equal "$child" 'codex-2|high|child prompt'
child=$(env -u _PRD_SPEC_BREAKDOWN_AGENT zsh -fc '
    source "$1/agent-config.zsh" || exit 1
    _prd_configure_agent BREAKDOWN_AGENT' zsh "${0:A:h:h}" 2>&1)
[[ "$child" == *"internal agent profile of a parent run"* ]] || { print -ru2 -- "Expected a clear error for an orphaned profile, got ${(qq)child}"; exit 1; }

print -r -- 'agent-config: all tests passed'

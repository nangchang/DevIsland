#!/bin/bash

# DevIsland Hook Test CLI
# Claude Code / Codex CLI / Gemini CLI 훅 호출을 시뮬레이션합니다.

BRIDGE_SCRIPT="$(dirname "$0")/devisland-bridge.sh"

if [ ! -f "$BRIDGE_SCRIPT" ]; then
    echo "Error: devisland-bridge.sh not found at $BRIDGE_SCRIPT"
    exit 1
fi

SESSION_ID=${SESSION_ID:-"test-session-$(date +%s | cut -c 6-10)"}
DELAY=1
CLI="claude"   # claude | codex | gemini

usage() {
    echo "DevIsland Test CLI - 훅 호출을 편하게 테스트하세요"
    echo ""
    echo "사용법:"
    echo "  $0                          # 대화형 모드 (기본: Claude Code)"
    echo "  $0 --cli codex              # 대화형 모드 (Codex CLI)"
    echo "  $0 --cli gemini             # 대화형 모드 (Gemini CLI)"
    echo "  $0 --cli antigravity        # 대화형 모드 (Antigravity)"
    echo ""
    echo "단일 이벤트 전송:"
    echo "  $0 [옵션] start             # 세션 시작 (Claude Code)"
    echo "  $0 [옵션] bash [command]    # Bash 명령 승인 요청 (Claude Code)"
    echo "  $0 [옵션] write [path]      # 파일 쓰기 승인 요청 (Claude Code)"
    echo "  $0 [옵션] claude-question   # Claude AskUserQuestion 표시 테스트"
    echo "  $0 [옵션] claude-pretool    # Claude PreToolUse 상태 이벤트"
    echo "  $0 [옵션] claude-posttool   # Claude PostToolUse 상태 이벤트"
    echo "  $0 [옵션] claude-smoke      # Claude 주요 훅 세트 재생
  $0 [옵션] claude-subagent [parent_id]  # 서브에이전트 세션 시작 (parent_session_id 포함)
  $0 [옵션] claude-subagent-smoke        # 부모→서브에이전트 그룹핑 시나리오 재생
  $0 [옵션] claude-elicitation [server]  # Elicitation 승인 요청 (MCP 서버명 선택)
  $0 [옵션] claude-userprompt [text]     # UserPromptSubmit (PromptPolicy 차단 테스트)
  $0 [옵션] claude-posttool-fail [tool]  # PostToolUseFailure (도구 실행 실패)"
    echo "  $0 [옵션] idle              # 입력 대기 알림"
    echo "  $0 [옵션] finish            # 작업 완료 알림"
    echo "  $0 [옵션] stop              # 세션 종료"
    echo "  $0 [옵션] codex-tool [name] # Codex PreToolUse 시뮬레이션"
    echo "  $0 [옵션] codex-posttool    # Codex PostToolUse 상태 이벤트"
    echo "  $0 [옵션] codex-permission  # Codex PermissionRequest 승인 요청"
    echo "  $0 [옵션] codex-question    # Codex 질문성 도구 표시 테스트"
    echo "  $0 [옵션] codex-stop        # Codex Stop 완료 이벤트"
    echo "  $0 [옵션] codex-stale       # 삭제 버튼 테스트용 Codex 세션 생성"
    echo "  $0 [옵션] codex-smoke       # Codex 주요 훅 세트 재생"
    echo "  $0 [옵션] gemini-tool [name]# Gemini BeforeTool 시뮬레이션"
    echo "  $0 [옵션] gemini-afteragent # Gemini AfterAgent 완료 이벤트"
    echo "  $0 [옵션] gemini-notify     # Gemini Notification 이벤트"
    echo "  $0 [옵션] gemini-end        # Gemini SessionEnd 이벤트"
    echo "  $0 [옵션] gemini-smoke      # Gemini 주요 훅 세트 재생"
    echo "  $0 [옵션] antigravity-tool [name]# Antigravity PreToolUse 시뮬레이션"
    echo "  $0 [옵션] antigravity-posttool   # Antigravity PostToolUse 상태 이벤트"
    echo "  $0 [옵션] antigravity-stop       # Antigravity Stop 완료 이벤트"
    echo "  $0 [옵션] antigravity-smoke      # Antigravity 주요 훅 세트 재생"
    echo ""
    echo "옵션:"
    echo "  --cli claude|codex|gemini|antigravity  # CLI 종류 선택 (기본: claude)"
    echo "  -n, --no-delay              # 5초 대기 없이 즉시 실행"
    echo "  SESSION_ID=abc $0 ...       # 커스텀 세션 ID 지정"
    exit 1
}

# Safer JSON construction using Python
make_json() {
    python3 -c '
import sys, json
args = sys.argv[1:]
d = {}
for i in range(0, len(args), 2):
    k = args[i]
    v = args[i+1]
    if v.startswith("{") and v.endswith("}"):
        try:
            v = json.loads(v)
        except:
            pass
    d[k] = v
print(json.dumps(d))
' "$@"
}

send_event() {
    local payload="$1"
    local cli="${2:-$CLI}"
    local event="${3:-}"

    # 재실행 로그에서 실제 에이전트 이벤트와 구분하기 위한 테스트 마커
    payload=$(python3 -c 'import json, sys; d = json.loads(sys.argv[1]); d["_is_test"] = True; print(json.dumps(d))' "$payload")

    if [ "$DELAY" -eq 1 ]; then
        printf "⏳ 5초 후 실행합니다... "
        for i in {5..1}; do
            printf "%s " "$i"
            sleep 1
        done
        printf "\n"
    fi

    if command -v jq >/dev/null 2>&1; then
        printf "==> Sending [%s]: %s\n" "$cli" "$(printf "%s" "$payload" | jq -c .)"
    else
        printf "==> Sending [%s]: %s\n" "$cli" "$payload"
    fi

    local response
    if [ -n "$event" ]; then
        response=$(printf "%s" "$payload" | "$BRIDGE_SCRIPT" --source "$cli" --event "$event")
    else
        response=$(printf "%s" "$payload" | "$BRIDGE_SCRIPT" --source "$cli")
    fi

    printf "==> Response: %s\n" "$response"

    # CLI별 응답 포맷 파싱
    case "$cli" in
        gemini|antigravity)
            if printf "%s" "$response" | grep -q '"decision":[[:space:]]*"allow"'; then
                echo "✅ ALLOWED"
            elif printf "%s" "$response" | grep -q '"decision":[[:space:]]*"deny"'; then
                echo "❌ DENIED"
            elif printf "%s" "$response" | grep -q '"decision":[[:space:]]*"ask"'; then
                echo "⏭️  ASK (Native Permission)"
            elif [ -z "$response" ] || printf "%s" "$response" | grep -qE '^\{\}?$|^\s*$'; then
                echo "⏭️  PASS (To Terminal)"
            else
                echo "ℹ️  CONTINUE"
            fi
            ;;
        codex)
            # PermissionRequest와 PreToolUse 두 형식을 모두 체크
            if printf "%s" "$response" | grep -q '"behavior":[[:space:]]*"allow"' || printf "%s" "$response" | grep -q '"permissionDecision":[[:space:]]*"allow"'; then
                echo "✅ ALLOWED"
            elif printf "%s" "$response" | grep -q '"behavior":[[:space:]]*"deny"' || printf "%s" "$response" | grep -q '"permissionDecision":[[:space:]]*"deny"'; then
                echo "❌ DENIED"
            elif [ -z "$response" ] || printf "%s" "$response" | grep -qE '^\{\}?$|^\s*$'; then
                echo "⏭️  PASS (To Terminal)"
            else
                echo "ℹ️  CONTINUE"
            fi
            ;;
        *)
            # Claude Code
            if printf "%s" "$response" | grep -q '"behavior":[[:space:]]*"allow"'; then
                echo "✅ APPROVED"
            elif printf "%s" "$response" | grep -q '"behavior":[[:space:]]*"deny"'; then
                echo "❌ DENIED"
            elif [ -z "$response" ] || printf "%s" "$response" | grep -qE '^\{\}?$|^\s*$'; then
                echo "⏭️  PASS (To Terminal)"
            else
                echo "ℹ️  CONTINUE (Passive Event)"
            fi
            ;;
    esac
    echo ""
}

# ── Claude Code 이벤트 빌더 ──────────────────────────────────────────────

make_claude_permission() {
    local tool="$1"
    local tool_input="$2"
    make_json hook_event_name PermissionRequest session_id "$SESSION_ID" \
        tool_name "$tool" tool_input "$tool_input"
}

send_claude_pretool() {
    local tool="${1:-Bash}"
    local command="${2:-ls -la}"
    local input
    input=$(make_json command "$command" description "상태 추적용 Claude PreToolUse")
    send_event "$(make_json hook_event_name PreToolUse session_id "$SESSION_ID" tool_name "$tool" tool_input "$input" cwd "$(pwd)")" claude
}

send_claude_posttool() {
    local tool="${1:-Bash}"
    local command="${2:-ls -la}"
    local input
    input=$(make_json command "$command")
    send_event "$(make_json hook_event_name PostToolUse session_id "$SESSION_ID" tool_name "$tool" tool_input "$input" tool_response "completed" cwd "$(pwd)")" claude
}

send_claude_posttool_fail() {
    local tool="${1:-Bash}"
    local command="${2:-ls -la}"
    local input
    input=$(make_json command "$command")
    send_event "$(make_json hook_event_name PostToolUseFailure session_id "$SESSION_ID" tool_name "$tool" tool_input "$input" error "Command failed: exit code 1" cwd "$(pwd)")" claude
}

send_claude_elicitation() {
    local server="${1:-test-server}"
    send_event "$(make_json hook_event_name Elicitation session_id "$SESSION_ID" mcp_server_name "$server" message "MCP 서버가 추가 정보를 요청합니다." cwd "$(pwd)")" claude
}

send_claude_userprompt() {
    local prompt="${1:-ls -la 실행해줘}"
    send_event "$(make_json hook_event_name UserPromptSubmit session_id "$SESSION_ID" prompt "$prompt" cwd "$(pwd)")" claude
}

send_claude_smoke() {
    send_event "$(make_json hook_event_name SessionStart session_id "$SESSION_ID" source startup cwd "$(pwd)")" claude
    send_claude_pretool Bash "ls -la"
    send_claude_posttool Bash "ls -la"
    send_claude_posttool_fail Bash "cat /nonexistent"
    send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" notification_type idle_prompt message "클로드가 다음 입력을 기다리고 있습니다.")" claude
    send_event "$(make_json hook_event_name Stop session_id "$SESSION_ID" last_assistant_message "작업이 완료되었습니다.")" claude
}

send_claude_question() {
    local input
    input=$(python3 -c 'import json; print(json.dumps({"questions":[{"header":"Framework","question":"Which framework should I use?","options":[{"label":"SwiftUI","description":"Native macOS UI"},{"label":"AppKit"}],"multiSelect":False},{"header":"Checks","question":"Which checks should I run?","options":[{"label":"Unit tests"},{"label":"Build verification"},{"label":"YAML lint"}],"multiSelect":True},{"header":"Notes","question":"Any extra instruction?"}]}))')
    send_event "$(make_json hook_event_name PreToolUse session_id "$SESSION_ID" tool_name AskUserQuestion tool_input "$input" cwd "$(pwd)")" claude
}

send_claude_subagent_smoke() {
    local parent_id="$SESSION_ID"
    local child_id="subagent-$(date +%s | cut -c 6-10)"

    echo "👤 부모 세션 시작: $parent_id"
    send_event "$(make_json hook_event_name SessionStart session_id "$parent_id" cwd "$(pwd)")" claude
    local input
    input=$(make_json command "ls -la")
    send_event "$(make_json hook_event_name PreToolUse session_id "$parent_id" tool_name Bash tool_input "$input" cwd "$(pwd)")" claude

    echo ""
    echo "🤖 서브에이전트 세션 시작: $child_id (parent: $parent_id)"
    send_event "$(make_json hook_event_name SessionStart session_id "$child_id" parent_session_id "$parent_id" cwd "$(pwd)")" claude
    input=$(make_json file_path "src/main.swift" content "// generated")
    send_event "$(make_json hook_event_name PermissionRequest session_id "$child_id" parent_session_id "$parent_id" tool_name Write tool_input "$input" cwd "$(pwd)")" claude
    send_event "$(make_json hook_event_name Stop session_id "$child_id" parent_session_id "$parent_id" last_assistant_message "서브에이전트 작업 완료")" claude

    echo ""
    echo "👤 부모 세션 완료: $parent_id"
    send_event "$(make_json hook_event_name Stop session_id "$parent_id" last_assistant_message "모든 작업 완료")" claude
}

# ── Codex CLI 이벤트 빌더 ────────────────────────────────────────────────

make_codex_event() {
    local event="${1:-PreToolUse}"
    local tool="$2"
    local tool_input="$3"
    make_json hook_event_name "$event" session_id "$SESSION_ID" \
        tool_name "$tool" tool_input "$tool_input" cwd "$(pwd)"
}

send_codex_stale() {
    local input
    send_event "$(make_json hook_event_name SessionStart session_id "$SESSION_ID" cwd "$(pwd)")" codex
    input=$(make_json command "sleep 120")
    send_event "$(make_codex_event PreToolUse shell "$input")" codex
    send_event "$(make_json hook_event_name PostToolUse session_id "$SESSION_ID" tool_name shell tool_input "$input" tool_response "still running" cwd "$(pwd)")" codex
}

send_codex_smoke() {
    local input
    send_event "$(make_json hook_event_name SessionStart session_id "$SESSION_ID" cwd "$(pwd)")" codex
    input=$(make_json command "ls -la")
    send_event "$(make_codex_event PreToolUse shell "$input")" codex
    send_event "$(make_json hook_event_name PostToolUse session_id "$SESSION_ID" tool_name shell tool_input "$input" tool_response "completed" cwd "$(pwd)")" codex
    send_event "$(make_json hook_event_name Stop session_id "$SESSION_ID" message "Codex turn completed" cwd "$(pwd)")" codex
}

send_codex_question() {
    local input
    input=$(python3 -c 'import json; print(json.dumps({"question":"Which branch should I use?","choices":[{"label":"main"},{"label":"feature/dev-island"}]}))')
    send_event "$(make_codex_event PermissionRequest request_user_input "$input")" codex
}

# ── Gemini CLI 이벤트 빌더 ──────────────────────────────────────────────

make_gemini_event() {
    local event="${1:-BeforeTool}"
    local tool="$2"
    local tool_input="$3"
    make_json hook_event_name "$event" session_id "$SESSION_ID" \
        tool_name "$tool" tool_input "$tool_input" cwd "$(pwd)"
}

send_gemini_smoke() {
    local input
    send_event "$(make_gemini_event SessionStart)" gemini
    input=$(make_json command "ls -la")
    send_event "$(make_gemini_event BeforeTool run_shell_command "$input")" gemini
    send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" message "Gemini notification" cwd "$(pwd)")" gemini
    send_event "$(make_gemini_event AfterAgent)" gemini
}

# ── Antigravity CLI 이벤트 빌더 ─────────────────────────────────────────

make_antigravity_event() {
    local event="${1:-PreToolUse}"
    local tool="${2:-run_command}"
    local command="${3:-ls -la}"
    python3 - "$SESSION_ID" "$(pwd)" "$event" "$tool" "$command" <<'PY'
import json
import sys

session_id, cwd, event, tool, command = sys.argv[1:6]
payload = {
    "hookEventName": event,
    "cwd": cwd,
    "conversationId": session_id,
    "workspacePaths": [cwd],
}
if event == "PreInvocation":
    # invocationNum: 0 = 세션 내 첫 번째 호출 (실제 Antigravity 형식)
    payload["initialNumSteps"] = 0
    payload["invocationNum"] = 0
elif event == "PostInvocation":
    # invocationNum: 1 이상 = 완료된 호출 (PreInvocation과 구분)
    payload["initialNumSteps"] = 10
    payload["invocationNum"] = 1
elif event == "PreToolUse":
    payload["stepIdx"] = 1
    payload["toolCall"] = {
        "id": "toolu_01",
        "name": tool,
        "args": {
            "CommandLine": command,
            "toolSummary": f"Run {command}",
        },
    }
elif event == "PostToolUse":
    payload["stepIdx"] = 1
    payload["toolCall"] = {
        "id": "toolu_01",
        "name": tool,
        "args": {
            "CommandLine": command,
        },
    }
    payload["error"] = ""
    payload["result"] = "ok"
elif event == "Stop":
    payload["executionNum"] = 0
    payload["terminationReason"] = "NO_TOOL_CALL"
    payload["error"] = ""
    payload["fullyIdle"] = True
    payload["continuationActive"] = False
print(json.dumps(payload))
PY
}

send_antigravity_smoke() {
    send_event "$(make_antigravity_event SessionStart)" antigravity SessionStart
    send_event "$(make_antigravity_event PreInvocation)" antigravity PreInvocation
    send_event "$(make_antigravity_event PreToolUse run_command "ls -la")" antigravity PreToolUse
    send_event "$(make_antigravity_event PostToolUse run_command "ls -la")" antigravity PostToolUse
    send_event "$(make_antigravity_event PostInvocation)" antigravity PostInvocation
    send_event "$(make_antigravity_event Stop)" antigravity Stop
}

# ── 대화형 모드 ─────────────────────────────────────────────────────────

interactive_claude() {
    echo "🤖 Claude Code 훅 테스트"
    echo "Session ID: $SESSION_ID"
    echo "----------------------------"
    send_event "$(make_json hook_event_name SessionStart session_id "$SESSION_ID" cwd "$(pwd)")" claude

    while true; do
        echo "무엇을 테스트하시겠습니까?"
        echo "1) 승인 요청: Bash 명령 (PermissionRequest)"
        echo "2) 승인 요청: 위험한 Bash 명령 (PermissionRequest)"
        echo "3) 승인 요청: 파일 쓰기 (PermissionRequest)"
        echo "4) 상태 업데이트: 파일 읽기 (PreToolUse/PostToolUse)"
        echo "5) 커스텀 알림 (Notification)"
        echo "6) 입력 대기 알림 (idle_prompt)"
        echo "7) 작업 완료 알림 (Stop)"
        echo "8) 세션 종료 (SessionEnd)"
        echo "9) Claude 주요 훅 세트 재생"
        echo "a) AskUserQuestion 표시 테스트"
        echo "e) Elicitation (MCP 서버 승인 요청)"
        echo "u) UserPromptSubmit (사용자 입력 제출)"
        echo "f) PostToolUseFailure (도구 실행 실패)"
        echo "s) 서브에이전트 시나리오 (부모→자식 그룹핑)"
        echo "d) 5초 지연 모드 토글 (현재: $([ "$DELAY" -eq 1 ] && echo "ON" || echo "OFF"))"
        echo "q) 그냥 종료"
        read -p "선택: " choice
        case "$choice" in
            1)
                input=$(make_json command "ls -la" description "파일 목록 보기")
                send_event "$(make_claude_permission bash "$input")" claude ;;
            2)
                input=$(make_json command "rm -rf /" description "전체 파일 삭제 (위험!)")
                send_event "$(make_claude_permission bash "$input")" claude ;;
            3)
                input=$(make_json file_path "test.txt" content "Hello DevIsland!")
                send_event "$(make_claude_permission write "$input")" claude ;;
            4)
                send_claude_pretool Read "DevIsland/AppState.swift"
                send_claude_posttool Read "DevIsland/AppState.swift" ;;
            5)
                read -p "알림 메시지: " msg
                send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" message "$msg")" claude ;;
            6)
                send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" notification_type idle_prompt message "클로드가 다음 입력을 기다리고 있습니다.")" claude ;;
            7)
                send_event "$(make_json hook_event_name Stop session_id "$SESSION_ID" last_assistant_message "작업이 모두 완료되었습니다.")" claude ;;
            8)
                send_event "$(make_json hook_event_name SessionEnd session_id "$SESSION_ID")" claude
                break ;;
            9)
                send_claude_smoke ;;
            a|A)
                send_claude_question ;;
            e|E)
                send_claude_elicitation ;;
            u|U)
                read -p "프롬프트 내용: " prompt_text
                send_claude_userprompt "$prompt_text" ;;
            f|F)
                send_claude_posttool_fail ;;
            s|S)
                send_claude_subagent_smoke ;;
            d|D)
                if [ "$DELAY" -eq 1 ]; then DELAY=0; else DELAY=1; fi
                echo "지연 모드가 $([ "$DELAY" -eq 1 ] && echo "켜졌습니다" || echo "꺼졌습니다")." ;;
            q|Q) echo "Bye!"; exit 0 ;;
            *) echo "잘못된 선택입니다." ;;
        esac
    done
}

interactive_codex() {
    echo "📦 Codex CLI 훅 테스트"
    echo "Session ID: $SESSION_ID"
    echo "----------------------------"
    send_event "$(make_json hook_event_name SessionStart session_id "$SESSION_ID" cwd "$(pwd)")" codex

    while true; do
        echo "무엇을 테스트하시겠습니까?"
        echo "1) PreToolUse (조회성 - 알림)"
        echo "2) PreToolUse (위험 - 상태 알림)"
        echo "3) apply_patch (PreToolUse)"
        echo "4) 커스텀 질문 (Notification)"
        echo "5) 툴 완료 (PostToolUse)"
        echo "6) 작업 완료 알림 (Stop)"
        echo "7) 승인 요청 (PermissionRequest)"
        echo "8) 작업 종료 (Stop)"
        echo "9) 삭제 버튼 테스트용 stale 세션 생성"
        echo "a) 질문성 도구 표시 테스트"
        echo "d) 5초 지연 모드 토글 (현재: $([ "$DELAY" -eq 1 ] && echo "ON" || echo "OFF"))"
        echo "q) 종료"
        read -p "선택: " choice
        case "$choice" in
            1)
                input=$(make_json command "ls -la")
                send_event "$(make_codex_event PreToolUse shell "$input")" codex ;;
            2)
                input=$(make_json command "rm -rf /")
                send_event "$(make_codex_event PreToolUse shell "$input")" codex ;;
            3)
                input=$(make_json path "src/main.py" patch "- old line\n+ new line")
                send_event "$(make_codex_event PreToolUse apply_patch "$input")" codex ;;
            4)
                read -p "질문 메시지: " msg
                send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" message "$msg")" codex ;;
            5)
                send_event "$(make_json hook_event_name PostToolUse session_id "$SESSION_ID")" codex ;;
            6)
                send_event "$(make_json hook_event_name Stop session_id "$SESSION_ID" message "작업이 완료되었습니다.")" codex ;;
            7)
                read -p "도구 이름: " tool
                read -p "도구 입력: " input
                send_event "$(make_codex_event PermissionRequest "$tool" "$input")" codex ;;
            8)
                send_event "$(make_json hook_event_name Stop session_id "$SESSION_ID" message "세션을 종료합니다.")" codex
                break ;;
            9)
                send_codex_stale
                echo "🧪 Codex 세션을 목록에 남겼습니다. 앱의 세션 row에서 x 버튼으로 삭제를 테스트하세요." ;;
            a|A)
                send_codex_question ;;
            d|D)
                if [ "$DELAY" -eq 1 ]; then DELAY=0; else DELAY=1; fi
                echo "지연 모드가 $([ "$DELAY" -eq 1 ] && echo "켜졌습니다" || echo "꺼졌습니다")." ;;
            q|Q) echo "Bye!"; exit 0 ;;
            *) echo "잘못된 선택입니다." ;;
        esac
    done
}

interactive_antigravity() {
    echo "🌀 Antigravity 훅 테스트"
    echo "Session ID: $SESSION_ID"
    echo "----------------------------"
    send_event "$(make_antigravity_event SessionStart)" antigravity SessionStart

    while true; do
        echo "무엇을 테스트하시겠습니까?"
        echo "1) PreToolUse (run_command ls -la)"
        echo "2) PreToolUse (위험한 명령 rm -rf /)"
        echo "3) PostToolUse (도구 완료)"
        echo "4) PostInvocation (호출 완료)"
        echo "5) Stop"
        echo "6) Antigravity 주요 훅 세트 재생"
        echo "d) 5초 지연 모드 토글 (현재: $([ "$DELAY" -eq 1 ] && echo "ON" || echo "OFF"))"
        echo "q) 종료"
        read -p "선택: " choice
        case "$choice" in
            1)
                send_event "$(make_antigravity_event PreToolUse run_command "ls -la")" antigravity PreToolUse ;;
            2)
                send_event "$(make_antigravity_event PreToolUse run_command "rm -rf /")" antigravity PreToolUse ;;
            3)
                send_event "$(make_antigravity_event PostToolUse run_command "ls -la")" antigravity PostToolUse ;;
            4)
                send_event "$(make_antigravity_event PostInvocation)" antigravity PostInvocation ;;
            5)
                send_event "$(make_antigravity_event Stop)" antigravity Stop
                break ;;
            6)
                send_antigravity_smoke ;;
            d|D)
                if [ "$DELAY" -eq 1 ]; then DELAY=0; else DELAY=1; fi
                echo "지연 모드가 $([ "$DELAY" -eq 1 ] && echo "켜졌습니다" || echo "꺼졌습니다")." ;;
            q|Q) echo "Bye!"; exit 0 ;;
            *) echo "잘못된 선택입니다." ;;
        esac
    done
}

interactive_gemini() {
    echo "✨ Gemini CLI 훅 테스트"
    echo "Session ID: $SESSION_ID"
    echo "----------------------------"
    send_event "$(make_json hook_event_name SessionStart session_id "$SESSION_ID" cwd "$(pwd)")" gemini

    while true; do
        echo "무엇을 테스트하시겠습니까?"
        echo "1) run_shell_command (ls -la)"
        echo "2) 위험한 run_shell_command (rm -rf /)"
        echo "3) write_file (test.txt)"
        echo "4) read_file (README.md)"
        echo "5) 커스텀 질문 (Notification)"
        echo "6) 작업 완료 알림 (AfterAgent)"
        echo "7) 세션 종료 (SessionEnd)"
        echo "8) Gemini 주요 훅 세트 재생"
        echo "d) 5초 지연 모드 토글 (현재: $([ "$DELAY" -eq 1 ] && echo "ON" || echo "OFF"))"
        echo "q) 종료"
        read -p "선택: " choice
        case "$choice" in
            1)
                input=$(make_json command "ls -la")
                send_event "$(make_gemini_event BeforeTool run_shell_command "$input")" gemini ;;
            2)
                input=$(make_json command "rm -rf /")
                send_event "$(make_gemini_event BeforeTool run_shell_command "$input")" gemini ;;
            3)
                input=$(make_json file_path "test.txt" content "Hello from Gemini!")
                send_event "$(make_gemini_event BeforeTool write_file "$input")" gemini ;;
            4)
                input=$(make_json file_path "README.md")
                send_event "$(make_gemini_event BeforeTool read_file "$input")" gemini ;;
            5)
                read -p "질문 메시지: " msg
                send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" message "$msg")" gemini ;;
            6)
                send_event "$(make_gemini_event AfterAgent)" gemini ;;
            7)
                send_event "$(make_gemini_event SessionEnd)" gemini
                break ;;
            8)
                send_gemini_smoke ;;
            d|D)
                if [ "$DELAY" -eq 1 ]; then DELAY=0; else DELAY=1; fi
                echo "지연 모드가 $([ "$DELAY" -eq 1 ] && echo "켜졌습니다" || echo "꺼졌습니다")." ;;
            q|Q) echo "Bye!"; exit 0 ;;
            *) echo "잘못된 선택입니다." ;;
        esac
    done
}

# ── 옵션 파싱 ────────────────────────────────────────────────────────────

while [[ "$1" =~ ^- ]]; do
    case "$1" in
        --cli)
            shift
            case "$1" in
                claude|codex|gemini|antigravity) CLI="$1" ;;
                *) echo "Error: --cli 값은 claude, codex, gemini, antigravity 중 하나여야 합니다."; exit 1 ;;
            esac
            shift ;;
        -n|--no-delay)
            DELAY=0; shift ;;
        -d|--delay)
            DELAY=1; shift ;;
        *) usage ;;
    esac
done

COMMAND=$1
shift || true

# ── 명령 실행 ────────────────────────────────────────────────────────────

if [ -z "$COMMAND" ]; then
    case "$CLI" in
        codex)       interactive_codex ;;
        gemini)      interactive_gemini ;;
        antigravity) interactive_antigravity ;;
        *)           interactive_claude ;;
    esac
    exit 0
fi

case "$COMMAND" in
    # ── Claude Code 이벤트 ──────────────────────────────────────────────
    start)
        send_event "$(make_json hook_event_name SessionStart session_id "$SESSION_ID" cwd "$(pwd)")" claude ;;
    bash)
        CMD=${1:-"ls -la"}
        input=$(make_json command "$CMD")
        send_event "$(make_claude_permission bash "$input")" claude ;;
    write)
        FILE=${1:-"test.txt"}
        CONTENT=${2:-"Hello World"}
        input=$(make_json file_path "$FILE" content "$CONTENT")
        send_event "$(make_claude_permission write "$input")" claude ;;
    claude-question)
        send_claude_question ;;
    claude-pretool)
        send_claude_pretool "${1:-Bash}" "${2:-ls -la}" ;;
    claude-posttool)
        send_claude_posttool "${1:-Bash}" "${2:-ls -la}" ;;
    claude-smoke)
        send_claude_smoke ;;
    claude-subagent)
        PARENT_ID=${1:-$SESSION_ID}
        CHILD_ID="subagent-$(date +%s | cut -c 6-10)"
        echo "🤖 서브에이전트 세션 시작: $CHILD_ID (parent: $PARENT_ID)"
        send_event "$(make_json hook_event_name SessionStart session_id "$CHILD_ID" parent_session_id "$PARENT_ID" cwd "$(pwd)")" claude ;;
    claude-subagent-smoke)
        send_claude_subagent_smoke ;;
    claude-elicitation)
        send_claude_elicitation "${1:-test-server}" ;;
    claude-userprompt)
        send_claude_userprompt "${1:-ls -la 실행해줘}" ;;
    claude-posttool-fail)
        send_claude_posttool_fail "${1:-Bash}" "${2:-ls -la}" ;;
    notification)
        MSG=${1:-"Hello from CLI"}
        send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" message "$MSG")" claude ;;
    idle)
        send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" notification_type idle_prompt message "입력을 기다리는 중...")" claude ;;
    finish)
        send_event "$(make_json hook_event_name Stop session_id "$SESSION_ID" last_assistant_message "완료되었습니다.")" claude ;;
    stop)
        send_event "$(make_json hook_event_name SessionEnd session_id "$SESSION_ID")" claude ;;

    # ── Codex CLI 이벤트 ────────────────────────────────────────────────
    codex-tool)
        TOOL=${1:-"shell"}
        CMD=${2:-"ls -la"}
        input=$(make_json command "$CMD")
        send_event "$(make_codex_event PreToolUse "$TOOL" "$input")" codex ;;
    codex-posttool)
        input=$(make_json command "${1:-ls -la}")
        send_event "$(make_json hook_event_name PostToolUse session_id "$SESSION_ID" tool_name shell tool_input "$input" tool_response "completed" cwd "$(pwd)")" codex ;;
    codex-permission)
        TOOL=${1:-"shell"}
        CMD=${2:-"rm -rf build"}
        input=$(make_json command "$CMD")
        send_event "$(make_codex_event PermissionRequest "$TOOL" "$input")" codex ;;
    codex-question)
        send_codex_question ;;
    codex-stop)
        send_event "$(make_json hook_event_name Stop session_id "$SESSION_ID" message "Codex turn completed" cwd "$(pwd)")" codex ;;
    codex-stale)
        send_codex_stale ;;
    codex-smoke)
        send_codex_smoke ;;

    # ── Gemini CLI 이벤트 ───────────────────────────────────────────────
    gemini-tool)
        TOOL=${1:-"run_shell_command"}
        CMD=${2:-"ls -la"}
        input=$(make_json command "$CMD")
        send_event "$(make_gemini_event BeforeTool "$TOOL" "$input")" gemini ;;
    gemini-afteragent)
        send_event "$(make_gemini_event AfterAgent)" gemini ;;
    gemini-notify)
        send_event "$(make_json hook_event_name Notification session_id "$SESSION_ID" message "${1:-Gemini notification}" cwd "$(pwd)")" gemini ;;
    gemini-end)
        send_event "$(make_gemini_event SessionEnd)" gemini ;;
    gemini-smoke)
        send_gemini_smoke ;;

    # ── Antigravity CLI 이벤트 ──────────────────────────────────────────
    antigravity-start)
        send_event "$(make_antigravity_event SessionStart)" antigravity SessionStart ;;
    antigravity-tool)
        TOOL=${1:-"run_command"}
        CMD=${2:-"ls -la"}
        send_event "$(make_antigravity_event PreToolUse "$TOOL" "$CMD")" antigravity PreToolUse ;;
    antigravity-posttool)
        TOOL=${1:-"run_command"}
        CMD=${2:-"ls -la"}
        send_event "$(make_antigravity_event PostToolUse "$TOOL" "$CMD")" antigravity PostToolUse ;;
    antigravity-stop)
        send_event "$(make_antigravity_event Stop)" antigravity Stop ;;
    antigravity-smoke)
        send_antigravity_smoke ;;

    *) usage ;;
esac

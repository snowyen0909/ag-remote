"""測試用的假 agy：照官方 stream-json 格式輸出事件。

訊息內含 "run" 時，會像真的 agy 一樣呼叫 PreToolUse hook 並依結果執行或跳過。
"""

import json
import os
import subprocess
import sys

CONV = "conv-test-123"


def emit(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def main():
    assert "--input-format" in sys.argv and "stream-json" in sys.argv
    emit({"event": "init", "cwd": os.getcwd(), "tools": ["run_command"], "permission_mode": "request-review"})
    step = 0
    turns = 0
    for line in sys.stdin:
        msg = json.loads(line)
        text = msg["message"]["content"]
        turns += 1
        emit({"event": "step_update", "conversation_id": CONV, "step_index": step, "state": "DONE", "step_type": "user_input"})
        step += 1
        if "run" in text:
            payload = {"toolCall": {"name": "run_command", "args": {"CommandLine": "rm -rf build", "Cwd": os.getcwd()}},
                       "stepIdx": step, "conversationId": CONV}
            out = subprocess.run([sys.executable, "-m", "ag_bridge.hook"], input=json.dumps(payload),
                                 capture_output=True, text=True, timeout=60).stdout
            decision = json.loads(out)["decision"]
            emit({"event": "step_update", "conversation_id": CONV, "step_index": step, "state": "ACTIVE",
                  "step_type": "tool", "tool_name": "run_command",
                  "tool_info": {"name": "run_command", "parameters": payload["toolCall"]["args"]}})
            info = {"name": "run_command", "parameters": payload["toolCall"]["args"]}
            if decision in ("allow", "auto_approve"):
                info["output"] = "removed build/"
            else:
                info["error"] = {"type": "denied", "message": f"denied ({decision})"}
            emit({"event": "step_update", "conversation_id": CONV, "step_index": step, "state": "DONE",
                  "step_type": "tool", "tool_name": "run_command", "tool_info": info, "duration_seconds": 0.1})
            step += 1
        for chunk in ["你好，", "這是假的 ", "agy 回覆。"]:
            emit({"event": "step_update", "conversation_id": CONV, "step_index": step, "state": "ACTIVE",
                  "step_type": "agent_response", "text_delta": chunk})
        emit({"event": "step_update", "conversation_id": CONV, "step_index": step, "state": "DONE", "step_type": "agent_response"})
        step += 1
        emit({"event": "result", "conversation_id": CONV, "status": "SUCCESS", "response": "你好，這是假的 agy 回覆。",
              "num_turns": turns, "duration_seconds": 0.2, "usage": {}})


if __name__ == "__main__":
    main()

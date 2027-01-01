"""Runs `flutter test` and shows each failed test's name and error on the GitHub run page."""
import json
import subprocess
import sys

code = subprocess.run(["flutter", "test", "--file-reporter", "json:test_report.json"]).returncode
names = {}
printed = {}
reported = set()
for line in open("test_report.json", encoding="utf-8"):
    event = json.loads(line)
    if event["type"] == "testStart":
        names[event["test"]["id"]] = event["test"]["name"]
    elif event["type"] == "print":
        # Widget tests print the real exception; their error event only points to it.
        printed.setdefault(event.get("testID"), []).append(event["message"])
    elif event["type"] == "error":
        tid = event.get("testID")
        reported.add(tid)
        details = "\n".join(printed.get(tid, []))
        text = f"{event.get('error', '')}\n{details}\n{event.get('stackTrace', '')}"[:3000]
        text = text.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
        print(f"::error title=Failed test::{names.get(tid)}%0A{text}", flush=True)
    elif event["type"] == "testDone" and event.get("result") not in ("success", None):
        tid = event.get("testID")
        if tid not in reported:
            details = "\n".join(printed.get(tid, []))[:3000]
            text = details.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
            print(f"::error title=Failed test::{names.get(tid)} ({event.get('result')})%0A{text}", flush=True)
sys.exit(code)

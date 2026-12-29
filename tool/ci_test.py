"""Runs `flutter test` and shows each failed test's name and error on the GitHub run page."""
import json
import subprocess
import sys

code = subprocess.run(["flutter", "test", "--file-reporter", "json:test_report.json"]).returncode
names = {}
printed = {}
for line in open("test_report.json", encoding="utf-8"):
    event = json.loads(line)
    if event["type"] == "testStart":
        names[event["test"]["id"]] = event["test"]["name"]
    elif event["type"] == "print":
        # Widget tests print the real exception; their error event only points to it.
        printed.setdefault(event["testID"], []).append(event["message"])
    elif event["type"] == "error":
        details = "\n".join(printed.get(event["testID"], []))
        text = f"{event['error']}\n{details}\n{event['stackTrace']}"[:3000]
        text = text.replace("%", "%25").replace("\r", "").replace("\n", "%0A")
        print(f"::error title=Failed test::{names.get(event['testID'])}%0A{text}")
sys.exit(code)

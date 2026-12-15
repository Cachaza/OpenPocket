"""Private, attended test. Run after connecting and locking onto your subject.
The argument in minutes is the intended duration. Leave the Pocket in sight.
This starts real SD video with audio and copies the latest file to this Mac.
"""
import argparse
import json
import subprocess
import time
from pathlib import Path

helper = "dist/OpenPocket.app/Contents/MacOS/OpenPocketMCP"


def call(name="status", **values):
    requests = [
        {"id": 0, "method": "initialize", "params": {"protocolVersion": "2025-11-25",
         "clientInfo": {"name": "TakeCheck", "version": "1"}, "capabilities": {}}},
        {"method": "notifications/initialized"},
        {"id": 1, "method": "tools/call", "params": {"name": name, "arguments": values}},
    ]
    lines = "".join(json.dumps(dict(r, jsonrpc="2.0")) + "\n" for r in requests)
    output = subprocess.check_output([helper], input=lines, text=True)
    response = json.loads(output.splitlines()[-1])["result"]
    content = response["content"][0]["text"]
    if response["isError"]:
        raise RuntimeError(content)
    return json.loads(content)


def live():
    state = call()
    if not state.get("wifiControl") or "sdState" not in state:
        raise RuntimeError("Link lost. Check recording and tracking on the Pocket immediately.")
    return state


def wait(predicate):
    # Existing camera command watchdog. Sample at the 10 Hz attitude cadence.
    deadline = time.monotonic() + 2
    while True:
        state = live()
        if predicate(state):
            return state
        if time.monotonic() > deadline:
            raise RuntimeError("No confirmation within the 2 s command window. Check the Pocket.")
        time.sleep(0.1)


def check(duration):
    before = live()
    free = before.get("cameraRemainingSeconds", 0)
    if not 0 < duration < free:
        raise SystemExit(f"Requested {duration}s with {free}s available. Shorten the take or free space.")
    if not (before["sdCanStart"] and before.get("cameraTarget") and before["wirelessPreview"]
            and before.get("cameraMicMuted") is False):
        raise SystemExit("Require idle Video, live target coordinates, preview and reported unmuted mic.")
    print("Beginning private SD test", duration, before["cameraVideoFormat"], before["cameraFPS"], flush=True)
    start = time.monotonic()
    stop_requested = False
    try:
        call("sd_record", action="start")
        state = wait(lambda s: s["sdState"] == "Recording")
        while state["sdState"] == "Recording":
            print(json.dumps({k: state.get(k) for k in ("sdSeconds", "wirelessFrames", "tracking",
                  "wirelessPanDegrees", "wirelessTiltDegrees", "cameraMicMuted", "cameraRemainingSeconds")}), flush=True)
            if state["sdSeconds"] >= duration or time.monotonic() - start >= duration:
                break
            time.sleep(1)  # SD elapsed counter reports whole seconds.
            state = live()
    finally:
        try:
            state = live()
            if state.get("sdState") == "Recording":
                call("sd_record", action="stop")
                stop_requested = True
            wait(lambda s: s["sdState"] == "Idle" and not s["sdWriting"] and not s["sdPending"])
            print("SD idle", flush=True)
        finally:
            call("dji_tracking", action="stop")
            wait(lambda s: s["tracking"] == "idle")
            print("Tracking idle", flush=True)
    if not stop_requested:
        raise RuntimeError("Recording ended early. Check the card and camera before importing.")
    if not state.get("autoImport"):
        call("import_latest")
    print("Import requested", flush=True)
    while True:
        state = live()
        if not state["importing"]:
            if not state.get("importedClip"):
                raise RuntimeError(state["importStatus"])
            print("Imported latest clip",(Path.home() / "Movies/OpenPocket/Imports" / state["importedClip"]).stat().st_size,"bytes",flush=True)
            return
        time.sleep(1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("minutes", type=int)
    parser.add_argument("--helper", default=helper)
    args = parser.parse_args()
    helper = args.helper
    check(args.minutes * 60)

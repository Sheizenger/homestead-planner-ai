#!/usr/bin/env python3
"""Prints the faulting thread of the newest crash report of the app.

macOS writes the report a few seconds after the crash, so this waits for it.
"""
import glob
import json
import os
import sys
import time

for _ in range(20):
    reports = glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/Homestead*.ips"))
    if reports:
        break
    time.sleep(1)
else:
    sys.exit("no crash report was written")

newest = max(reports, key=os.path.getmtime)
with open(newest, encoding="utf-8") as file:
    file.readline()  # a line about the report itself
    report = json.load(file)

print(report.get("exception"), report.get("termination"), report.get("asi"), sep="\n")
images = report["usedImages"]
thread = report["threads"][report.get("faultingThread", 0)]
frames = thread["frames"]
print(f"thread {thread.get('queue') or thread.get('name')}, {len(frames)} frames")
for frame in frames[:70]:
    print(f"  {images[frame['imageIndex']].get('name', '?'):28} {frame.get('symbol', hex(frame['imageOffset']))} + {frame.get('symbolLocation', 0)}"
          + (f"  {frame.get('sourceFile')}:{frame.get('sourceLine')}" if frame.get("sourceFile") else ""))
os.remove(newest)

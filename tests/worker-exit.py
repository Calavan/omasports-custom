"""The worker must always exit when the shell stops: EOF and SIGTERM arrive together."""
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

worker = sys.argv[1] if len(sys.argv) > 1 else str(Path(__file__).resolve().parent.parent / "worker/omasports_worker.py")
stuck = 0
with tempfile.TemporaryDirectory() as home:
    for batch in range(15):
        procs = []
        for _ in range(10):
            proc = subprocess.Popen(["/usr/bin/python3", "-I", "-S", worker], stdin=subprocess.PIPE,
                                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env={**os.environ, "HOME": home})
            procs.append(proc)
        for proc in procs:
            proc.stdout.readline()  # ready
        for index, proc in enumerate(procs):
            proc.stdin.close()
            time.sleep((batch * 10 + index) % 30 * 0.0001)
            proc.terminate()
        deadline = time.monotonic() + 2
        for proc in procs:
            try:
                proc.wait(max(0.01, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                stuck += 1
                proc.kill()
                proc.wait()
            proc.stdout.close()
if stuck:
    sys.exit(f"{stuck} of 150 workers never exited")
print("Worker exit passed (150 stops)")

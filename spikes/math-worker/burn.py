#!/usr/bin/env python3
"""Spike worker: exercises OS limits and a real SymPy task."""
import json
import os
import signal
import subprocess
import sys
import time


def cpu_burn():
    value = 0
    while True:
        value += 1


def memory_burn():
    blocks = []
    for _ in range(6):
        blocks.append(bytearray(512 * 1024 * 1024))
    print(len(blocks), flush=True)


def sleep_forever():
    while True:
        time.sleep(60)


def spawn_child():
    child = subprocess.Popen([sys.executable, __file__, "sleep"])
    print(child.pid, flush=True)
    child.wait()


def sympy_task():
    import sympy as sp

    x = sp.symbols("x")
    result = sp.integrate(sp.sin(x) * sp.exp(x), x)
    print(json.dumps({"exact": sp.sstr(result), "latex": sp.latex(result)}))


modes = {
    "cpu": cpu_burn,
    "mem": memory_burn,
    "sleep": sleep_forever,
    "spawn": spawn_child,
    "sympy": sympy_task,
}

if len(sys.argv) != 2 or sys.argv[1] not in modes:
    raise SystemExit("usage: burn.py cpu|mem|sleep|spawn|sympy")
if os.environ.get("SPIKE_SELF_LIMIT") == "1":
    import resource

    resource.setrlimit(resource.RLIMIT_CPU, (2, 2))
    resource.setrlimit(resource.RLIMIT_FSIZE, (1024 * 1024, 1024 * 1024))
    try:
        resource.setrlimit(resource.RLIMIT_AS, (2 * 1024**3, 2 * 1024**3))
        print("RLIMIT_AS accepted", flush=True)
    except (OSError, ValueError) as error:
        print(f"RLIMIT_AS unavailable: {error}", flush=True)
modes[sys.argv[1]]()

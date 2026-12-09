#!/usr/bin/env python3
"""Restart tailscaled when it is stuck without a netmap from headscale.

Managed by ansible (roles/tailscale). Run every minute by
tailscale-watchdog.timer.

Failure mode this exists for (alfheimr, 2026-12-09): the home WAN failed over
and back. tailscaled stayed in BackendState=Running, headscale logged
"node connected" on every retry, but the /machine/map long-poll never
delivered a map ("map response long-poll timed out!" every 2 min, health
"Tailscale hasn't received a network map..."). The node stayed offline to the
rest of the tailnet for ~30 min until `systemctl restart tailscaled`. It did
not recover on its own.

Logic: while the daemon wants to be Running but reports itself offline or
reports a control-plane health warning, remember when that started (in /run,
so a reboot starts clean). Once it has been bad for STUCK_AFTER seconds,
restart tailscaled, then wait BACKOFF seconds before the next restart so a
real headscale outage doesn't turn into a restart loop.
"""

import json
import os
import subprocess
import sys
import time

STATE = "/run/tailscale-watchdog.json"
STUCK_AFTER = 5 * 60
BACKOFF = 15 * 60
# Substrings of tailscale health warnings that mean "no working control
# session". Kept narrow on purpose: DERP/UDP warnings are not a reason to
# restart.
CONTROL_WARNINGS = (
    "hasn't received a network map",
    "Unable to connect to the Tailscale coordination server",
)


def log(msg):
    print(msg, flush=True)


def load_state():
    try:
        with open(STATE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_state(state):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, STATE)


def unhealthy_reason():
    try:
        out = subprocess.run(
            ["tailscale", "status", "--json"],
            capture_output=True, text=True, timeout=20,
        ).stdout
        status = json.loads(out)
    except (subprocess.TimeoutExpired, ValueError) as e:
        # A hung or garbled CLI is itself a symptom of a wedged daemon.
        return f"tailscale status failed: {e}"

    if status.get("BackendState") != "Running":
        # Stopped, NeedsLogin, Starting: not ours to fix by restarting.
        return None
    for warning in status.get("Health") or []:
        if any(s in warning for s in CONTROL_WARNINGS):
            return f"health: {warning}"
    if (status.get("Self") or {}).get("Online") is False:
        return "Self.Online=false"
    return None


def main():
    now = time.time()
    state = load_state()
    reason = unhealthy_reason()

    if reason is None:
        if state.get("bad_since"):
            log("tailscale healthy again")
        state.pop("bad_since", None)
        save_state(state)
        return 0

    bad_since = state.setdefault("bad_since", now)
    bad_for = now - bad_since
    since_restart = now - state.get("last_restart", 0)
    log(f"unhealthy for {int(bad_for)}s: {reason}")

    if bad_for >= STUCK_AFTER and since_restart >= BACKOFF:
        log("restarting tailscaled")
        subprocess.run(["systemctl", "restart", "tailscaled"], check=False)
        state["last_restart"] = now
        state["restarts"] = state.get("restarts", 0) + 1
        state.pop("bad_since", None)

    save_state(state)
    return 0


if __name__ == "__main__":
    sys.exit(main())

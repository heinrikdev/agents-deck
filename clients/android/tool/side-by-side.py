#!/usr/bin/env python3
"""`claude lado`: one iTerm window with the deck's agents side by side, one
column each (agentctl attach), like a wall of terminals. Only agents agentctl
runs (tmux) can be shown this way; sessions started by hand are left out.

  claude lado              every running agent
  claude lado topdata rur  just these (a part of the name or the id)
"""
import http.client
import json
import os
import socket
import subprocess
import sys

DECK = os.path.expanduser("~/.local/share/agents-terminal")
AGENTCTL = "/Applications/agents deck.app/Contents/MacOS/agentctl"
MAX_COLUMNS = 4  # more than this and they get too narrow: the rest go in rows


class _UnixHTTP(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.connect(os.path.join(DECK, "agentd.sock"))


def agents():
    c = _UnixHTTP("localhost")
    c.request("GET", "/v1/state")
    st = json.loads(c.getresponse().read())
    out = [a for a in st.get("agents", []) if not a.get("external") and a.get("status") != "exited"]
    return sorted(out, key=lambda a: a.get("slot", 0))


def pick(all_agents, words):
    if not words:
        return all_agents
    chosen = []
    for w in words:
        w = w.lower()
        for a in all_agents:
            if (a["id"].startswith(w) or w in (a.get("title") or "").lower()) and a not in chosen:
                chosen.append(a)
                break
        else:
            print(f"no agent matches {w!r}", file=sys.stderr)
    return chosen


def q(s):
    return s.replace("\\", "\\\\").replace('"', '\\"')


def command(a):
    # Typed into a plain shell, not the session's `command`: iTerm would keep
    # that in the pane's profile and every cmd-D would attach the same agent.
    return q(f"exec '{AGENTCTL}' attach {a['id']}")


def script(chosen):
    cols = chosen[:MAX_COLUMNS]
    rest = chosen[MAX_COLUMNS:]
    lines = ['tell application "iTerm"',
             "  set w to (create window with default profile)",
             "  set s1 to current session of w",
             f'  tell s1 to write text "{command(cols[0])}"',
             f'  tell s1 to set name to "{q(cols[0].get("title") or cols[0]["id"])}"']
    for i, a in enumerate(cols[1:], start=2):
        lines.append(f"  tell s{i - 1} to set s{i} to (split vertically with default profile)")
        lines.append(f'  tell s{i} to write text "{command(a)}"')
        lines.append(f'  tell s{i} to set name to "{q(a.get("title") or a["id"])}"')
    # More agents than columns: a second row under each column, in order.
    for j, a in enumerate(rest):
        col = j % len(cols) + 1
        lines.append(f"  tell s{col} to set r{j} to (split horizontally with default profile)")
        lines.append(f'  tell r{j} to write text "{command(a)}"')
        lines.append(f'  tell r{j} to set name to "{q(a.get("title") or a["id"])}"')
    lines += ["  activate", "end tell"]
    return "\n".join(lines)


def main():
    chosen = pick(agents(), sys.argv[1:])
    if not chosen:
        print("no agents to show (start one with `claude` or from the deck)", file=sys.stderr)
        return 1
    r = subprocess.run(["osascript", "-"], input=script(chosen), text=True, capture_output=True)
    if r.returncode:
        print(r.stderr.strip(), file=sys.stderr)
        return 1
    print("side by side: " + ", ".join(a.get("title") or a["id"] for a in chosen))
    return 0


if __name__ == "__main__":
    sys.exit(main())

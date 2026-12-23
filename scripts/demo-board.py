#!/usr/bin/env python3
"""Open the built app on a made-up board in a temporary folder. The boards in ~/.ai-board are never touched.

    make app && scripts/demo-board.py            # the tasks of the design sketch
    scripts/demo-board.py --tasks 200 --projects 12
    scripts/demo-board.py --tasks 0
"""
import argparse, datetime, json, os, plistlib, shutil, sqlite3, subprocess, sys, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATUS = {"draft": "draft", "to-do": "queued", "in-progress": "running", "in-review": "waiting_review", "done": "done"}
KIND = {"amend": "added", "closed": "finished"}


def options():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tasks", type=int, help="this many generated tasks instead of the sketch")
    parser.add_argument("--projects", type=int, default=4)
    parser.add_argument("--home", type=Path, help="folder for the board; a new temporary one by default")
    parser.add_argument("--background", action="store_true", help="do not bring the window to the front")
    parser.add_argument("--no-open", action="store_true", help="only prepare the board and the app")
    parser.add_argument("app_arguments", nargs="*", help="after --, passed to the app")
    return parser.parse_args()


def generated(count, projects):
    names = [f"project-{i + 1}" for i in range(projects)]
    for i in range(count):
        status = list(STATUS)[i % 5]
        title = f"Task {i + 1}" + (" with a title that is much longer than any window of this size could ever show on one line" if i % 7 == 0 else "")
        yield {"key": f"X-{i + 1}", "p": names[i % projects], "s": status, "title": title, "desc": "A made-up task.",
               "log": [{"m": 60 + i * 13, "who": "you", "k": "created", "text": ""}]}


def seed(cli, home, tasks, projects):
    environment = {**os.environ, "AI_BOARD_HOME": str(home), "AI_BOARD_DB": str(home / "board.db")}
    def board(*arguments):
        return json.loads(subprocess.run([cli, "task", *arguments], env=environment, check=True, capture_output=True, text=True).stdout)
    for name in projects:
        board("project", name, "--repo", str(Path.home() / "code" / name))
    if not projects:
        board("project", "remove-me")
    db = sqlite3.connect(home / "board.db")
    if not projects:
        db.execute("DELETE FROM projects")
    ids = {name: (key, prefix) for key, name, prefix in db.execute("SELECT id, name, task_prefix FROM projects")}
    now, counters = datetime.datetime.now(datetime.timezone.utc), {}
    stamp = lambda minutes, order=0: (now - datetime.timedelta(minutes=minutes) + datetime.timedelta(microseconds=order)).isoformat(timespec="microseconds")
    who = lambda name: "User" if name == "you" else name.replace(" ", "/")
    uuid = lambda: f"01a4b0ff-{os.urandom(2).hex()}-7{os.urandom(2).hex()[1:]}-8{os.urandom(2).hex()[1:]}-{os.urandom(6).hex()}"
    for task in tasks:
        project, prefix = ids[task["p"]]
        number = int(task["key"].split("-")[1]) if "id" in task else counters.get(project, 0) + 1
        counters[project] = number
        task_id, log = task.get("id", uuid()), task["log"]
        taken = [entry["m"] for entry in log if entry["k"] == "taken"]
        db.execute("INSERT INTO tasks(id, project_id, seq, task_key, title, body, status, queued_at, created_at, created_by, claimed_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                   (task_id, project, number, f"{prefix}-{number}", task["title"], task["desc"], STATUS[task["s"]], stamp(log[0]["m"]), stamp(log[0]["m"]),
                    who(log[0]["who"]), None))
        for order, entry in enumerate(log[1:]):
            number, kind = entry.get("a"), entry["k"]
            if kind == "amend":
                later = log[order + 2:]
                state = "done" if any(e["k"] == "closed" and e.get("a") == number for e in later) else \
                    "taken" if any(e["k"] == "taken" and (e.get("a") == number or number in e.get("also", [])) for e in later) else "open"
                db.execute("INSERT INTO task_additions(task_id, number, body, state) VALUES (?,?,?,?)", (task_id, number, entry["text"], state))
            db.execute("INSERT INTO task_events(id, task_id, kind, actor, addition, also, body, to_status, at) VALUES (?,?,?,?,?,?,?,?,?)",
                       (uuid(), task_id, KIND.get(kind, kind), who(entry["who"]), number, ",".join(map(str, entry.get("also", []))) or None,
                        "" if kind == "amend" else entry["text"], entry.get("to"), stamp(entry["m"], order + 1)))
    db.commit()
    db.close()
    return environment


def main():
    arguments = options()
    built = ROOT / "dist" / "AI Board.app"
    if not built.exists():
        sys.exit("Build the app first: make app")
    home = arguments.home or Path(tempfile.mkdtemp(prefix="ai-board-demo-"))
    home.mkdir(parents=True, exist_ok=True)
    if (home / "board.db").exists():
        sys.exit(f"{home} already has a board. Choose an empty folder.")
    # Another name and identifier keep the installed app, its settings and its window out of this.
    app = home / "AI Board Demo.app"
    shutil.copytree(built, app, symlinks=True)
    info = app / "Contents" / "Info.plist"
    values = plistlib.loads(info.read_bytes())
    values.update(CFBundleIdentifier="com.rotorex.aiboard.demo", CFBundleName="AI Board Demo", CFBundleDisplayName="AI Board Demo")
    info.write_bytes(plistlib.dumps(values))
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", app], check=True, capture_output=True)

    if arguments.tasks is None:
        tasks = json.loads((ROOT / "scripts" / "demo-tasks.json").read_text())
        projects = ["orchard", "lantern", "atlas-web", "ferry"]
    else:
        tasks = list(generated(arguments.tasks, arguments.projects))
        projects = [f"project-{i + 1}" for i in range(arguments.projects)] if arguments.tasks else []
    seed(app / "Contents" / "MacOS" / "ai-board", home, tasks, projects)
    print(f"Board: {home / 'board.db'}")
    print(f"An agent's side: AI_BOARD_HOME='{home}' '{app}/Contents/MacOS/ai-board' task list")
    if not arguments.no_open:
        subprocess.run(["open", "-n", *(["-g"] if arguments.background else []), "--env", f"AI_BOARD_HOME={home}", app, "--args", "--db", home / "board.db", *(["--background"] if arguments.background else []), *arguments.app_arguments], check=True)


main()

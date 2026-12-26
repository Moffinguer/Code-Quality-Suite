# LangGraph trial

Optional experiment, outside the installation: nothing else in the repository uses it. It stays if,
on 5 real tasks, it resumes well after a cut and spends no more tokens than today's way; if not,
delete this folder.

One flow: queued task, an agent in its own copy, quality gate, up to 3 attempts, your answer,
lesson.

## Install

From this folder, with Python 3.12 or newer, git, bash and Docker (for the gate):

```bash
python3 -m venv ~/.qs-langgraph/venv
. ~/.qs-langgraph/venv/bin/activate        # Git Bash: ~/.qs-langgraph/venv/Scripts/activate
pip install --require-hashes -r requirements.txt
```

## Use

```bash
python lg.py start --repo <repository> "text of the task"   # or --file task.md
python lg.py status                                          # all tasks
python lg.py status 1                                        # gate, pending permissions, cost
python lg.py answer 1 approve                                # or: reject "why" | stop
```

- `start` goes on with a task that was cut, otherwise takes the oldest queued one.
- After each cut (kill, power off, failed worker or gate) run `start` again.
- The program ends while it waits for you, for as long as you need.
- `approve` writes `results/<id>.patch`; you apply it. The repository is never written.
- `reject` starts 3 new attempts with your reason. After 3 failed gates the task ends by itself.
- State, copies, previews, results and lessons are in `~/.qs-langgraph` (`--home` or `LG_HOME`).
- The copy starts from the last commit: uncommitted changes are not in it.

## Real worker

`--worker claude` (the default) runs `claude -p` and spends your subscription. It never skips
permissions: what needs one is denied and listed as pending. Without `--accept-edits` it can only
edit files if your Claude Code settings allow it; with it, file edits and simple file commands in
its copy are accepted.

## The 5 real tasks

For each one, on a task you would also give to a Claude Code session:

1. `python lg.py start --repo <repository> --accept-edits --file task.md`
2. In at least one, close the terminal during `work` and another during `gate`; then `start`.
3. `python lg.py status <id>`: note time and tokens (input, output, cache) of every row.
4. Compare with the same task done the usual way (`/cost` of that session).

A row marked `cut` spent tokens that are not counted: add them from your usage page. The process
of a killed `claude -p` may go on by itself for a while; it only touches its old copy.

## Tests

Simulated worker only, no model is called:

```bash
docker run --rm --name qs-lg-test --cpus 2 -v "$PWD:/src:ro" python:3.12-slim sh -c '
  apt-get update -qq && apt-get install -qqy git >/dev/null && cp -r /src /tmp/lg && cd /tmp/lg &&
  pip install -q --require-hashes -r requirements.txt &&
  python -m unittest discover -s tests -t . -v'
```

On Git Bash put `MSYS_NO_PATHCONV=1` before `docker` and use `$(cygpath -m "$PWD")`.

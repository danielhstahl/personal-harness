# Personal Harness + Loop

This is a repository with my personal configurations and docker containers for agentic coding.

Example of a long-running session:

![long-running](./screenshots/long-running.png)

Example running in Zed's agent terminal:

![in-zed](./screenshots/in-zed.png)

## Example use

See [harness.sh](./docker/harness.sh) for an example of how to spawn.  The example includes using my [custom MCP wrapper](https://github.com/danielhstahl/mact) for [act](https://github.com/nektos/act) which can add rigor to the harness.  

## Global configuration

[models.json](./models.json) should go in your .pi/agents directory.  

If you are connecting to any engine that does not parse reasoning into seperate message types, use something like this in your `campat` object: 

```json
"thinkingFormat": "qwen-chat-template",
"thinkingTokenBudgetField": "thinking_budget_tokens"
```

The backend api can be set to openai or anthropic:

```json
"api": "openai-completions", 
```
or
```json
"api":  "anthropic-messages",
```

## Custom Looprs
[looprs](./looprs) is a TUI app that enables my preferred coding workflow. This uses [pi.dev](https://pi.dev) with [beads](https://beads.gascity.com/) to create an organized, long-running, and resilient agent.  I use local LLMs so all agent calls need to be sequential for performance, and this combination fits the bill perfectly.  

[Full docs](https://danielhstahl.github.io/personal-harness/index.html).

The agent follows this state machine:

* State 0: Harness starts.  Go to State 1.
* State 1: Start new session (no persisted context).  Checks for any `beads` in "ready" state.  If yes, go to State 4.  Else, State 2. 
* State 2: Wait for input from human.  On input, go to State 3.
* State 3: Take human input and translate this into one or more `beads`.  Use a `split` tool.  Go to State 1.
* State 4: Start new session (no persisted context).  If a previous session left a `bead` "in progress", claim and continue that one first (`bd ready` cannot show an in-progress bead, so this is checked separately).  Otherwise select the top "ready" `bead` and "claim" it.  Work `bead`.  Go to State 5.
* State 5: "Close" `bead`.  Commit work.  Use `bd remember` to store anything that future agents may need.  Go to State 1.

### Instructions per role

`AGENTS.md` is how you usually tell an agent about your project, and it reaches every
session alike: the planner's rules land on the worker and the worker's land on the
planner, and there is no way to say one thing to each role.  So looprs reads
per-role instructions instead, from the project it is pointed at:

```text
.looprs/planner.md      # extra instructions for the planner role
.looprs/worker.md       # extra instructions for the worker role
```

Those are the per-project home (in the container that is the mounted project, so no
extra `-v`).  For text that lives outside the project there is
`LOOPRS_PLANNER_FILE` / `LOOPRS_WORKER_FILE` and the inline
`LOOPRS_PLANNER_INSTRUCTIONS` / `LOOPRS_WORKER_INSTRUCTIONS`.  All of it is *added*
to the role's standing prompt and replaces none of it, so the loop's own guarantees —
one claimed ticket per worker, closed before the next pass — survive whatever a
project file says.  [Full behaviour and the knobs](./looprs/docs/guide/beads-loop.md#adding-instructions-per-role).

## Docker image
[docker](./docker) contains the docker file that wraps this agent, and is strongly recommended for isolation.  Use it with the [harness.sh](./docker/harness.sh) shell script or stand-alone with 

```sh
docker run --rm -it \
  -v "$PWD:/workspace" \
  --add-host=host.docker.internal:host-gateway \
  -v $HOME/.pi/agent:/home/appuser/.pi/agent \
  -e GIT_USER_NAME="$GIT_USER_NAME" \
  -e GIT_USER_EMAIL="$GIT_USER_EMAIL" \
  ghcr.io/danielhstahl/pi-beads:$TAG
```

### Quitting

The container runs until its PID 1 — looprs — exits, so the container stops
exactly when looprs stops. **Use `Ctrl-Q` to leave**: it quits in every mode,
Bash included, and it kills the `pi`/`bd` children on the way out.

`Ctrl-C` is not the way out. In the Bash view (and while a full-screen child like
`vim`/`less` holds the screen) `Ctrl-C` belongs to that shell — it cancels the
foreground command and looprs keeps running, which means the container keeps
running too. From another terminal you can always ask the same orderly exit of the
container directly: `docker stop <name>` sends `SIGTERM`, and looprs answers it
with the same teardown `Ctrl-Q` takes.


### Bugs

* Possible bug: on long running sessions hitting `end` doesn't take you anywhere when scrolling (actually I think this was user error).
* Session data is being stored in the (unmounted) ~/.pi/agent/sessions.  On a docker crash this is removed/deleted which may cause less context/more confusion for restarted agents. If looprs is continuing on an already-in-progress-ticket, should it run with `pi -c` to continue the previous session?  This would require actually mounting the volume on disk.  Answer: no.  Its safer for it to know to resume a previous ticket from empty memory.  It doesn't hurt to mount sessions on disk though if desired.

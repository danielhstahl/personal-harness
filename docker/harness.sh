#!/bin/bash
set -e

TAG="v0.4.7"

# sanitize PWD into something safe for docker names, and make it unique
# even if two dirs share a basename
SLUG="$(basename "$PWD")-$(echo -n "$PWD" | shasum -a 256 | cut -c1-8)"
# docker container names are limited to [a-zA-Z0-9][a-zA-Z0-9_.-]*
NAME="$(printf '%s' "$SLUG" | tr -cs 'a-zA-Z0-9._-' '-' | sed 's/^[-_.]*//')"
VOLUME="beads-data-$SLUG"
BASENAME=$(basename "$PWD")
BD_PREFIX="${BASENAME:0:4}"
: ${EMAIL_SUFFIX:="danielhstahl.com"}
: ${NTFY_URL:="https://ntfy.apps.danielhstahl.com"}
: ${ACT_BINARY:=$(which act)}

docker volume create $VOLUME  >/dev/null

# add .transcripts to gitignore if it doesn't exist in .gitignore already
grep -qxF '.transcripts/' .gitignore || echo '.transcripts/' >> .gitignore
mkdir -p .transcripts

# add relevant fathom to gitignore if it doesn't exist in .gitignore already
grep -qxF '.fathom/*' .gitignore || echo '.fathom/*' >> .gitignore
grep -qxF '!.fathom/reviews/' .gitignore || echo '!.fathom/reviews/' >> .gitignore
grep -qxF '!.fathom/ratchet.toml' .gitignore || echo '!.fathom/ratchet.toml' >> .gitignore
grep -qxF '!.fathom/LAYOUT.md' .gitignore || echo '!.fathom/LAYOUT.md' >> .gitignore
grep -qxF '.fathom/**/*.tmp' .gitignore || echo '.fathom/**/*.tmp' >> .gitignore
grep -qxF '.fathom/**/*.sqlite3-*' .gitignore || echo '.fathom/**/*.sqlite3-*' >> .gitignore
grep -qxF '.pi/*' .gitignore || echo '.pi/*' >> .gitignore
grep -qxF 'mact.log' .gitignore || echo 'mact.log' >> .gitignore


# looprs is PID 1 in the container (the entrypoint `exec`s it), so the container
# lives exactly as long as looprs does. Belt and braces: name it, and stop it by
# name if this script is ever interrupted, killed, or the docker client detaches
# while the container is still up (closing the terminal does that).
if [ -n "$(docker ps -q -f name="^${NAME}$")" ]; then
  echo "stopping leftover container $NAME from a previous run" >&2
  docker stop -t 15 "$NAME" >/dev/null
fi

get_free_port() {
  local port
  while true; do
    port=$(( RANDOM % 16384 + 49152 ))
    ! (echo >/dev/tcp/127.0.0.1/"$port") 2>/dev/null && { echo "$port"; return; }
  done
}

PORT=$(get_free_port)
# assumes `act` is in the path
# See https://github.com/danielhstahl/mact
nohup mact serve --allow-host host.docker.internal:$PORT --act-binary $ACT_BINARY --bind 127.0.0.1:$PORT > mact.log 2>&1 &
mact_pid=$!

mkdir -p .pi
cat << EOF > .pi/mcp.json
{
  "mcpServers": {
    "act-mcp": { "url": "http://host.docker.internal:$PORT/mcp", "timeout": 1900 }
  }
}
EOF

cat << EOF > .pi/AGENTS.md
When writing a Github action, prefer writing testable scripts that the action calls rather than putting the logic directly in the action.

Ensure Github actions contains both a code coverage and a benchmark job/workflow.

Ensure Github actions uses explicit actions for language dependencies, eg actions/setup-node for Node.

If an MCP action runner exists, make sure to run the Github action code coverage and benchmarks after every commit.
EOF

cleanup() {
  trap - EXIT INT TERM HUP
  if [ -n "$(docker ps -q -f name="^${NAME}$")" ]; then
    # SIGTERM, which looprs answers with the same orderly exit as Ctrl-Q; docker
    # SIGKILLs after the grace period if the app ever stops answering.
    docker stop -t 15 "$NAME" >/dev/null 2>&1 || true
  fi
  kill "$mact_pid" 2>/dev/null || true
  wait "$mact_pid" 2>/dev/null || true
}
trap cleanup EXIT INT TERM HUP

docker run --rm -it \
  --name "$NAME" \
  --init \
  -v "$PWD:/workspace" \
  --add-host=host.docker.internal:host-gateway \
  -v "$HOME/.pi/agent/models.json:/home/appuser/.pi/agent/models.json:ro" \
  -v ".pi/AGENTS.md:/home/appuser/.pi/agent/AGENTS.md:ro" \
  -v ".pi/mcp.json:/home/appuser/.pi/agent/mcp.json:ro" \
  -v "$PWD/.transcripts:/home/appuser/.local/share/looprs/transcripts/" \
  -v "$VOLUME:/home/appuser/.beads" \
  -e GIT_USER_NAME="looprs" \
  -e GIT_USER_EMAIL="looprs@${EMAIL_SUFFIX}" \
  -e LOOPRS_NTFY_URL="$NTFY_URL" \
  -e LOOPRS_NTFY_TOPIC="harness" \
  -e LOOPRS_PLANNER_INSTRUCTIONS="As part of the plan, ensure there are code coverage and benchmark github actions." \
  -e BD_PREFIX="$BD_PREFIX" \
  ghcr.io/danielhstahl/pi-beads:$TAG

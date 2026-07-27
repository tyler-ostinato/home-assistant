# home-assistant — local dev recipes
# Usage: just <recipe>
# Run from ~/development/home-assistant/
#
# Containers: homeassistant, mosquitto, matter-server, govee2mqtt
# All use public images — no local registry build required.
#
# NOTE on Matter Server: hostNetwork: true in kind uses the kind container's
# network namespace, not the physical host network. Thread/Matter multicast
# device discovery may not work; bare-metal deployments have full access.
#
# NOTE on data migration: Some data directories are owned by container users
# and require elevated permissions to copy. Run once before deploying:
#   sudo cp -r ~/development/self_hosted/data/matter-server/ \
#              ~/development/home-assistant/data/matter-server/
#   sudo chown -R 1000:1000 ~/development/home-assistant/data/matter-server/
#   sudo cp ~/development/self_hosted/apps/home-assistant/mosquitto/data/mosquitto.db \
#            ~/development/home-assistant/mosquitto/data/mosquitto.db
#   sudo chown 1883:1883 ~/development/home-assistant/mosquitto/data/mosquitto.db
#
# NOTE on mosquitto password file: The mosquitto config expects a password file
# at /mosquitto/passwd_file inside the container. Create it via:
#   kubectl exec -n home-assistant deploy/mosquitto -- \
#     mosquitto_passwd -c /mosquitto/passwd_file <username>

cluster   := env("CLUSTER", "kind")
namespace := "home-assistant"

# Show available recipes
default:
    @just --list

# Apply k8s manifests — all, or a single service.
# Usage: just deploy                → apply everything
#        just deploy homeassistant  → apply only homeassistant-deployment.yaml
#        just deploy mosquitto       → apply only mosquitto-deployment.yaml
#        just deploy matter-server   → apply only matter-server-deployment.yaml
#        just deploy govee2mqtt      → apply only govee2mqtt-deployment.yaml
deploy deployment="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{deployment}}" ]; then
        kubectl apply -f k8s/ --context "kind-{{cluster}}"
        echo "✓ home-assistant (all) deployed."
    else
        kubectl apply -f "k8s/{{deployment}}-deployment.yaml" --context "kind-{{cluster}}"
        echo "✓ {{deployment}} deployed."
    fi

# Create/update the home-assistant-env Secret from .env
secret:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ ! -f ".env" ]; then
        echo "✗ .env not found. Copy .env.example and fill in your values." >&2; exit 1
    fi
    kubectl create namespace "{{namespace}}" --context "kind-{{cluster}}" 2>/dev/null || true
    kubectl create secret generic home-assistant-env \
        -n "{{namespace}}" \
        --context "kind-{{cluster}}" \
        --from-env-file=.env \
        --dry-run=client -o yaml | kubectl apply -f -
    echo "✓ home-assistant secret created/updated."

# Stream logs from a specific deployment (default: homeassistant)
# Usage: just logs          → homeassistant logs
#        just logs mosquitto → mosquitto logs
logs deployment="homeassistant":
    kubectl logs -n "{{namespace}}" --context "kind-{{cluster}}" \
        --follow --prefix \
        -l app={{deployment}}

# Port-forward Home Assistant UI to localhost:8123 (runs in background)
forward:
    #!/usr/bin/env bash
    set -euo pipefail
    POD=$(kubectl get pod -n "{{namespace}}" --context "kind-{{cluster}}" \
        -l app=homeassistant -o jsonpath='{.items[0].metadata.name}')
    if [ -z "$POD" ]; then
        echo "✗ No running homeassistant pod found." >&2; exit 1
    fi
    kubectl port-forward -n "{{namespace}}" --context "kind-{{cluster}}" \
        "pod/$POD" 8123:8123 >/tmp/homeassistant-forward.log 2>&1 &
    echo $! > /tmp/homeassistant-forward.pid
    echo "✓ Port-forward running in background (PID $(cat /tmp/homeassistant-forward.pid))"
    echo "  Open:  http://localhost:8123"
    echo "  Stop:  just forward-stop"
    echo "  Logs:  tail /tmp/homeassistant-forward.log"

# Stop the background port-forward
forward-stop:
    #!/usr/bin/env bash
    if [ ! -f /tmp/homeassistant-forward.pid ]; then
        echo "No port-forward PID file found — nothing to stop." >&2; exit 1
    fi
    kill "$(cat /tmp/homeassistant-forward.pid)" 2>/dev/null \
        && echo "✓ Port-forward stopped." \
        || echo "Process already stopped."
    rm /tmp/homeassistant-forward.pid

# Restart a specific deployment (default: homeassistant)
# Usage: just restart           → restart homeassistant
#        just restart mosquitto → restart mosquitto
restart deployment="homeassistant":
    kubectl rollout restart deployment/{{deployment}} \
        -n "{{namespace}}" --context "kind-{{cluster}}"
    kubectl rollout status deployment/{{deployment}} \
        -n "{{namespace}}" --context "kind-{{cluster}}"
    echo "✓ {{deployment}} restarted."

# Delete all home-assistant resources from the cluster
teardown:
    kubectl delete -f k8s/ --context "kind-{{cluster}}" --ignore-not-found
    echo "✓ home-assistant removed from cluster."

# Start matter-server on the host (outside kind) with full network access for IPv6/multicast
matter-start:
    #!/usr/bin/env bash
    set -euo pipefail
    if docker inspect matter-server &>/dev/null; then
        echo "matter-server container already exists — run 'just matter-stop' first." >&2; exit 1
    fi
    docker run -d \
        --name matter-server \
        --restart unless-stopped \
        --network host \
        -v "$(pwd)/data/matter-server:/data" \
        ghcr.io/home-assistant-libs/python-matter-server:stable
    echo "✓ matter-server started on host (ws://192.168.0.232:5580/ws)"
    echo "  Update the Matter integration in HA UI to use that URL."

# Stop and remove the host matter-server container
matter-stop:
    docker rm -f matter-server && echo "✓ matter-server stopped."

# Stream logs from the host matter-server container
matter-logs:
    docker logs -f matter-server

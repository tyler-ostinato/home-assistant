# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Repo Is

A Home Assistant deployment managed as Kubernetes configuration-as-code. There is no application code — all work is YAML (k8s manifests and Home Assistant config). Services are deployed to a local `kind` cluster.

## Common Commands

All tasks are run via `just` (see `justfile`):

```sh
just deploy                  # Apply all k8s manifests
just deploy <service>        # Deploy one service: homeassistant, mosquitto, govee2mqtt
just secret                  # Create/update k8s Secret from .env file
just logs <deployment>       # Stream logs from a k8s deployment
just forward                 # Port-forward HA UI to localhost:8123
just forward-stop            # Stop the port-forward
just restart <deployment>    # Restart a deployment
just teardown                # Remove all home-assistant resources from cluster

just matter-start            # Start matter-server Docker container on host
just matter-stop             # Stop and remove matter-server container
just matter-logs             # Stream matter-server logs
```

Secrets come from `.env` (see `.env.example`). After editing `.env`, run `just secret` to push changes to the cluster.

## Architecture

Three services run in the `home-assistant` Kubernetes namespace:

- **homeassistant** — Core HA engine, UI on port 8123. Config is mounted from `config/` via a hostPath volume.
- **mosquitto** — MQTT broker (port 1883 / WebSocket 9001). Config via ConfigMap (`k8s/configmap.yaml`). Requires a password file created with `mosquitto_passwd` inside the pod.
- **govee2mqtt** — Bridges Govee cloud devices to local MQTT. Credentials from `.env`.

**matter-server** runs outside the cluster as a plain Docker container (`--network host`) so it has full access to the physical network for IPv6 and Matter/Thread multicast discovery. Data is still in `data/matter-server/`. HA connects to it via `ws://192.168.0.232:5580/ws`. The k8s manifest is kept at `k8s/matter-server-deployment.yaml` (scaled to 0) for reference.

Persistent data lives in `data/` (hostPath PVCs defined in `k8s/pvc.yaml`). Some directories require manual `chown` when migrating data due to container UID differences (HA=1000, Mosquitto=1883).

## Key Files

| Path | Purpose |
|------|---------|
| `k8s/*.yaml` | All Kubernetes manifests |
| `config/configuration.yaml` | Home Assistant main config |
| `config/automations.yaml` | UI-managed HA automations (HA editor writes here) |
| `config/automations/` | Hand-authored automations, one file per automation or logical group |
| `config/custom_components/` | Community integrations (HACS, Hubspace, Eufy, Midea, WebRTC, Saver) |
| `config/www/test/*.js` | Custom HA Lovelace cards |
| `docs/` | AI-readable docs for custom cards |
| `justfile` | All operational tasks |
| `.env` / `.env.example` | Secrets (never committed) |

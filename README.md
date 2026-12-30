# Trako - Expense Manager

A full-stack expense management app: Flutter mobile UI, Spring Boot API, and a CLI for power users.

## What It Does

- Track expenses and income across multiple accounts and currencies
- Zero-based budgeting with real-time usage tracking
- Split expenses with contacts, equally, by weights or by amounts, and see who owes you
- Transfer money between accounts
- JWT authentication (username/password & phone)
- CLI tools for power users and automation

## How It Works

Your month at a glance, an expense split with friends, what they owe you, and your budget:

<p>
  <img src="docs/images/home.png" width="170" alt="Home: the balance, income and expenses of a month, and the transactions by day.">
  <img src="docs/images/split-weights.png" width="170" alt="An expense of 9,000 rupees split by weights: Ben has weight 2 and pays 4,500, the two others pay 2,250 each.">
  <img src="docs/images/splits.png" width="170" alt="The Splits page: each contact and the amount that they still owe.">
  <img src="docs/images/budget.png" width="170" alt="The budget of a month: a bar for each category with what is left, red where more was spent than planned.">
</p>

> Step by step, with more pictures → **[App Guide](docs/README.md)**

## Architecture

```mermaid
graph LR
    A["Flutter\nMobile App"] -->|REST| B["Spring Boot API\n(Java 17, JWT)"]
    C["CLI\n(Python, Typer)"] -->|REST| B
    B --> D["PostgreSQL\n(H2 in dev)"]
```

| Component | Path | Tech |
|-----------|------|------|
| Mobile App | `frontend/` | Flutter/Dart |
| REST API | `backend/` | Spring Boot, Liquibase, JWT |
| CLI | `cli/` | Python, Typer, Rich |

## Install the Android App

Open [trako-android.apk](https://github.com/SouravDas25/Trako/releases/latest/download/trako-android.apk) on your phone (Android 7 or later) and allow the browser to install apps. To update, install the newest file over the old app.

An app that you built yourself has another signature, so uninstall it first.

## Releases

A release has the Android app and the CLI, and is made once the Docker image of the same commit is published. A push to `main` starts it at once. Only one is made at a time: everything that is pushed in the meantime goes into the next one together. Each release is a version tag on a commit of `main`.

The Android app needs a signing key, which `python scripts/create_android_key.py` creates once.

## Install the CLI

Download the latest binary from [GitHub Releases](https://github.com/SouravDas25/Trako/releases/latest) — no Python needed.

**Linux / macOS (one-liner):**
```bash
curl -fsSL https://raw.githubusercontent.com/SouravDas25/Trako/main/scripts/install.sh | bash
```

This auto-detects your OS and architecture, downloads the right binary, and installs it to `/usr/local/bin`, or to `~/.local/bin` if you cannot write there. After that, the CLI updates itself. There is no binary for Apple Silicon Macs.

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/SouravDas25/Trako/main/scripts/install.ps1 | iex
```

## Quick Start

```bash
trako auth login                        # Login
trako account list                      # List accounts
trako transaction add-expense --name "Lunch" --amount 50 --currency INR \
  --account-name Cash --category-name FOOD
trako budget view                       # View budget
trako db seed                           # Seed sample data
```

Common command groups: `account` • `transaction` • `budget` • `category` • `contact` • `currency` • `split` • `stats`

All commands support `--raw` for JSON output and `--help` for usage details.

> Full command reference → **[CLI Guide](cli/README.md)**

## Development

**Prerequisites:** Flutter 3.0+ • Java 17+ • Maven 3.8+ • Python 3.10+

```bash
# Install Task runner (recommended)
go install github.com/go-task/task/v3/cmd/task@latest

task start    # Starts backend (localhost:8080) + Flutter app
task stop     # Stops all services
task test     # Runs test suite
```

> To start it by hand or with Docker → **[Startup Guide](README-STARTUP.md)**

```bash
task start           # Start everything
task start:backend   # Backend only
task start:flutter   # Flutter only
task clean           # Clean build artifacts
task install         # Install dependencies
```

Backend API runs at `http://localhost:8080`. Uses an H2 database in a file in development, PostgreSQL in production.

## Documentation

| Guide | Description |
|-------|-------------|
| **[App Guide](docs/README.md)** | How to use the app, step by step with pictures |
| **[Startup Guide](README-STARTUP.md)** | Run the server and the app yourself, by hand or with Docker |
| **[Metrics and logs](docs/monitoring.md)** | Watch the server with Prometheus, Loki and Grafana |
| **[CLI Guide](cli/README.md)** | Full CLI command reference |
| **[CSV Import](cli/README.md#csv-import)** | Bring in transactions from a CSV file |

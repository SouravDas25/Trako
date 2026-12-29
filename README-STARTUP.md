# Startup Guide

How to run the Trako server and app from the source code.

## What you need

- Java 17 or newer and Maven 3.8 or newer, for the backend
- Flutter 3.0 or newer, for the app
- [Task](https://taskfile.dev) if you want the short commands below

You do not need a database for development. The backend creates an H2 database in a file, `backend/tracko-dev-db.mv.db`, at the first start.

## With Task

Run these in the root folder of the repository:

```bash
task install         # Get the dependencies, once
task start           # Start the backend and the app in Chrome
task start:backend   # Backend only
task start:flutter   # App only, in Chrome
task stop            # Stop both
task test            # Run all tests
task clean           # Delete the build output
```

On Windows, `task stop` ends whatever uses port 8080.

## By hand

In one terminal, the backend:

```bash
cd backend
mvn spring-boot:run -P dev
```

In another one, the app:

```bash
cd frontend
flutter pub get
flutter run
```

## Addresses

| What | Address |
|------|---------|
| API | http://localhost:8080 |
| API description (Swagger) | http://localhost:8080/swagger-ui.html |
| Database console, development only | http://localhost:8080/h2-console |

An Android emulator reaches the backend at `http://10.0.2.2:8080`.

## With Docker

`docker-compose.yml` starts PostgreSQL and Trako, with the backend and the web app behind port 80. Set these variables in your terminal or in a file named `.env` first:

| Variable | Default | Meaning |
|----------|---------|---------|
| `JWT_SECRET` | none | Signs the logins. Use a long random text, and keep it secret |
| `DB_PASSWORD` | `tracko` | Password of the database. Change it |
| `DB_NAME`, `DB_USER` | `tracko_db`, `tracko` | Name and user of the database |

```bash
docker compose up --build
```

For a login through your own auth server, see [External login](docs/external-auth.md). To watch the server with Grafana, see [Metrics and logs](docs/monitoring.md).

## If something does not work

- **The app does not find the backend:** wait until the backend has printed `Started`, and open http://localhost:8080/api/health.
- **Port 8080 is in use:** stop the other program, or start the backend on another port with `mvn spring-boot:run -P dev -Dspring-boot.run.arguments=--server.port=8090`. The app then needs that address, too.

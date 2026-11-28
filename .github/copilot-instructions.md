# Copilot Instructions for dash-limesurvey

## Project Overview

This is a Docker-based LimeSurvey Community Edition installation designed as part of a larger DASH project. The repository contains configuration for running LimeSurvey (an open-source survey platform) alongside a planned React application integration. The project is in early phases, focusing on initial setup and administration.

**Key Architecture Components:**
- **LimeSurvey Application**: Runs in Docker container (image: `martialblog/limesurvey:7-apache`)
- **MariaDB Database**: Separate container for data persistence
- **Docker Compose**: Orchestrates multi-container setup
- **Volumes**: Persistent storage for database (`db_data`) and uploads (`limesurvey_uploads`)
- **Network**: Custom bridge network (`limesurvey`) for container communication

## Setup & Environment

### Configuration
- Copy `.env.example` to `.env` and set strong passwords before running
- Never commit `.env` to version control
- Environment variables are sourced by `docker-compose.yml` and passed to containers

### Key Environment Variables
Database credentials are configured via:
- `DB_NAME`, `DB_USERNAME`, `DB_PASSWORD`, `DB_ROOT_PASSWORD`
- `LS_ADMIN_USER`, `LS_ADMIN_NAME`, `LS_ADMIN_PASSWORD`, `LS_ADMIN_EMAIL`
- `LS_PUBLIC_URL` (default: `http://localhost:8080`)
- `LS_IMAGE` (defaults to `martialblog/limesurvey:7-apache` if not specified)

## Build, Test & Run Commands

### Starting Services
```bash
./scripts/start.sh
# or directly:
docker compose up -d
```
- LimeSurvey app: http://localhost:8080
- Admin panel: http://localhost:8080/index.php/admin
- Containers run on background (`-d` flag)

### Stopping Services
```bash
./scripts/stop.sh
# or directly:
docker compose down
```
**IMPORTANT:** Never use `docker compose down -v` unless you intentionally want to delete persistent data.

### Useful Commands
- View logs: `docker compose logs -f` (or `docker compose logs -f limesurvey` for specific service)
- Check container status: `docker compose ps`
- Pull latest images: `docker compose pull && docker compose up -d`
- Database health: Containers have healthchecks; MariaDB waits for database readiness

## Key Conventions & Patterns

### Script Organization
- Helper scripts are in `/scripts/` and should be executable (`chmod +x`)
- Scripts follow strict error handling: `set -euo pipefail`
- Scripts validate prerequisites (e.g., `.env` existence) before proceeding

### Docker Compose Structure
- Services are named descriptively (`db`, `limesurvey`)
- MariaDB depends on explicit health checks (`condition: service_healthy`)
- Volumes are defined at root level and mounted in services
- Network connectivity is explicit (services connect via `limesurvey` bridge network)

### Volume Management
Two persistent volumes:
- `db_data`: MariaDB database directory (do not delete unless intentional)
- `limesurvey_uploads`: LimeSurvey upload directory (user uploads, themes, plugins)

### Security Considerations
- Application only listens on `127.0.0.1:8080` (not exposed to network)
- Production deployments require HTTPS and reverse proxy
- Database and admin credentials must be strong
- Never expose database directly

## Future Development Notes

The roadmap indicates upcoming phases:
1. ✅ Initial Docker/database setup (current phase)
2. LimeSurvey administration (users, surveys, SMTP config)
3. Production VPS deployment (domain, HTTPS, monitoring)
4. React integration via LimeSurvey RemoteControl 2 API
5. Hybrid embedded surveys in React application

When working on API integration or React features, the LimeSurvey RemoteControl 2 API is the primary integration point.


# LimeSurvey Server

Docker-based LimeSurvey Community Edition installation.

## Requirements

- Docker Engine
- Docker Compose v2
- Git
- Make

## Setup

Clone the repository:

```bash
git clone <repository-url>
cd limesurvey-server
```

Create environment configuration:

```bash
cp .env.example .env
```

Edit `.env` and set strong passwords.

Start LimeSurvey:

```bash
make start
```

Open LimeSurvey:

- Application: http://localhost:8080
- Administration: http://localhost:8080/index.php/admin

Complete the initial installation if prompted.

## Example survey

`make start` automatically imports `examples/feedback-survey.lss` if the
example survey is missing, including after `make clean`. Subsequent starts
leave the existing example unchanged. The example contains a rating and an
optional feedback question and is owned by the configured administrator.

Preview it from the survey editor, or activate it to collect responses and
show it on the public survey list. You can also import the file manually using
**Import survey** in the admin interface.

## Useful commands

Start:

```bash
make start
```

Stop:

```bash
make stop
```

Remove the containers (the database and upload volumes are retained):

```bash
make rm
```

The generated encryption keys are not stored in a volume. Preserve
`/var/www/html/application/config/security.php` before removing or recreating
the LimeSurvey container, or encrypted data may become inaccessible.

Remove containers, network and volumes:

```bash
make clean
```

This permanently deletes the database, uploads and unpersisted encryption keys.

View logs:

```bash
docker compose logs -f
```

Check containers:

```bash
docker compose ps
```

Update images:

```bash
docker compose pull
docker compose up -d
```

## Persistent storage

Docker volumes:

- db_data: MariaDB database
- limesurvey_uploads: LimeSurvey uploads, themes and plugins

IMPORTANT: Never run `docker compose down -v`
unless you intentionally want to delete persistent data.

## Security

- Never commit `.env`.
- Do not expose port 8080 publicly.
- Use HTTPS for production.
- Back up database and uploaded files.
- Test upgrades before production deployment.




## Roadmap

- [ ] **1. Initial setup**
  - Set up LimeSurvey using Docker Compose.
  - Configure database, persistent storage and administrator access.
  - Verify installation and persistence.

- [ ] **2. LimeSurvey administration**
  - Configure general settings, security and SMTP.
  - Manage users and permissions.
  - Establish backup and recovery procedures.
  - Create and manage surveys.

- [ ] **3. Production deployment**
  - Deploy to VPS.
  - Configure domain, HTTPS and reverse proxy.
  - Implement monitoring and automated backups.

- [ ] **4. React integration**
  - Enable and configure LimeSurvey RemoteControl 2 API.
  - Connect the React application to LimeSurvey.
  - Manage participants, survey assignments and responses.

- [ ] **5. Hybrid integration**
  - Embed LimeSurvey surveys into the React application.
  - Integrate authentication and participant management.
  - Synchronize survey completion and results.
  - Provide a seamless user experience within React.

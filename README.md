
# LimeSurvey Server

Docker-based LimeSurvey Community Edition installation.

Test Survey:
```
https://165.22.158.129/index.php/admin/authentication/sa/login
https://165.22.158.129/index.php/447774?newtest=Y
```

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

## Production deployment

On a VM using UFW, add rules for inbound TCP ports 80 and 443:

```bash
sudo ./scripts/open-web-ports.sh https://165.22.158.129
```

The script does not enable UFW; check the displayed status and preserve SSH
access before enabling a firewall. Also allow these ports in the cloud
provider's firewall. Docker-published ports can bypass UFW filtering, so use
the cloud firewall to enforce network restrictions.

Set these values in `.env`, using your VM's public IP address:

```dotenv
LS_HOST=165.22.158.129
LS_PUBLIC_URL=https://165.22.158.129
```

Use the same IP address in both values. Caddy obtains and renews a
publicly trusted Let's Encrypt HTTPS certificate automatically. IP address
certificates expire after about six days, so keep Caddy running and preserve
the `caddy_data` volume for renewal. Port 8080 remains accessible only from
the VM itself.

If you later acquire a domain, point its DNS record to the VM and replace the
IP address in both values with that domain.

For an existing installation, changing `LS_PUBLIC_URL` requires recreating
the application container. Preserve its encryption keys and copy them into
the new container **before starting it**:

```bash
backup_dir="$(mktemp -d "$HOME/limesurvey-keys.XXXXXXXX")" &&
docker cp limesurvey:/var/www/html/application/config/security.php "$backup_dir/security.php" &&
chmod 644 "$backup_dir/security.php" &&
echo "Encryption key backup: $backup_dir/security.php" &&
docker compose -f docker-compose.yml -f docker-compose.prod.yml up --no-start --no-deps limesurvey &&
docker cp "$backup_dir/security.php" limesurvey:/var/www/html/application/config/security.php &&
chmod 600 "$backup_dir/security.php"
```

Keep the backup securely; the directory created by `mktemp` is private.
Skip this step for a new installation.

Start the application and proxy:

```bash
make prod-start
```

This target does not recreate the application container, protecting its
encryption keys. After changing application settings or images, follow the key-preserving
recreation steps above before running it again.

Open `https://165.22.158.129/index.php/admin`. Use both Compose files for
subsequent production operations, for example:

```bash
docker compose -f docker-compose.yml -f docker-compose.prod.yml ps
docker compose -f docker-compose.yml -f docker-compose.prod.yml logs -f
docker compose -f docker-compose.yml -f docker-compose.prod.yml down
```

The other `make` commands do not include the production proxy. As with the
database and uploads, back up the encryption keys before any container
recreation. Never add `-v` to `down` unless deleting all persistent data is
intentional.

## Example survey

`make start` automatically imports `examples/feedback-survey.lss` if the
example survey is missing, including after `make clean`. Subsequent starts
leave the existing example unchanged. The example contains a rating and an
optional feedback question and is owned by the configured administrator.

Preview it from the survey editor, or activate it to collect responses and
show it on the public survey list. You can also import the file manually using
**Import survey** in the admin interface.

## Useful commands

### Probe metadata for a native React survey

Enable **JSON-RPC** under LimeSurvey **Global settings > Interfaces > RPC
interface enabled**, then run:

```bash
./scripts/probe-survey-api.sh https://165.22.158.129 447774
```

Requires `curl` and `jq`. The script prompts for API credentials; for automation,
provide `LS_API_USER` and `LS_API_PASSWORD` through your environment (never in
frontend code). The account needs `surveycontent` and `surveylocale` read
permissions. The script does not source `.env`.

It exports localized survey text, groups, questions and subquestions, answer
options, attributes, defaults, relevance expressions, and response-field mappings
to `data/survey-447774.json` (ignored by Git). Optional third and fourth arguments
select a new output path and language. Existing files are not overwritten.

Exit code `0` means metadata extraction completed, `1` indicates an API/configuration
failure, and `2` means expected survey/group/question properties are missing; inspect
the exported report. This is read-only apart from creating/releasing an API
session: no responses or participant data are retrieved or written.

Successful extraction does not supply a React renderer or reproduce LimeSurvey's
ExpressionScript, validation, branching, or submission lifecycle. Keep the API
behind a backend and sanitize survey HTML before rendering.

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
- caddy_data and caddy_config: production proxy certificates and configuration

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

# MySQL Warehouse Sync (SSH → Docker MySQL)

A minimal, production-friendly template to **clone a remote MySQL** (e.g., GoDaddy/cPanel) **over SSH** into a **local Docker MySQL** on a schedule (hourly at :15 by default).

- Streams a consistent snapshot using `mysqldump --single-transaction`
- Imports directly into a target database (default: `warehouse`) inside a MySQL container
- Saves timestamped gzip backups locally with retention
- Includes optional phpMyAdmin for quick inspection
- Overlap protection via `flock` in cron

> This repo intentionally keeps secrets in an **untracked** `.env` file. Copy `.env.example` and fill it in.

---

## Prerequisites

- Docker & Docker Compose
- `ssh` (key-based auth recommended) and `gzip`
- Access to run `mysqldump` on the remote server
- (Optional) `sshpass` if you must use password-based SSH in cron (not recommended)

---

## Quick Start

1) **Clone & configure**

```bash
git clone https://github.com/YOUR_ORG/mysql-warehouse-sync.git
cd mysql-warehouse-sync
cp .env.example .env
# open .env and fill values for SSH + DB credentials
```

2) **Start services (MySQL + phpMyAdmin)**

```bash
docker compose up -d
```

- MySQL service name: **mysql**
- Container name: **mysql_db**
- phpMyAdmin: http://localhost:8081 (defaults; adjust in `.env` if needed)

3) **Create target users (one-time)**

Use phpMyAdmin → SQL (or `docker exec -it mysql_db mysql -uroot -p`) and run:

```sql
CREATE DATABASE IF NOT EXISTS warehouse CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

CREATE USER IF NOT EXISTS 'n8n'@'%' IDENTIFIED BY 'n8npassword';
GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,DROP ON warehouse.* TO 'n8n'@'%';

CREATE USER IF NOT EXISTS 'metabase'@'%' IDENTIFIED BY 'metabasepassword';
GRANT SELECT ON warehouse.* TO 'metabase'@'%';

FLUSH PRIVILEGES;
```

4) **Test a one-shot clone**

```bash
sudo ./scripts/clone_mysql_to_warehouse.sh
```

5) **Add the hourly cron (at :15)**

```bash
sudo crontab -e
```
Add:

```cron
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

15 * * * * /usr/bin/flock -n /var/lock/warehouse_clone.lock /opt/mysql-warehouse-sync/scripts/clone_mysql_to_warehouse.sh >> /var/log/warehouse_clone.log 2>&1
```

> If you place this repo elsewhere, update the path accordingly.

---

## Compose services

- **mysql** (container: `mysql_db`) — stores the cloned data (DB: `warehouse` by default)
- **phpmyadmin** — optional GUI for quick checks

> If you run n8n in another stack, attach both stacks to a shared external Docker network and use host `mysql` in n8n credentials.

---

## Files

- `docker-compose.yml` — MySQL + phpMyAdmin services
- `.env.example` — sample config (copy to `.env`)
- `scripts/clone_mysql_to_warehouse.sh` — SSH dump → import → retention
- `crontab.example` — example cron line
- `Makefile` — helper tasks (up/down/clone/logs)
- `LICENSE` — MIT
- `.gitignore` — ignores `.env`, backup dir, etc.

---

## Security Notes

- Keep MySQL private (no public 3306). Apps should connect over Docker network.
- Use least-privileged DB users for apps (e.g., `metabase` read-only).
- Prefer SSH key-based auth without a passphrase for unattended cron, or load a key via an agent at boot.
- Never commit your `.env` to Git.

---

## Troubleshooting

- **`ECONNREFUSED 127.0.0.1:3306` from n8n** → use host `mysql` (service name), not `localhost`.
- **`Access denied for user 'root'@'...`** → normalize MySQL users by `user@host`; ensure you have `root@'%'` or a dedicated admin user for container access.
- **`mysqldump: command not found` on remote** → use full path (e.g., `/usr/bin/mysqldump`). Update `REMOTE_DUMP_CMD` in the script.
- **Large DB** → set gzip to `-1` for speed or migrate to `mydumper/myloader` for parallelization.

---

## License

MIT © 2025 Enes Cinar

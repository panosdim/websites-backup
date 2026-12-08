#!/bin/bash
# Uncomment for DEBUG -- START
#set -x
#(
# Uncomment for DEBUG -- END

### Logging Setup ###
LOGFILE="/var/log/backup-data.log"
exec > >(tee -a "$LOGFILE") 2>&1

log() {
    echo "[$(date +"%Y-%m-%d %H:%M:%S")] $*"
}

### Common Setup ###
BACKUPDIR="/mnt/data/backup"
DATE="$(date +"%d-%b-%Y")"
TAR="$(which tar)"

log "Starting backup process..."

#-- Check if backup directory exists --#
if [ ! -d $BACKUPDIR/"$DATE" ]; then
    log "Creating backup directory: $BACKUPDIR/$DATE"
    mkdir -p $BACKUPDIR/"$DATE"
else
       log "Using existing backup directory: $BACKUPDIR/$DATE"
fi

### PostgreSQL Setup ###
# Docker container name for PostgreSQL (update this to match your container name)
POSTGRES_CONTAINER="postgres-db"

log "Starting PostgreSQL database backup..."

mkdir -p "$BACKUPDIR/$DATE/postgres"

# Get list of non-template, non-maintenance databases
pg_databases=$(docker exec -e PGPASSWORD="$PG_PASSWORD" -i "$POSTGRES_CONTAINER" psql -U "$PG_USER" -d postgres -tAc \
    "SELECT datname FROM pg_database WHERE datistemplate = false AND datname != 'postgres';")

for db in $pg_databases; do
    log "Dumping PostgreSQL database: $db"
    docker exec -e PGPASSWORD="$PG_PASSWORD" -i "$POSTGRES_CONTAINER" pg_dump -U "$PG_USER" -d "$db" >"$BACKUPDIR/$DATE/postgres/$db.sql"
    if [ $? -eq 0 ]; then
        log "Successfully backed up database: $db"
    else
        log "ERROR: Failed to backup database: $db"
    fi
done

log "PostgreSQL backup completed."

log "Starting NGINX sites backup..."

#-- Copy NGINX sites --#
for nginx_item in /usr/share/nginx/*; do
    if [[ -d "$nginx_item" ]] && [[ ! "$nginx_item" =~ html$ ]] && [[ ! "$nginx_item" =~ modules$ ]]; then
        log "Copying NGINX site: $nginx_item"
        cp -rf "$nginx_item" "$BACKUPDIR/$DATE"
    fi
done

#-- Copy NGINX sites configurations --#
log "Copying NGINX configurations..."
cp -rf /etc/nginx/conf.d/* $BACKUPDIR/"$DATE"
log "NGINX backup completed."

#-- Compress the folder that contains the databases --#
log "Compressing backup files..."
cd $BACKUPDIR || exit
# Use tar with options to handle file changes gracefully
$TAR --ignore-failed-read --warning=no-file-changed -cjf "$DATE".tar.bz2 "$DATE"
if [ $? -eq 0 ]; then
    log "Successfully created backup archive: $DATE.tar.bz2"
    rm -rf "$DATE"
    log "Removed temporary backup directory"
else
    log "ERROR: Failed to create backup archive"
fi

#-- Delete files and directories at least 30 days old --#
log "Cleaning up old backup files (30-day retention)..."
find "$BACKUPDIR" -maxdepth 1 -type f -name "*.tar.bz2" -mtime +29 -delete
find "$BACKUPDIR" -maxdepth 1 -type d -name "*-*-*" -mtime +29 -exec rm -rf {} \;

log "Backup process completed successfully."

# Uncomment for DEBUG -- START
#) 2>&1 | tee /var/log/debug.log
# Uncomment for DEBUG -- END

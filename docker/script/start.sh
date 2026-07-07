#!/bin/bash
set -e

SENTINEL=/var/www/html/.initialized
BACKUP_DIR=/var/www/html/runtime-backup

is_initialized() {
  [[ -f /var/www/MintHCM/.htaccess ]] \
    && [[ -f /var/www/MintHCM/legacy/config.php ]] \
    && [[ -f /var/www/MintHCM/api/configs/private.key ]] \
    && [[ -f /var/www/MintHCM/api/configs/public.key ]] \
    && [[ -f /var/www/MintHCM/api/configs/mint/config_override.php ]]
}

write_runtime_htaccess() {
  cp /var/www/MintHCM/legacy/MintCLI/src/Assets/.htaccess /var/www/MintHCM/.htaccess
  sed -i "s#__BASE_PATH__#/#g" /var/www/MintHCM/.htaccess
  sed -i '/RewriteBase \//a\\n    RewriteCond %{REQUEST_FILENAME} -f\n    RewriteRule ^ - [L]\n    RewriteCond %{REQUEST_FILENAME} -d\n    RewriteRule ^ - [L]' /var/www/MintHCM/.htaccess
  sed -i '/RewriteRule \^legacy\/(.*?)\$ legacy\/index.php\/\$1 \[L\]/i\    RewriteRule ^legacy/index.php$ - [L]' /var/www/MintHCM/.htaccess
  sed -i '/RewriteRule \.\* index.html \[L\]/i\    RewriteRule ^index\\.html$ - [L]' /var/www/MintHCM/.htaccess
  chown www-data:www-data /var/www/MintHCM/.htaccess
  chmod 664 /var/www/MintHCM/.htaccess
}

restore_runtime_config() {
  if [[ -d "$BACKUP_DIR" ]]; then
    mkdir -p /var/www/MintHCM/legacy /var/www/MintHCM/api/configs/mint
    [[ -f "$BACKUP_DIR/.htaccess" ]] && cp "$BACKUP_DIR/.htaccess" /var/www/MintHCM/.htaccess
    [[ -f "$BACKUP_DIR/legacy/config.php" ]] && cp "$BACKUP_DIR/legacy/config.php" /var/www/MintHCM/legacy/config.php
    [[ -f "$BACKUP_DIR/api/configs/private.key" ]] && cp "$BACKUP_DIR/api/configs/private.key" /var/www/MintHCM/api/configs/private.key
    [[ -f "$BACKUP_DIR/api/configs/public.key" ]] && cp "$BACKUP_DIR/api/configs/public.key" /var/www/MintHCM/api/configs/public.key
    [[ -f "$BACKUP_DIR/api/configs/mint/config_override.php" ]] && cp "$BACKUP_DIR/api/configs/mint/config_override.php" /var/www/MintHCM/api/configs/mint/config_override.php
    chown www-data:www-data /var/www/MintHCM/.htaccess /var/www/MintHCM/legacy/config.php /var/www/MintHCM/api/configs/private.key /var/www/MintHCM/api/configs/public.key /var/www/MintHCM/api/configs/mint/config_override.php 2>/dev/null || true
    chmod 600 /var/www/MintHCM/api/configs/private.key /var/www/MintHCM/api/configs/public.key 2>/dev/null || true
  fi
  if [[ -f /var/www/MintHCM/.htaccess ]] && grep -q 'install/index.php' /var/www/MintHCM/.htaccess; then
    write_runtime_htaccess
  fi
}

persist_runtime_config() {
  mkdir -p "$BACKUP_DIR/legacy" "$BACKUP_DIR/api/configs/mint"
  cp /var/www/MintHCM/.htaccess "$BACKUP_DIR/.htaccess"
  cp /var/www/MintHCM/legacy/config.php "$BACKUP_DIR/legacy/config.php"
  cp /var/www/MintHCM/api/configs/private.key "$BACKUP_DIR/api/configs/private.key"
  cp /var/www/MintHCM/api/configs/public.key "$BACKUP_DIR/api/configs/public.key"
  cp /var/www/MintHCM/api/configs/mint/config_override.php "$BACKUP_DIR/api/configs/mint/config_override.php"
  chmod 600 "$BACKUP_DIR/api/configs/private.key" "$BACKUP_DIR/api/configs/public.key" 2>/dev/null || true
}

start_services() {
  chmod 600 /var/www/MintHCM/api/configs/private.key /var/www/MintHCM/api/configs/public.key 2>/dev/null || true
  service cron start
  rm -f /var/run/apache2/apache2.pid
  exec apache2ctl -D FOREGROUND
}

restore_runtime_config

if is_initialized; then
  persist_runtime_config
  start_services
else
  php /var/www/script/generate_config.php
  chown www-data:www-data /var/www/MintHCM
  chown -R www-data:www-data /var/www/MintHCM/api/configs /var/www/MintHCM/legacy/cache /var/www/MintHCM/legacy/custom /var/www/MintHCM/legacy/data /var/www/MintHCM/legacy/modules /var/www/MintHCM/legacy/themes /var/www/MintHCM/legacy/upload
  chmod -R 775 /var/www/MintHCM/api/configs /var/www/MintHCM/legacy/cache /var/www/MintHCM/legacy/custom /var/www/MintHCM/legacy/data /var/www/MintHCM/legacy/modules /var/www/MintHCM/legacy/themes /var/www/MintHCM/legacy/upload
 
  # Check if the config_si.php file was generated
  if [[ ! -f /var/www/MintHCM/configMint4 ]]; then
    printf "Error: Failed to generate configMint4 - please check the configuration\n"
    exit 1
  fi

  service apache2 start

  # Make the MintHCM installation request
  printf "Starting MintHCM installation...\n"
  su -s /bin/bash -c 'php /var/www/MintHCM/MintCLI install < /var/www/MintHCM/configMint4' www-data

# Check the exit code
  if [[ $? -ne 0 ]]; then
    printf "Error: MintHCM installation failed - please check logs\n"
  else
    printf "MintHCM installation completed!\n"
    chmod 600 /var/www/MintHCM/api/configs/private.key /var/www/MintHCM/api/configs/public.key 2>/dev/null || true
    persist_runtime_config
    #add cron and start service
    printf "*    *    *    *    *     cd /var/www/MintHCM/legacy; php -f cron.php > /dev/null 2>&1" > /var/spool/cron/crontabs/www-data
    touch "$SENTINEL"
    start_services
  fi
fi

#!/system/bin/sh
# Magisk service.d entry point; the supervisor owns the per-boot lock and rollback flag.
/system/bin/sh /data/local/gabagool/supervisor.sh >> /data/local/gabagool/logs/supervisor.log 2>&1
exit 0

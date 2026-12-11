#!/system/bin/sh
# GabagoolOS hosted autostart (Magisk late_start service.d hook)
/system/bin/sh /data/local/gabagool/autostart.sh >> /data/local/gabagool/logs/autostart.hook.log 2>&1
exit 0

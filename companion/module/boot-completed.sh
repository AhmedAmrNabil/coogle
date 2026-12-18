#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/features.sh"
load_features "$MODDIR/applied-features.conf"
if [ "$hey" = 1 ] && [ ! -f "$MODDIR/component-error" ]; then
    if [ "$dsp" = 0 ]; then
        for package in com.android.hotwordenrollment.xgoogle com.android.hotwordenrollment.okgoogle; do
            pm list packages -d 2>/dev/null | grep -qx "package:$package" || \
                pm disable-user --user 0 "$package" > /dev/null 2>&1
        done
    else
        for package in com.android.hotwordenrollment.xgoogle com.android.hotwordenrollment.okgoogle; do
            pm list packages -d 2>/dev/null | grep -qx "package:$package" && \
                pm enable --user 0 "$package" > /dev/null 2>&1
        done
    fi
    sleep 30
    # Binder shell commands require pipe FDs rather than module-directory FDs.
    /system/bin/sh "$MODDIR/setup.sh" 2>&1 | cat > /dev/null
fi
/system/bin/sh "$MODDIR/status.sh" > /dev/null 2>&1

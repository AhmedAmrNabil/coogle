#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/features.sh"
load_features "$MODDIR/applied-features.conf"

reconcile_play_store() {
    local pkg_info
    pkg_info=$(dumpsys -t 10 package com.android.vending 2>/dev/null)
    if ! printf '%s\n' "$pkg_info" | grep -qE 'codePath=/product/priv-app/GooglePlayServicesUpdater|versionName=22\.7\.54-23'; then
        echo "ok" > "$MODDIR/playstore-state"
        return 0
    fi
    local best="" best_size=0 cand sz
    for cand in /data/app/*/com.android.vending-*/base.apk /data/app/~~*/com.android.vending-*/base.apk; do
        [ -f "$cand" ] || continue
        sz=$(wc -c < "$cand" 2>/dev/null)
        case "$sz" in ''|*[!0-9]*) continue ;; esac
        if [ "$sz" -gt "$best_size" ]; then
            best="$cand"
            best_size="$sz"
        fi
    done
    if [ -z "$best" ] || [ "$best_size" -lt 100000 ]; then
        echo "no-data-apk" > "$MODDIR/playstore-state"
        return 0
    fi
    local app_dir="${best%/*}"
    local has_splits=0
    for sp in "$app_dir"/split_*.apk; do
        [ -f "$sp" ] && { has_splits=1; break; }
    done
    if [ "$has_splits" = 1 ]; then
        local sid
        sid=$(pm install-create -r -d 2>/dev/null | sed -n 's/.*\[\([0-9]*\)\].*/\1/p')
        if [ -n "$sid" ]; then
            local ok=1 idx=0 apk
            for apk in "$best" "$app_dir"/split_*.apk; do
                [ -f "$apk" ] || continue
                sz=$(wc -c < "$apk" 2>/dev/null)
                if ! cat "$apk" | pm install-write -S "$sz" "$sid" "pkg_$idx.apk" - >/dev/null 2>&1; then
                    ok=0; break
                fi
                idx=$((idx + 1))
            done
            if [ "$ok" = 1 ] && pm install-commit "$sid" >/dev/null 2>&1; then
                echo "restored-splits" > "$MODDIR/playstore-state"
                return 0
            fi
            pm install-abandon "$sid" >/dev/null 2>&1
        fi
    else
        if cat "$best" | pm install -r -d -S "$best_size" >/dev/null 2>&1; then
            echo "restored-base" > "$MODDIR/playstore-state"
            return 0
        fi
    fi
    echo "install-failed" > "$MODDIR/playstore-state"
}

reconcile_play_store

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

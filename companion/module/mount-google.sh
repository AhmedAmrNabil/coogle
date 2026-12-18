#!/system/bin/sh
# Reconcile systemized priv-app directories before the selected metamodule mounts them.
prepare_privapp_dir() {
    app_dir=$1; nomount_active=$2
    [ -d "$app_dir" ] || return 1
    if [ "$nomount_active" = 1 ]; then
        rm -f "$app_dir/.replace"
    else
        : > "$app_dir/.replace"
    fi
}
prepare_google_mount() {
    local google_dir="$1/system/priv-app/GoogleQuickSearchBox" auto_dir="$1/system/priv-app/AndroidAuto"
    local asi_dir="$1/system/priv-app/AndroidSystemIntelligence" pcs_dir="$1/system/priv-app/PrivateComputeServices"
    local backend nomount_active=0
    has_apk_set "$google_dir" "$1/google-staged-info" || return 1
    if [ -d "$auto_dir" ]; then
        has_auto_payload "$1" "$1/auto-staged-info" || return 1
    fi
    if [ -d "$asi_dir" ] || [ -d "$pcs_dir" ]; then
        has_caption_payload "$1" "$1/asi-staged-info" "$1/pcs-staged-info" || return 1
    fi
    backend=$(readlink -f /data/adb/metamodule 2>/dev/null)
    # NoMount can load its driver later in metamount.sh; version probing is too early here.
    if [ -f "$backend/module.prop" ] && grep -q '^id=nomount$' "$backend/module.prop" &&
       [ ! -f "$backend/disable" ] && [ ! -f "$backend/remove" ] &&
       [ ! -f /data/adb/nomount/disable ]; then
        nomount_active=1
    fi
    prepare_privapp_dir "$google_dir" "$nomount_active" || return 1
    if [ -d "$auto_dir" ]; then
        prepare_privapp_dir "$auto_dir" "$nomount_active" || return 1
    fi
    if [ -d "$asi_dir" ]; then
        prepare_privapp_dir "$asi_dir" "$nomount_active" || return 1
    fi
    if [ -d "$pcs_dir" ]; then
        prepare_privapp_dir "$pcs_dir" "$nomount_active" || return 1
    fi
}

# Overlay the full Play Store APK over the ~25 KB stub when /product/priv-app is mounted,
# so PackageManager does not drop the /data/app update during boot/rescan.
# Must be called from post-fs-data.sh (not customize.sh) so we never create $MODPATH/product
# before KernelSU moves system/product -> ../product.
prepare_play_store_mount() {
    local moddir="$1"
    local stub="/product/priv-app/GooglePlayServicesUpdater/GooglePlayServicesUpdater.apk"
    local target_dir="$moddir/system/product/priv-app/GooglePlayServicesUpdater"
    local target_apk="$target_dir/GooglePlayServicesUpdater.apk"
    [ -f "$stub" ] || return 0
    local stub_size
    stub_size=$(wc -c < "$stub" 2>/dev/null)
    case "$stub_size" in ''|*[!0-9]*) return 0 ;; esac
    [ "$stub_size" -lt 100000 ] || return 0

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
    [ -n "$best" ] && [ "$best_size" -ge 100000 ] || return 0

    if [ -f "$target_apk" ]; then
        local cur_size
        cur_size=$(wc -c < "$target_apk" 2>/dev/null)
        [ "$cur_size" = "$best_size" ] && return 0
    fi

    mkdir -p "$target_dir" || return 0
    if cp -f "$best" "$target_apk.tmp" 2>/dev/null && chmod 0644 "$target_apk.tmp" && mv -f "$target_apk.tmp" "$target_apk"; then
        local src_dir="${best%/*}"
        if [ -d "$src_dir/lib" ]; then
            rm -rf "$target_dir/lib"
            cp -af "$src_dir/lib" "$target_dir/lib" 2>/dev/null
            chmod -R u=rwX,go=rX "$target_dir/lib" 2>/dev/null
        fi
        chmod 0755 "$target_dir" 2>/dev/null
        chcon --reference="$stub" "$target_apk" 2>/dev/null || true
    else
        rm -f "$target_apk.tmp"
    fi
}

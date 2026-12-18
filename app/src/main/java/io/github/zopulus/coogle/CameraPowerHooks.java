package io.github.zopulus.coogle;

import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.UserHandle;
import android.provider.MediaStore;
import java.lang.reflect.Field;
import java.lang.reflect.Method;

/**
 * Power-key double press: replaces the OEM wallet quick launch with launching the camera.
 *
 * <p>Intercepts {@code OplusWalletController} in {@code system_server} so double-pressing the
 * power button launches the secure camera when the keyguard is locked or the standard camera
 * when unlocked, without requiring the OEM wallet or Cards shortcut toggle to be enabled.</p>
 */
final class CameraPowerHooks {
    private static final String WALLET_CONTROLLER =
            "com.android.server.policy.OplusWalletController";

    private CameraPowerHooks() { }

    static void install(HookInstaller hooks, ClassLoader loader) {
        hooks.runAtomic("Double-press power camera hook unavailable", () -> {
            Class<?> controller = Class.forName(WALLET_CONTROLLER, true, loader);
            Method startWallet = controller.getDeclaredMethod("startWallet", boolean.class);
            Field contextField = controller.getDeclaredField("mContext");
            contextField.setAccessible(true);
            Method getSwitchState = controller.getDeclaredMethod("getWalletSwitchState");
            Method isQuickLaunch = controller.getDeclaredMethod("isQuickLaunchSupport");

            hooks.install(startWallet, chain -> {
                if (!FeatureConfig.enabled(FeaturePolicy.DOUBLE_PRESS_CAMERA)) {
                    return chain.proceed();
                }
                if (launchCamera(hooks, chain.getThisObject(), contextField)) {
                    return null;
                }
                // Never leave the gesture unanswered: fall back to the OEM wallet.
                return chain.proceed();
            });
            hooks.install(getSwitchState, chain -> {
                if (FeatureConfig.enabled(FeaturePolicy.DOUBLE_PRESS_CAMERA)) {
                    return 1;
                }
                return chain.proceed();
            });
            hooks.install(isQuickLaunch, chain -> {
                if (FeatureConfig.enabled(FeaturePolicy.DOUBLE_PRESS_CAMERA)) {
                    return true;
                }
                return chain.proceed();
            });
            hooks.info("Installed double-press power camera hooks on " + WALLET_CONTROLLER);
        });
    }

    /** @return {@code true} when the camera was asked to start */
    private static boolean launchCamera(
            HookInstaller hooks, Object controller, Field contextField) {
        try {
            Object value = contextField.get(controller);
            if (!(value instanceof Context context)) {
                hooks.info("double_press_camera_failed reason=no_context");
                return false;
            }
            KeyguardManager km = context.getSystemService(KeyguardManager.class);
            boolean locked = km != null && km.isKeyguardLocked();

            Intent intent = new Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);

            // On the lockscreen prefer the secure camera, so the gallery stays locked.
            if (locked) {
                Intent secure = new Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA_SECURE)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                                | Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS);
                if (context.getPackageManager()
                        .resolveActivity(secure, PackageManager.MATCH_DEFAULT_ONLY) != null) {
                    intent = secure;
                }
            }

            startForCurrentUser(context, intent);
            hooks.info("double_press_camera target=" + intent.getAction()
                    + " locked=" + locked + " launched=true");
            return true;
        } catch (Throwable failure) {
            hooks.error("double_press_camera_failed", failure);
            return false;
        }
    }

    /**
     * {@code Context.startActivityAsUser} is hidden API: it is reached reflectively so the activity
     * lands on the current user like the OEM call does, with the public call as fallback.
     */
    private static void startForCurrentUser(Context context, Intent intent) {
        try {
            Method startActivityAsUser =
                    Context.class.getMethod("startActivityAsUser", Intent.class, UserHandle.class);
            // UserHandle.CURRENT is hidden API as well; both are resolved by reflection.
            Object currentUser = UserHandle.class.getField("CURRENT").get(null);
            startActivityAsUser.invoke(context, intent, currentUser);
            return;
        } catch (Throwable ignored) {
            // Hidden overload unavailable: fall through to the public call.
        }
        context.startActivity(intent);
    }
}

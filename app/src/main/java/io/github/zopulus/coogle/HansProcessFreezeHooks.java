package io.github.zopulus.coogle;

import java.lang.reflect.Method;
import java.util.concurrent.atomic.AtomicBoolean;

/** Exempts the Google app from ColorOS HANS background freezing inside {@code system_server}. */
final class HansProcessFreezeHooks {
    private static final String SCENE = "com.android.server.hans.scene.HansSceneManager";
    private static final String PKG_GOOGLE = "com.google.android.googlequicksearchbox";

    private HansProcessFreezeHooks() { }

    static void install(HookInstaller hooks, ClassLoader loader) {
        hooks.runAtomic("HANS Google freeze exemption unavailable", () -> {
            Class<?> scene = HookInstaller.target(loader, SCENE);
            Class<?> pkg = HookInstaller.target(loader, "com.android.server.hans.OplusHansPackage");
            Class<?> restriction = HookInstaller.target(loader, "com.android.server.hans.OplusHansRestriction");
            Class<?> result = HookInstaller.target(loader, SCENE + "$Freezing");
            Object important = result.getField("IMPORTANT").get(null);
            Method getPackage = pkg.getMethod("getPkgName");
            Method getUid = pkg.getMethod("getUid");
            AtomicBoolean loggedOnce = new AtomicBoolean();

            installMethod(hooks, scene.getDeclaredMethod("freezeForSceneCombo", pkg, restriction),
                    getPackage, getUid, important, loggedOnce);
            installMethod(hooks, scene.getDeclaredMethod("freezeDirectlyForSceneCombo", pkg),
                    getPackage, getUid, important, loggedOnce);
        });
    }

    private static void installMethod(
            HookInstaller hooks,
            Method method,
            Method getPackage,
            Method getUid,
            Object important,
            AtomicBoolean loggedOnce) {
        hooks.install(method, chain -> {
            Object pkg = chain.getArgs().isEmpty() ? null : chain.getArgs().get(0);
            if (pkg != null && FeatureConfig.enabled(FeaturePolicy.HANS_EXEMPT)
                    && PKG_GOOGLE.equals(getPackage.invoke(pkg))) {
                if (loggedOnce.compareAndSet(false, true)) {
                    hooks.info("google_hans_scene_exempt method=" + method.getName()
                            + " uid=" + getUid.invoke(pkg));
                }
                // IMPORTANT is distinct from TRUE/HOLD: callers must not mark it frozen.
                return important;
            }
            return chain.proceed();
        });
        hooks.info("hook_installed target=" + SCENE + "." + method.getName());
    }
}

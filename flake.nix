{
  description = "Dev shell and build targets for Coogle";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/58ac2f0e900fb9d4929b18f4e4c5864aeabeb978";
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];

      perSystem =
        {
          pkgs,
          system,
          lib,
          ...
        }:
        let
          # Match these to compileSdk / buildToolsVersion in app/build.gradle
          platformVersion = "37";
          buildToolsVersion = "36.0.0";

          androidSdk =
            (pkgs.androidenv.composeAndroidPackages {
              platformVersions = [ platformVersion ];
              buildToolsVersions = [ buildToolsVersion ];
              includeEmulator = false;
              includeSources = false;
              includeSystemImages = false;
              includeNDK = false;
            }).androidsdk;

          jdk = pkgs.jdk21;
          javaHome = jdk.home;
          sdk = "${androidSdk}/libexec/android-sdk";
          aapt2 = "${sdk}/build-tools/${buildToolsVersion}/aapt2";

          # app name -> gradle task
          gradleTasks = {
            assembleDebug = ":app:assembleDebug";
            assembleRelease = ":app:assembleRelease";
            test = ":app:testDebugUnitTest";
            lint = ":app:lintDebug";
            build = "build";
            installDebug = ":app:installDebug";
          };

          mkGradleApp =
            name: task:
            let
              drv = pkgs.writeShellApplication {
                name = "gradle-${name}";
                runtimeInputs = [
                  jdk
                  androidSdk
                  pkgs.git
                ];
                text = ''
                  export ANDROID_HOME="${sdk}"
                  export ANDROID_SDK_ROOT="${sdk}"
                  export JAVA_HOME="${javaHome}"
                  if [ -f keystore/signing.env ]; then
                    # shellcheck disable=SC1091
                    source keystore/signing.env
                  fi
                  if [ -z "''${COOGLE_SIGNING_PROPERTIES:-}" ] && [ -f "$HOME/.android/debug.keystore" ]; then
                    mkdir -p build
                    cat > build/debug-signing.properties <<EOF
                  signing.storeFile=$HOME/.android/debug.keystore
                  signing.storePassword=android
                  signing.keyAlias=androiddebugkey
                  signing.keyPassword=android
                  EOF
                    export COOGLE_SIGNING_PROPERTIES=build/debug-signing.properties
                  fi
                  exec ./gradlew ${task} -Pandroid.aapt2FromMavenOverride=${aapt2} "$@"
                '';
              };
            in
            {
              type = "app";
              program = lib.getExe drv;
            };
        in
        {
          # Needed so the Android SDK license and unfree packages are accepted
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            config = {
              allowUnfree = true;
              android_sdk.accept_license = true;
            };
          };

          devShells.default = pkgs.mkShell {
            packages = [
              jdk
              androidSdk
              pkgs.jadx
              pkgs.git
              pkgs.unzip
            ];
            ANDROID_HOME = sdk;
            ANDROID_SDK_ROOT = sdk;
            JAVA_HOME = javaHome;
            GRADLE_OPTS = "-Dorg.gradle.project.android.aapt2FromMavenOverride=${aapt2}";
            shellHook = ''
              export PATH="$ANDROID_HOME/platform-tools:$PATH"
              if [ -f keystore/signing.env ]; then
                # shellcheck disable=SC1091
                source keystore/signing.env
              fi
            '';
          };

          apps = (lib.mapAttrs mkGradleApp gradleTasks) // {
            default = mkGradleApp "assembleDebug" gradleTasks.assembleDebug;
            studio = {
              type = "app";
              program = lib.getExe (
                pkgs.writeShellApplication {
                  name = "studio";
                  runtimeInputs = [
                    jdk
                    androidSdk
                    pkgs.android-studio
                  ];
                  text = ''
                    export ANDROID_HOME="${sdk}"
                    export ANDROID_SDK_ROOT="${sdk}"
                    export JAVA_HOME="${javaHome}"
                    export GRADLE_OPTS="-Dorg.gradle.project.android.aapt2FromMavenOverride=${aapt2}"
                    exec android-studio "$@"
                  '';
                }
              );
            };
          };
        };
    };
}

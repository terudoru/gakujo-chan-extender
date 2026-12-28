{
  lib,
  flutter347,
  copyDesktopItems,
  makeDesktopItem,
  glib-networking,
  libsecret,
  webkitgtk_4_1,
}:

let
  appId = "net.yoshida.morebettergakujo";
  pubspecVersion = builtins.match ".*\nversion: ([0-9.]+)\\+[0-9]+.*" (
    builtins.readFile ../pubspec.yaml
  );
  iconSizes = [ 16 32 64 128 256 512 ];
in
flutter347.buildFlutterApplication {
  pname = "morebettergakujo";
  version = builtins.head pubspecVersion;

  # Only what the Linux build reads, so editing docs or other platforms does not rebuild.
  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../pubspec.yaml
      ../pubspec.lock
      ../lib
      ../linux
      ../assets
      ../packages
      ../third_party
      ../LICENSE.md
      ../NOTICE.md
      ../macos/Runner/Assets.xcassets/AppIcon.appiconset
    ];
  };

  autoPubspecLock = ../pubspec.lock;

  # The project asks for Flutter 3.47.8, but nixpkgs stops at 3.47.4 on the 3.47
  # line (3.50 does not resolve pubspec.lock). Relax the floor for this build only.
  postPatch = ''
    substituteInPlace pubspec.yaml \
      --replace-fail 'sdk: ">=3.13.7 <4.0.0"' 'sdk: ">=3.13.3 <4.0.0"' \
      --replace-fail 'flutter: ">=3.47.8"' 'flutter: ">=3.47.4"'
  '';

  nativeBuildInputs = [ copyDesktopItems ];
  buildInputs = [
    glib-networking # TLS for the web view
    libsecret
    webkitgtk_4_1
  ];

  desktopItems = [
    (makeDesktopItem {
      name = appId;
      desktopName = "More Better Gakujo";
      comment = "Open Niigata University's student information system";
      exec = "morebettergakujo";
      icon = appId;
      categories = [ "Education" ];
      keywords = [ "Gakujo" "MBG" "Niigata University" "学情" "学務" ];
      startupWMClass = appId;
      dbusActivatable = true;
      extraConfig = {
        "Comment[ja]" = "新潟大学の学務情報システムを開きます";
        X-GNOME-UsesNotifications = "true";
      };
    })
  ];

  postInstall = ''
    ln -s morebettergakujo_flutter $out/bin/morebettergakujo

    for size in ${toString iconSizes}; do
      install -Dm644 macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png \
        $out/share/icons/hicolor/''${size}x$size/apps/${appId}.png
    done

    mkdir -p $out/share/dbus-1/services
    cat > $out/share/dbus-1/services/${appId}.service <<SERVICE
    [D-BUS Service]
    Name=${appId}
    Exec=$out/bin/morebettergakujo
    SERVICE
  '';

  meta = {
    description = "Unofficial desktop app for Niigata University's Gakujo student information system";
    homepage = "https://github.com/sonidori98/gakujo-chan-extender";
    license = lib.licenses.mit;
    mainProgram = "morebettergakujo";
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
}

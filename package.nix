{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  desktop-file-utils,
  dpkg,
  wrapGAppsHook4,
  cairo,
  gdk-pixbuf,
  glib,
  glib-networking,
  graphene,
  gst_all_1,
  gtk4,
  libadwaita,
  libgcc,
  libsoup_3,
  openssl,
  pango,
  poppler_gi,
  wayland,
  webkitgtk_6_0,
  shared-mime-info,
  tzdata,
  gnupg,
  xdg-utils,
}:

let
  release = lib.importJSON ./release.json;
  debArchitectures = {
    x86_64-linux = "amd64";
    aarch64-linux = "arm64";
  };
  arch = debArchitectures.${stdenvNoCC.hostPlatform.system};
  asset = release.assets.${arch};
  inherit (release) version;
in
assert builtins.match "[0-9]+[.][0-9]+[.][0-9]+" version != null;
assert builtins.match "[1-9][0-9]*" asset.revision != null;
assert builtins.match "[0-9a-f]{64}" asset.sha256 != null;
stdenvNoCC.mkDerivation {
  pname = "hylki";
  inherit version;

  src = fetchurl {
    url = "https://github.com/hyprlab/hylki/releases/download/v${version}/hylki_${version}-${asset.revision}_${arch}.deb";
    inherit (asset) sha256;
  };

  nativeBuildInputs = [
    autoPatchelfHook
    desktop-file-utils
    dpkg
    wrapGAppsHook4
  ];

  buildInputs = [
    cairo
    gdk-pixbuf
    glib
    glib-networking
    graphene
    gtk4
    libadwaita
    libgcc
    libsoup_3
    openssl
    pango
    poppler_gi
    wayland
    webkitgtk_6_0
    # Hylki loads playbin at runtime, so the wrapper must expose the plugins.
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
  ];

  unpackPhase = ''
    runHook preUnpack
    test "$(dpkg-deb --field "$src" Package)" = hylki
    test "$(dpkg-deb --field "$src" Version)" = '${version}-${asset.revision}'
    test "$(dpkg-deb --field "$src" Architecture)" = '${arch}'
    dpkg-deb --extract "$src" .
    runHook postUnpack
  '';

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    app_id=co.hyprlab.Hylki

    # The DEB includes APT configuration, which is not part of the application.
    install -Dm755 usr/bin/hylki "$out/bin/hylki"
    shopt -s nullglob
    for file in \
      "usr/share/applications/$app_id.desktop" \
      "usr/share/metainfo/$app_id.metainfo.xml" \
      usr/share/icons/hicolor/*/apps/"$app_id".{png,svg} \
      usr/share/icons/hicolor/*/apps/"$app_id-symbolic.svg" \
      usr/share/locale/*/LC_MESSAGES/hylki.mo \
      usr/share/doc/hylki/copyright; do
      install -Dm644 "$file" "$out/''${file#usr/}"
    done
    shopt -u nullglob
    desktop-file-validate "$out/share/applications/$app_id.desktop"
    runHook postInstall
  '';

  preFixup = ''
    gappsWrapperArgs+=(--prefix XDG_DATA_DIRS : ${shared-mime-info}/share)
    gappsWrapperArgs+=(--set-default TZDIR ${tzdata}/share/zoneinfo)
    gappsWrapperArgs+=(--prefix PATH : ${
      lib.makeBinPath [
        gnupg
        xdg-utils
      ]
    })
  '';

  meta = {
    description = "Clean, fast GNOME-native email client";
    homepage = "https://hylki.hyprlab.co";
    license = lib.licenses.agpl3Plus;
    mainProgram = "hylki";
    platforms = builtins.attrNames debArchitectures;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

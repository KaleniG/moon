{ lib
, stdenv
, makeWrapper
, makeDesktopItem
, copyDesktopItems
, winePackages
  # Not called "wine", or callPackage would fill in the stable 11.0.
, winePackage ? (if lib.versionAtLeast winePackages.stable.version "11.21" then winePackages.stable else winePackages.unstable)
, coreutils
, findutils
, gnugrep
, gnused
, libx11
, libxrandr
, libnotify
, p7zip
, util-linux
, xdotool
, fluidsynth
, soundfont-generaluser-gs
  # Where the game is kept, e.g. "$HOME/Games/MOON".
  # null: ~/.local/share/moon
, gameFolder ? null
}:

let
  wrapperArgs = [
    "--set" "MOON_PACKAGED" "1"
    "--prefix" "PATH" ":" (lib.makeBinPath [
      winePackage coreutils findutils gnugrep gnused libnotify p7zip util-linux xdotool fluidsynth
    ])
  ] ++ lib.optionals (gameFolder != null) [
    # Double quotes, so that $HOME in it works.
    "--run" ''export MOON_DIR="''${MOON_DIR:-${gameFolder}}"''
  ];
in
stdenv.mkDerivation {
  pname = "moon";
  version = "1.0.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [ ./moon ./icon.png ./bars.c ./cover.c ];
  };

  nativeBuildInputs = [ makeWrapper copyDesktopItems ];
  buildInputs = [ libx11 libxrandr ];
  dontConfigure = true;
  buildPhase = ''
    runHook preBuild
    $CC -O2 -Wall -Wextra -o bars bars.c -lX11
    $CC -O2 -Wall -Wextra -o cover cover.c -lX11 -lXrandr
    runHook postBuild
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "moon";
      desktopName = "M.O.O.N.";
      comment = "A robot explores the moon";
      exec = "moon";
      icon = "moon";
      categories = [ "Game" ];
      startupWMClass = "m.o.o.n..exe";
    })
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 moon $out/bin/moon
    install -Dm644 icon.png $out/share/icons/hicolor/256x256/apps/moon.png
    install -Dm755 bars $out/libexec/moon/bars
    install -Dm755 cover $out/libexec/moon/cover
    runHook postInstall
  '';

  postFixup = ''
    wrapProgram $out/bin/moon ${lib.escapeShellArgs wrapperArgs} --set MOON_BARS $out/libexec/moon/bars --set MOON_COVER $out/libexec/moon/cover --set MOON_SOUNDFONT ${soundfont-generaluser-gs}/share/soundfonts/GeneralUser-GS.sf2
  '';

  meta = {
    description = "Setup and launcher for M.O.O.N. (2007) with Wine; the game itself is not included";
    homepage = "https://github.com/KaleniG/moon";
    license = lib.licenses.mit;
    mainProgram = "moon";
    platforms = [ "x86_64-linux" ];
  };
}

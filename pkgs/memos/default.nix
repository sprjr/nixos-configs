{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  version = "26.11.3";
in
stdenvNoCC.mkDerivation {
  pname = "memos";
  inherit version;

  src = fetchurl {
    url = "https://github.com/usememos/memos/releases/download/${version}/memos_${version}_linux_amd64.tar.gz";
    hash = "sha256-lx9oouzVq5ekLQWN7siy6RpS60PefTEosWt7BPpbVZA=";
  };

  sourceRoot = ".";
  dontStrip = true;

  installPhase = ''
    install -Dm755 memos $out/bin/memos
  '';

  doCheck = true;
  checkPhase = ''
    test "$(./memos --version)" = "${version}"
  '';

  meta = {
    description = "Privacy-first, lightweight note-taking server";
    homepage = "https://usememos.com";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "memos";
    platforms = [ "x86_64-linux" ];
  };
}

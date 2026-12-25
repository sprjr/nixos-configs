{
  lib,
  stdenvNoCC,
  fetchurl,
  version ? "1.28.0",
}:

stdenvNoCC.mkDerivation {
  pname = "opentodo-cli";
  inherit version;

  src = fetchurl {
    url = "https://github.com/OpenTodoApp/OpenTodo/releases/download/v${version}/ot-linux-amd64";
    hash = "sha256-8cCQ8SKmwgXIfTmicZN3PlzUkqyBY10MOX+wr+9vA+E=";
  };

  dontUnpack = true;

  installPhase = ''
    install -Dm755 $src $out/bin/ot
  '';

  doCheck = true;
  checkPhase = ''
    test "$($out/bin/ot --version)" = "ot v${version}"
  '';

  meta = {
    description = "OpenTodo command-line client and stdio MCP bridge";
    homepage = "https://open-todo.app";
    license = lib.licenses.agpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "ot";
    platforms = [ "x86_64-linux" ];
  };
}

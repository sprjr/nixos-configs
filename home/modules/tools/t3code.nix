{
  config,
  lib,
  pkgs,
  ...
}:

{
  programs.t3code = {
    enable = true;
    userSettings = {
      textGenerators.ollama = {
        kind = "openaiCompatible";
        label = "Ollama (badgey)";
        baseUrl = "http://badgey:11434/v1";
        # T3 requires a non-empty key; local Ollama ignores it.
        apiKey = "ollama";
        enabled = true;
      };
    };
  };
}

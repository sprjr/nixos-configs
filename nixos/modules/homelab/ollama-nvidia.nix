{
  config,
  pkgs,
  lib,
  ...
}:

{
  services.ollama = {
    package = pkgs.ollama-cuda;
    enable = true;
    host = "127.0.0.1";
    loadModels = [
      "qwen3.5:35b"
      "qwen3.5:9b"
    ];
    environmentVariables = {
      OLLAMA_FLASH_ATTENTION = "1";
      OLLAMA_NUM_GPU = "999";
      OLLAMA_GPU_OVERHEAD = "0";
      OLLAMA_NEW_ENGINE = "1";
      OLLAMA_CONTEXT_LENGTH = "16384";
      CUDA_VISIBLE_DEVICES = "0";
    };
  };
}

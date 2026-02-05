FROM ubuntu:22.04

# basic dependencies
RUN apt-get update && apt-get install -y curl zstd lshw

# install ollama
RUN curl -fsSL https://ollama.com/install.sh | sh

USER root

WORKDIR /workspace
COPY entrypoint.sh /workspace/entrypoint.sh

ENV OLLAMA_MODELS=/models

RUN chmod -R 777 /workspace

ENTRYPOINT ["/workspace/entrypoint.sh"]
CMD ["/bin/bash"]

# docker build -t localllm:latest .

# docker run -it --name localllm -v /path/to/ollama/models:/models localllm:latest

# usually:
# docker run -it --name localllm -v ~/.ollama/models/:/models localllm:latest

# docker run -it --name localllm -v /mnt/windows-d/Coding/HomeServer/Data/Models/ollama/:/models localllm:latest



FROM python:3.10-slim

# Get basic dependencies
RUN apt-get update && apt-get install -y curl zstd lshw

# install ollama
RUN curl -fsSL https://ollama.com/install.sh | sh

USER root

WORKDIR /workspace
COPY backend_requirements.txt /workspace/backend_requirements.txt

# Set up venv and install packages
RUN python -m venv /workspace/venv
RUN /workspace/venv/bin/pip install --upgrade pip setuptools wheel
RUN /workspace/venv/bin/pip install -r /workspace/backend_requirements.txt

# Set ollama models location (this is where you mount an external drive to)
ENV OLLAMA_MODELS=/models

# copy code and entrypoint
COPY src /workspace/src
COPY entrypoint.sh /workspace/entrypoint.sh
RUN chmod -R 777 /workspace

ENTRYPOINT ["/workspace/entrypoint.sh"]
CMD ["/bin/bash"]

# docker build -t localllm:latest .

# docker run -d --gpus all -p host_port:8000 --name localllm -v /path/to/ollama/models:/models localllm:latest

# usually:
# docker run -d --gpus all -p 8000:8000 --name localllm -v ~/.ollama/models/:/models localllm:latest

# docker run -d --gpus all -p 8000:8000 --name localllm -v /mnt/windows-d/Coding/HomeServer/Data/Models/ollama/:/models -v /mnt/windows-d/Coding/HomeServer/Data/Sessions/:/sessions localllm:latest



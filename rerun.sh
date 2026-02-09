#!/usr/bin/env bash
set -e  # stop on first error

CONTAINER="localllm"
IMAGE="localllm:latest"

echo "Stopping container (if running)..."
docker stop $CONTAINER 2>/dev/null || true

echo "Removing container (if exists)..."
docker rm $CONTAINER 2>/dev/null || true

echo "Building image..."
docker build -t $IMAGE .

echo "Starting container..."
docker run -d \
  --gpus all \
  -p 8000:8000 \
  --name $CONTAINER \
  -v /mnt/windows-d/Coding/HomeServer/Data/Models/ollama/:/models \
  -v /mnt/windows-d/Coding/HomeServer/Data/Sessions/:/sessions \
  $IMAGE

echo "Done."


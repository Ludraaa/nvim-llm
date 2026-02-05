#!/usr/bin/env bash
set -e

echo "Starting Ollama server..."
nohup ollama serve > /workspace/ollama.log 2>&1 &

sleep 2

echo "Ollama server started."
exec "$@"


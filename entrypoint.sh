#!/usr/bin/env bash
set -e

echo "Starting Ollama server..."
nohup ollama serve > /workspace/ollama.log 2>&1 &

sleep 2

echo "Ollama server started."

source /workspace/venv/bin/activate
echo "Venv activated."

exec uvicorn src.main:app --host 0.0.0.0 --port 8000


from fastapi import APIRouter, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
import requests
import subprocess
from ollama import chat

import json

OLLAMA_URL = "http://localhost:11434"

router = APIRouter()

@router.get("/health")
def ollama_health():
    """Check if Ollama server is reachable."""
    try:
        r = requests.get(f"{OLLAMA_URL}/api/tags", timeout=5)
        return {"ollama_reachable": r.status_code == 200}
    except Exception as e:
        return {"ollama_reachable": False, "error": str(e)}

@router.get("/list")
def ollama_list():
    """Return list of available models."""
    try:
        r = requests.get(f"{OLLAMA_URL}/api/tags", timeout=5)

        ret = {}
        for model in r.json().get("models", []):
            model_info = {}

            model_info["DiskSize"] = f"{(model['size'] / 1e9):.2f}GB"
            model_info["ParameterCount"] = model["details"]["parameter_size"]

            ret[model["name"]] = model_info
        
        return ret
    except Exception as e:
        return {"error": str(e)}

class TestResults(BaseModel):
    time:str

@router.post("/test")
def ollama_test():
    """Run a quick generation test."""

    response = chat(
        model="mistral",
        messages=[{"role":"user", "content":"This is a simple availability test. Return the current time as a string. Do not output anything else."}],
        format=TestResults.model_json_schema(),
    )

    result = TestResults.model_validate_json(response.message.content)
    return result


@router.get("/pull/{model_name}")
def ollama_pull(model_name:str):
    """Pull a model from the web using ollama"""

    def stream():
        # Pull the model using ollama cli
        process = subprocess.Popen(
            ["ollama", "pull", model_name],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
        )

        for line in process.stdout:
            yield f"data: {line.rstrip()}\n\n"
        process.wait()
        yield f"data: Process finished with exit code {process.returncode}\n\n"

    return StreamingResponse(stream(), media_type="text/event-stream")


@router.delete("/delete/{model_name}")
def ollama_delete(model_name: str):
    """Delete a local Ollama model"""

    def stream():
        process = subprocess.Popen(
            ["ollama", "rm", model_name],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
        )

        if process.stdout is None:
            yield "data: Failed to capture process output\n\n"
            return

        for line in iter(process.stdout.readline, ''):
            yield f"data: {line.rstrip()}\n\n"

        process.stdout.close()
        process.wait()

        yield f"data: Process finished with exit code {process.returncode}\n\n"

    return StreamingResponse(stream(), media_type="text/event-stream")


import typer
import requests
import json
import time

API_URL = "http://localhost:8000"

app = typer.Typer(help="Local LLM CLI")

ollama_app = typer.Typer(help="Basic commands")
app.add_typer(ollama_app, name="ollama")  # subcommand group

@app.command()
def health():
    """Check if the python backend is alive"""
    r = requests.get(f"{API_URL}/health")
    print(r.json())

@ollama_app.command("health")
def ollama_health():
    """Check if ollama server is reachable"""
    r = requests.get(f"{API_URL}/ollama/health")
    print(r.json())

@ollama_app.command("list")
def ollama_list():
    """Returns a list of all locally installed models"""
    r = requests.get(f"{API_URL}/ollama/list")
    print(json.dumps(r.json(), indent=2))

@ollama_app.command("test")
def ollama_test():
    """Run a quick generation test using the standard mistral7b model. This may take some time to load."""

    print("This could take a moment if mistral is not currently loaded.")

    start = time.time()

    r = requests.post(f"{API_URL}/ollama/test")
    print(r.json())

    end = time.time()

    print(f"Generation took {end-start} seconds.")
    print("Try rerunning this command to see the speed without the loading time.")

@ollama_app.command("pull")
def ollama_pull(model_name:str):
    """Pull a model from the web using ollama cli"""
    with requests.get(f"{API_URL}/ollama/pull/{model_name}", stream=True) as r:
        for line in r.iter_lines():
            if line:
                print(line.decode())

if __name__ == "__main__":
    app()


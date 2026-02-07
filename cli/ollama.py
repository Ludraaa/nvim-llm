import typer
import requests
import json
import time

API_URL = "http://localhost:8000"

ollama_app = typer.Typer(help="Basic ollama related commands")

@ollama_app.callback(invoke_without_command=True)
def main(ctx: typer.Context):
    if ctx.invoked_subcommand is None:
        typer.echo(ctx.get_help())

@ollama_app.command("health")
def ollama_health():
    """Check if ollama server is reachable"""
    r = requests.get(f"{API_URL}/ollama/health")
    print(r.json())

@ollama_app.command("list")
def ollama_list():
    """Returns a list of all locally installed models"""
    r = requests.get(f"{API_URL}/ollama/list")
    models = r.json()

    table = f"{'#':<5}{'MODEL':<30}{'DISK SIZE':>20}{'PARAMETERS':>20}"
    table += "\n"
    num = 0
    for model_name, model_data in models.items():
        num += 1
        table += f"{num:<5}{model_name:<30}{model_data['DiskSize']:>20}{model_data['ParameterCount']:>20}"
        table += "\n"

    print(table)
    return models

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



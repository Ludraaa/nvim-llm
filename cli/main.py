import typer
import requests
import json
import time

# other submodules
from .ollama import ollama_app
from .chat import start_chat

API_URL = "http://localhost:8000"

app = typer.Typer(help="Local LLM CLI")

app.add_typer(ollama_app, name="ollama")

@app.command("health")
def health():
    """Check if the python backend is alive"""
    r = requests.get(f"{API_URL}/health")
    print(r.json())

@app.callback(invoke_without_command=True)
def main(ctx: typer.Context):
    if ctx.invoked_subcommand is None:
        typer.echo(ctx.get_help())

@app.command("chat")
def chat():
    """Starts the interactive chat UI"""
    start_chat()


if __name__ == "__main__":
    app()


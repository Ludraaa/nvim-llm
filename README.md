[![Review Assignment Due Date](https://classroom.github.com/assets/deadline-readme-button-22041afd0340ce965d47ae6ef1cefeee28c7c493a6346c4f15d667ab976d596c.svg)](https://classroom.github.com/a/nkxJlVK3)

## What is this?
Description goes here.

## Setup

### Docker container


```bash
docker build -t localllm:latest .

# usually:
mkdir sessions
docker run -d --gpus all -p 8000:8000 --name localllm -v ~/.ollama/models/:/models localllm:latest -v sessions:/sessions

# general form:
docker run -d --gpus all -p host_port:8000 --name localllm -v /path/to/ollama/models:/models localllm:latest -v /path/to/sessions/folder:/sessions
```

### Install the CLI tool

First, create a new venv for this and install the required dependencies:

```bash
python -m venv venv
source venv/bin/activate
pip install --upgrade pip setuptools wheel
pip install -r requirements.txt
```
You can now intall the CLI tool:
```bash
pip install -e .
```

## Usage

You should now have access to the command line tool `lm`.

Verify by doing:
```bash
lm --help
```
This should show all related commands and options. You can then show the usage of certain commands in detail by doing for example:

```bash
lm ollama --help
```

[![Review Assignment Due Date](https://classroom.github.com/assets/deadline-readme-button-22041afd0340ce965d47ae6ef1cefeee28c7c493a6346c4f15d667ab976d596c.svg)](https://classroom.github.com/a/nkxJlVK3)

## What is this?

This is a project that combines Docker, OLLAMA backend, and an Astrovim plugin for Neovim (NVIM). The main goal is to create a local AI assistant integrated directly into your coding environment. With this setup, you can run OLLAMA through Docker locally, allowing it to function as an always-available language model within your NVIM editor.
 
To get started, follow the provided instructions for setting up the Docker container and installing the plugin.  
The Astrovim plugin allows users to open a side panel within their NVIM editor, enabling seamless interaction between the user and their integrated AI assistant. This brings efficiency and convenience to developers looking to level up their coding environment.


## Setup

```bash
# Clone this repository somewhere
git clone https://github.com/freiburg-missing-semester-course/project-Ludraaa.git
cd project-Ludraaa/
```

### Docker container
This setup requires docker.

To install Docker, search for and follow the instructions based on the platform you are using.

```bash
docker build -t localllm:latest .

# in most cases:
mkdir sessions
docker run -d --gpus all -p 8000:8000 --name localllm -v ~/.ollama/models/:/models localllm:latest -v sessions:/sessions

# general form (adjust paths and ports!!):
docker run -d --gpus all -p host_port:8000 --name localllm -v /path/to/ollama/models:/models localllm:latest -v /path/to/sessions/folder:/sessions
```

### Install the Astrovim Plugin

This requires [Astrovim](https://astronvim.com/) to be already installed on your machine.

As this repository is currently not public, manual installation of the plugin into astrovim is required for now.

The subfolder `nvim-llm/` contains the entire plugin.
```bash
# move into astrovim manually
mv nvim-llm/ ~/.config/nvim/lua/plugins/nvim-llm
```

Now, source the plugin in your `init.lua` or `plugins.lua`:

```lua
require("nvim-llm").setup({
  -- optional config
})
```

After restarting, you should now have access to this plugin.

Try pulling up the sidebar using (default): `<Space> l m`

## First steps

As this plugin defaults to using `mistral:instruct`, you should first pull that model by doing (in the llm sidebar):
`/pull mistral:instruct`

Now you can freely chat with the llm.

## Commands and Tools

The plugin supports the following commands in the sidebar:

Open and close the sidebar itself using (by default):
`<SPACE> l m`

```
/health - Check whether the backend is running

/session - Opens a popup to switch sessions

/delete - Opens a popup to select sessions you want to be deleted

/model - Opens a popup to select a model you want to use

/removeModel - Opens a popup to select a model you want removed from disk entirely

/pull {ollama model name} - Pulls the model from ollama to disk for use
```

You can also feed the content of a file to the llm by including it in `[]` in your prompt:
For this, just put in the actual name of the file. If the path could not be retrieved, you will get a notification to specify.
The model only receives this file for this one prompt, so if you want to do a follow up prompt, you might have to include this file again.
```
What does this file [file_name] do?
```

You can also tell the model to edit a file directly by doing:
```
/code {prompt}
```

This requires at least one file reference but does support multiple.

Once finished, a pop up with the model's proposed changes will be brought up and can be approved one by one.

CAUTION: The highlighting of what will actually be changed by the model does not yet work 100% reliably. Be careful when using this on important files and be sure to make a backup. Fixing this will have utmost priority.


from fastapi import APIRouter, HTTPException
from fastapi.responses import StreamingResponse, JSONResponse
from pydantic import BaseModel, Field
from ollama import chat, generate
import os, json, time
from typing import Literal, Union, Optional

router = APIRouter()

sessions_dir = "/sessions"
os.makedirs(sessions_dir, exist_ok=True)


# Utility functions
def get_session_path(session_id: str):
    return os.path.join(sessions_dir, session_id)

def load_session_data(session_id: str):
    path = get_session_path(session_id)
    if not os.path.isfile(path):
        return None
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)

def save_session_data(session_id: str, data: dict):
    data["filename"] = session_id
    path = get_session_path(session_id)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)


class SessionTitle(BaseModel):
    title: str

def generate_session_name(first_prompt: str, model: str):
    prompt = f"""
Create a very brief session title.
Make sure it is about the conversations content.
Try to use at most 3-5 words.
No punctuation.
No quotes.
Return as json object: {{'title:' '...'}}

Conversation start:
{first_prompt}

The title should roughly describe what this conversation might be about!
"""
    response = chat(
        model= model,
        messages= [{'role': 'user', 'content': prompt}],
        format= SessionTitle.model_json_schema(), 
        stream=False
    )
    title = SessionTitle.model_validate_json(response.message.content)
    return title.title


# Session endpoints
@router.get("/sessions")
def get_sessions():
    sessions = []

    for f in os.listdir(sessions_dir):
        if not f.endswith(".json"):
            continue

        sessions.append(load_session_data(f))

    return sessions


class GetSessionRequest(BaseModel):
    session_id: str

@router.get("/session")
def get_session(req: GetSessionRequest):
    data = load_session_data(req.session_id)

    if not data:
        raise HTTPException(status_code=404, detail="Session not found")

    return data


class DeleteSessionRequest(BaseModel):
    session_id: str

@router.delete("/session")
def delete_session(req: DeleteSessionRequest):
    path = get_session_path(req.session_id)
    if os.path.isfile(path):
        os.remove(path)
        return {"status": "deleted"}
    raise HTTPException(status_code=404, detail="Session not found")


# Chat / Code request
class ChatRequest(BaseModel):
    session_id: str
    message: str
    model: str
    files: Optional[dict[str, str]] = None


class Edit(BaseModel):
    file_name: str
    to_replace: str
    content: str


class CodeResponse(BaseModel):
    message: str
    edits: list[Edit]

# helper to build messages to llm
def build_messages_with_files(history: list[dict], file_prompt_str: str, system_prompt: str) -> list[dict]:
    """
    Construct the message list for the model:
      - system prompt first
      - all older history except last message
      - last message with file content appended
    """
    if not history:
        # fallback: just use system prompt + file content as a user message
        return [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": file_prompt_str},
        ]

    # older messages
    older_history = history[:-1] if len(history) > 1 else []

    # last message + file content
    last_message = history[-1]
    last_with_files = {
        "role": last_message["role"],
        "content": last_message["content"] + ("\n" + file_prompt_str if file_prompt_str else "")
    }

    return [
        {"role": "system", "content": system_prompt},
        *older_history,
        last_with_files
    ]



# common function for calling ollama.chat()
def llm_request(model: str, message: str, files: dict[str, str], session_id: str, mode: str = "chat"):
    """
    mode: 'chat' returns plain text streaming response
          'code' returns structured JSON for file edits
    """

    # Load or initialize session
    session_data = load_session_data(session_id)
    if not session_data:
        session_data = {
            "name": None,
            "model": model,
            "created_at": int(time.time()),
            "messages": [],
            "filename": None
        }

    session_data["model"] = model
    history = session_data["messages"][-15:]

    # Append user message
    history.append({
        "role": "user",
        "content": message
    })

    # Generate session name if first message
    if session_data["name"] is None and len(history) == 1:
        session_data["name"] = generate_session_name(message, model)

    # Build file content string to append to prompt
    file_prompt_parts = []
    for fname, content in (files or {}).items():
        file_prompt_parts.append(f"\n---\n[{fname}]:\n{content}")
    file_prompt_str = "\n".join(file_prompt_parts)

    if mode == "chat":
        # build prompt
        system_prompt = """
        You are a helpful coding and writing assistant.
        Below, you can find the history of this conversation. Try your best to answer the user's most recent question.
        Consider older answer, if they help you find a better answer. 
        """
        messages = build_messages_with_files(history, file_prompt_str, system_prompt)
        print(messages, flush=True)

        # Streaming plain text
        def response_stream():
            assistant_content = ""
            stream = chat(
                model=model,
                messages=messages,
                stream=True
            )
            for chunk in stream:
                if getattr(chunk.message, "content", None):
                    text = chunk.message.content
                    assistant_content += text
                    yield text

            # Append assistant message after streaming
            history.append({
                "role": "assistant",
                "content": assistant_content
            })
            session_data["messages"] = history
            save_session_data(session_id, session_data)

        return StreamingResponse(response_stream(), media_type="text/plain")

    elif mode == "code":
        system_prompt = """
You are a coding and writing assistant. You will be given files and a description of what to change.  

Return your response **only** as a Pydantic-compatible JSON object matching the following models:

class Edit(BaseModel):
    file_name: str
    to_replace: str
    content: str

class CodeResponse(BaseModel):
    message: str
    edits: list[Edit]

Rules:
- Always pick the **simplest edit** that achieves the goal.
- Use **replace only**:
    - To delete something, set `content` to an empty string.
    - To insert new content after a line or block, set `content` to `original_text + new_content`.
    - These can affect more than one line at a time.
- When deleting a function, class, or block, replace the **entire block**, including decorators, signature, docstrings, and all indented lines.
- Make sure that resulting code files still compile and run after applying all edits. 
- Each edit must operate on a unique and unambiguous string in the file.
- Preserve formatting, indentation, and line breaks appropriate for the file’s language.
- Keep your explanation short, mostly bullet points.
- Do NOT include anything outside the JSON object.

Examples:

1. Deleting a function:

{
  "file_name": "[test.py]",
  "to_replace": "def function():\n  #This function is now obsolete\n  return False\n",
  "content": ""
}

2. Inserting a line after a placeholder:

{
  "file_name": "[test.py]",
  "to_replace": "PLACEHOLDER_LINE",
  "content": "PLACEHOLDER_LINE\nprint('New line inserted')"
}

3. Replacing a variable name:

{
  "file_name": "[test.py]",
  "to_replace": "old_variable",
  "content": "new_variable"
}

Focus on accuracy, simplicity, and producing valid files; avoid unnecessary edits.
"""

        # use short history
        messages = build_messages_with_files(history[-5:], file_prompt_str, system_prompt)
        print(messages, flush=True)
        try:
            response = chat(
                model=model,
                messages=messages,
                format=CodeResponse.model_json_schema(),
            )

            code_edit = CodeResponse.model_validate_json(response.message.content)

            # Append only textual message to history
            history.append({
                "role": "assistant",
                "content": code_edit.message
            })
            session_data["messages"] = history
            save_session_data(session_id, session_data)
            
            print(code_edit.model_dump(), flush=True)
            # Convert Pydantic model to dict before returning
            return JSONResponse(content=code_edit.model_dump())

        except Exception as e:
            raise HTTPException(status_code=500, detail=str(e))

    else:
        raise HTTPException(status_code=400, detail=f"Unknown mode: {mode}")


# Basic Chat endpoint
@router.post("/chat")
def llm_chat(req: ChatRequest):
    return llm_request(req.model, req.message, req.files, req.session_id, mode="chat")

# Code endpoint that returns structured edits to files
@router.post("/code")
def llm_code(req: ChatRequest):
    return llm_request(req.model, req.message, req.files, req.session_id, mode="code")


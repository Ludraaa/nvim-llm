from fastapi import APIRouter, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
from ollama import chat, generate
import os, json, time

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
Create a short session title.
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


# Chat endpoint
class ChatRequest(BaseModel):
    session_id: str
    message: str
    model: str


@router.post("/chat")
def llm_chat(req: ChatRequest):

    session_data = load_session_data(req.session_id)

    # create session if it doesn't exist
    if not session_data:
        session_data = {
            "name": None,
            "model": req.model,
            "created_at": int(time.time()),
            "messages": [],
            "filename": None
        }

    # always update model to latest used
    session_data["model"] = req.model

    history = session_data["messages"]

    # Append user message
    history.append({
        "role": "user",
        "content": req.message
    })

    # If first message, generate session name
    if session_data["name"] is None and len(history) == 1:
        try:
            session_data["name"] = generate_session_name(req.message, req.model)
        except Exception:
            session_data["name"] = "Untitled Session"

    def response_stream():
        assistant_content = ""

        stream = chat(
            model=req.model,
            messages=history,
            stream=True
        )

        for chunk in stream:
            if getattr(chunk.message, "content", None):
                text = chunk.message.content
                assistant_content += text
                yield text

        # After streaming finishes, append to history
        history.append({
            "role": "assistant",
            "content": assistant_content
        })

        save_session_data(req.session_id, session_data)

    return StreamingResponse(response_stream(), media_type="text/plain")


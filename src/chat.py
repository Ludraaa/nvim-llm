from fastapi import APIRouter, HTTPException, Query
from fastapi.responses import StreamingResponse
from pydantic import BaseModel
from ollama import chat
import os, json

router = APIRouter()
sessions_dir = "./sessions"
os.makedirs(sessions_dir, exist_ok=True)

@router.get("/sessions")
def get_sessions():
    return sorted([f for f in os.listdir(sessions_dir) if f.endswith(".json")])

@router.get("/load")
def load_history(path: str = Query(..., description="Path to session JSON file")):
    full_path = os.path.join(sessions_dir, path)
    if not os.path.isfile(full_path):
        raise HTTPException(status_code=404, detail="Session not found")
    with open(full_path, "r", encoding="utf-8") as f:
        return json.load(f)["messages"]

class SaveRequest(BaseModel):
    filename: str
    history: list

@router.post("/save")
def save_history(req: SaveRequest):
    full_path = os.path.join(sessions_dir, req.filename)
    data = {"messages": req.history}
    with open(full_path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    return {"status": "ok"}

class DeleteRequest(BaseModel):
    filename: str

@router.post("/delete")
def delete_session(req: DeleteRequest):
    full_path = os.path.join(sessions_dir, req.filename)
    os.remove(full_path)
    return {"status": "ok"}


class Message(BaseModel):
    role: str
    content: str

class ChatRequest(BaseModel):
    messages: list[Message]
    model: str

class ChatResponse(BaseModel):
    response: str

@router.post("/chat")
def llm_chat(req: ChatRequest):
    messages = [{"role": m.role, "content": m.content} for m in req.messages]

    def response_stream():
        stream = chat(model=req.model, messages=messages, stream=True)
        in_thinking = False
        content = ''
        thinking = ''

        for chunk in stream:
            # chunked response
            if getattr(chunk.message, "thinking", None):
                yield f"{chunk.message.thinking}"
                thinking += chunk.message.thinking
            elif getattr(chunk.message, "content", None):
                yield f"{chunk.message.content}"
                content += chunk.message.content

        # yield newline at the end
        yield "\n"

    return StreamingResponse(response_stream(), media_type="text/plain")


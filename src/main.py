from fastapi import FastAPI
from .ollama_basic import router as ollama_basic
from .chat import router as chat

app = FastAPI()

app.include_router(ollama_basic, prefix="/ollama")
app.include_router(chat, prefix="/chat")

@app.get("/health")
def health():
    """Simple backend alive check"""
    return {"status": "Python backend running"}


import os
import time
import requests
from .ollama import ollama_list

API_URL = "http://localhost:8000"

def show_history(history):
    for message in history:
        user = message.get("role", [])
        print(f"{user}>", end="")
        
        content = message.get("content", [])
        print(content)

def select_session():# first, get sessions
    sessions = ["<new>"] + requests.get(f"{API_URL}/chat/sessions").json()

    print("Select a session (number):")
    for i, s in enumerate(sessions):
        print(f"{i}. {s}")

    while True:
        try:
            choice = int(input("Enter number: ").strip())
            if 0 <= choice < len(sessions):
                break
        except ValueError:
            pass
        print("Invalid selection, try again.")

    selected_session = sessions[choice]

    if selected_session == "<new>":
        history = []
        filename = f"session_{int(time.time())}.json"
    else:
        filename = selected_session
        try:
            history = requests.get(f"{API_URL}/chat/load", params={"path": filename}).json()
        except Exception as e:
            print(f"Error loading session: {e}")
            history = []

    print(f"\nLoaded session: {filename}")

    return filename, history

 
def select_model():
    # get available models
    models = ollama_list()

    while True:
        try:
            choice = int(input("Enter number: ").strip())
            if 0 <= choice - 1 < len(models):
                break
        except ValueError:
            pass
        print("Invalid selection, try again.")

    selected_model = list(models.keys())[choice - 1]

    print(f"Selected Model: {selected_model}")
    print("the first message might take longer, as the model might have to be loaded.")
    print("")
    print("Type '/session' to switch to a different session or create a new one..")
    print("Type '/model' to switch to a different model..")
    print("Type '/delete' to delete the current session..")
    print("Type '/exit' to quit at any time!")

    return selected_model



def start_chat():

    filename, history = select_session()

    selected_model = select_model()
    
    show_history(history)
   
    while True:
        user_input = input("You > ").strip()
        if not user_input:
            continue

        if user_input == "/exit":
            try:
                requests.post(f"{API_URL}/chat/save", json={"filename": filename, "history": history})
                print(f"Session saved as {filename}. Bye!")
            except Exception as e:
                print(f"Error saving session: {e}")
            break

        elif user_input == "/session":
            filename, history = select_session()
            show_history(history)
            continue

        elif user_input == "/model":
            selected_model = select_model()
            continue

        elif user_input == "/delete":
            try:
                requests.post(f"{API_URL}/chat/delete", json={"filename": filename})
                print(f"Deleted session: {filename}.")
            except Exception as e:
                print(f"Error deleting session: {e}")

            filename, history = select_session()
            show_history(history)
            continue


        # Append user message
        history.append({"role": "user", "content": user_input})

        # Call backend
        try:
            with requests.post(f"{API_URL}/chat/chat", json={"messages": history, "model": selected_model}, stream=True) as r:
                r.raise_for_status()
                assistant_content = ""
                print("Assistant > ", end="", flush=True)
                for chunk in r.iter_content(chunk_size=128, decode_unicode=True):
                    if chunk:
                        print(chunk, end="", flush=True)
                        assistant_content += chunk
                print("\n")
                history.append({"role": "assistant", "content": assistant_content})
        except Exception as e:
            print(f"[Error contacting backend: {e}]")


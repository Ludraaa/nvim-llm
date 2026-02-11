import os
import time
import requests
from .ollama import ollama_list

API_URL = "http://localhost:8000"
TIMEOUT = 30


def show_history(history):
    if not history:
        return

    print("\n--- Chat History ---")
    for message in history:
        role = message.get("role", "")
        content = message.get("content", "")
        print(f"{role.capitalize()} > {content}")
    print("--------------------\n")


def select_session():
    try:
        response = requests.get(f"{API_URL}/chat/sessions", timeout=TIMEOUT)
        response.raise_for_status()
        existing_sessions = response.json()
    except Exception as e:
        print(f"Could not fetch sessions: {e}")
        existing_sessions = []

    sessions = ["<new>"] + existing_sessions

    print("\nSelect a session:")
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
            response = requests.get(
                f"{API_URL}/chat/session",
                json={"session_id": filename},
                timeout=TIMEOUT
            )
            response.raise_for_status()
            history = response.json()
        except Exception as e:
            print(f"Error loading session: {e}")
            history = []

    print(f"\nLoaded session: {filename}")
    return filename, history


def select_model():
    models = ollama_list()

    if not models:
        raise RuntimeError("No models available.")

    model_names = list(models.keys())

    print("\nAvailable Models:")
    for i, name in enumerate(model_names, start=1):
        print(f"{i}. {name}")

    while True:
        try:
            choice = int(input("Enter number: ").strip())
            if 1 <= choice <= len(model_names):
                break
        except ValueError:
            pass
        print("Invalid selection, try again.")

    selected_model = model_names[choice - 1]

    print(f"\nSelected Model: {selected_model}")
    print("First message may take longer if model loads.")
    print("Commands:")
    print("  /session  -> switch session")
    print("  /model    -> switch model")
    print("  /delete   -> delete current session")
    print("  /exit     -> save and quit\n")

    return selected_model


def save_session(filename, history):
    try:
        requests.post(
            f"{API_URL}/chat/save",
            json={"session_id": filename, "history": history},
            timeout=TIMEOUT
        )
        print(f"Session saved as {filename}.")
    except Exception as e:
        print(f"Error saving session: {e}")


def start_chat():
    filename, history = select_session()
    selected_model = select_model()

    show_history(history)

    while True:
        user_input = input("You > ").strip()
        if not user_input:
            continue

        if user_input == "/exit":
            save_session(filename, history)
            print("Bye!")
            break

        if user_input == "/session":
            save_session(filename, history)
            filename, history = select_session()
            show_history(history)
            continue

        if user_input == "/model":
            selected_model = select_model()
            continue

        if user_input == "/delete":
            try:
                requests.delete(
                    f"{API_URL}/chat/session",
                    json={"session_id": filename},
                    timeout=TIMEOUT
                )
                print(f"Deleted session: {filename}")
            except Exception as e:
                print(f"Error deleting session: {e}")

            filename, history = select_session()
            show_history(history)
            continue

        # Call backend
        try:
            with requests.post(
                f"{API_URL}/chat/chat",
                json={"session_id": filename , "message": user_input, "model": selected_model},
                stream=True,
                timeout=None
            ) as r:
                r.raise_for_status()

                assistant_content = ""
                print("Assistant > ", end="", flush=True)

                for chunk in r.iter_content(chunk_size=256, decode_unicode=True):
                    if chunk:
                        print(chunk, end="", flush=True)
                        assistant_content += chunk

                print("\n")

        except Exception as e:
            print(f"[Backend error: {e}]")


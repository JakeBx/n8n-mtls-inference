#!/bin/bash
#
# Ollama entrypoint script
# Starts the Ollama server and pulls required models on first run
#
set -e

echo "[TOADSTAR] Starting Ollama server..."

# Start Ollama server in the background
ollama serve &
OLLAMA_PID=$!

# Wait for Ollama to be ready
echo "[TOADSTAR] Waiting for Ollama to be ready..."
MAX_RETRIES=30
RETRY_COUNT=0
until ollama list > /dev/null 2>&1; do
    RETRY_COUNT=$((RETRY_COUNT + 1))
    if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
        echo "[TOADSTAR] ERROR: Ollama failed to start after ${MAX_RETRIES} attempts"
        exit 1
    fi
    echo "[TOADSTAR] Waiting for Ollama... (attempt ${RETRY_COUNT}/${MAX_RETRIES})"
    sleep 2
done

echo "[TOADSTAR] Ollama is ready!"

# Pull models if not already present
MODELS="${TOADSTAR_MODELS:-qwen2.5:3b,nomic-embed-text}"
IFS=',' read -ra MODEL_LIST <<< "$MODELS"

for MODEL in "${MODEL_LIST[@]}"; do
    MODEL=$(echo "$MODEL" | xargs)  # Trim whitespace
    echo "[TOADSTAR] Checking model: ${MODEL}"
    
    # Check if model already exists
    if ollama list | grep -q "^${MODEL}"; then
        echo "[TOADSTAR] Model '${MODEL}' already available"
    else
        echo "[TOADSTAR] Pulling model: ${MODEL} (this may take a while)..."
        ollama pull "${MODEL}"
        echo "[TOADSTAR] Model '${MODEL}' pulled successfully"
    fi
done

echo "[TOADSTAR] All models ready!"
echo "[TOADSTAR] Available models:"
ollama list

# Keep the Ollama server running in the foreground
wait $OLLAMA_PID

# Stage 1: Build dependencies
FROM python:3.11-slim AS builder
WORKDIR /build
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential && rm -rf /var/lib/apt/lists/*
COPY requirements.txt .
RUN pip install --no-cache-dir --user -r requirements.txt

# Stage 2: Final safe runtime
FROM python:3.11-slim AS runtime
RUN useradd -m -u 1000 appuser
WORKDIR /workspace

# Copy installed packages from builder
COPY --from=builder /root/.local /home/appuser/.local
ENV PATH=/home/appuser/.local/bin:$PATH

# FIX: Copy the entire context root to eliminate "not found" tracking issues
COPY --chown=appuser:appuser . /workspace/

# EXPLICIT PATH: Ensure Python resolves the 'app' module relative to /workspace
ENV PYTHONPATH=/workspace

RUN mkdir -p /workspace/logs && chown -R appuser:appuser /workspace
USER appuser
EXPOSE 8000

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "4", "--proxy-headers", "--forwarded-allow-ips", "*"]

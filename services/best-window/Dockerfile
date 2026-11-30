# SIMPLIFICATION: in production, pin the exact image digest (python:3.13-slim@sha256:...)
FROM python:3.13-slim
WORKDIR /app
COPY app.py .
# Never run as root: if the app is compromised, the attacker isn't root in the container
RUN useradd --uid 10001 --no-create-home appuser
USER 10001
ENV PORT=8080
EXPOSE 8080
# -u = unbuffered output, so logs show up immediately in `docker logs` / `kubectl logs`
CMD ["python", "-u", "app.py"]

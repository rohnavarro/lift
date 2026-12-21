FROM python:3.13-alpine
RUN adduser -D -u 1000 lift && mkdir /data && chown lift /data
COPY server/lift_server.py server/commitment.py server/dashboard.py server/ed25519.py server/p256.py server/food_estimate.py /
# Baked in: Coolify resolves relative bind mounts against its own folder, not the repo.
COPY Shared/Foods/foods.json /foods/foods.json
USER lift
VOLUME /data
CMD ["python", "-u", "/lift_server.py"]

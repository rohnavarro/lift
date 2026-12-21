FROM python:3.13-alpine
RUN adduser -D -u 1000 lift && mkdir /data && chown lift /data
COPY lift_server.py commitment.py ed25519.py /
USER lift
VOLUME /data
CMD ["python", "-u", "/lift_server.py"]

ARG BASE_IMAGE=wolf-base:jazzy
ARG RUNTIME_IMAGE=wolf-runtime:jazzy
FROM ${BASE_IMAGE} AS builder
ARG WOLF_REF=master
ARG CONTROLLER_ONLY=false
ARG OFFLINE=false
ARG LOCAL_SOURCE=false
ARG LOCAL_DEPENDENCY_CACHE=false
COPY . /opt/wolf-setup
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
RUN --mount=type=bind,from=wolf_source,target=/mnt/wolf-source,ro \
    --mount=type=bind,from=wolf_dependencies,target=/mnt/wolf-dependencies,ro \
    args=(--branch "$WOLF_REF" --workspace /opt/wolf_ws); \
    if [[ "$CONTROLLER_ONLY" == true ]]; then args+=(--controller-only); fi; \
    if [[ "$OFFLINE" == true ]]; then args+=(--offline); fi; \
    if [[ "$LOCAL_SOURCE" == true ]]; then \
      mkdir -p /opt/wolf_ws/src/wolf; \
      cp -a /mnt/wolf-source/. /opt/wolf_ws/src/wolf/; \
      chown -R "$(id -u):$(id -g)" /opt/wolf_ws/src/wolf; \
    fi; \
    if [[ "$LOCAL_DEPENDENCY_CACHE" == true ]]; then \
      mkdir -p /opt/wolf_ws/.cache/wolf/numerical /opt/wolf_ws/.cache/wolf/qp; \
      if [[ -d /mnt/wolf-dependencies/numerical/sources ]]; then \
        cp -a /mnt/wolf-dependencies/numerical/sources /opt/wolf_ws/.cache/wolf/numerical/; \
      fi; \
      for dependency in wolf_blasfeo wolf_hpipm; do \
        if [[ -d "/mnt/wolf-dependencies/qp/$dependency-src" ]]; then \
          cp -a "/mnt/wolf-dependencies/qp/$dependency-src" /opt/wolf_ws/.cache/wolf/qp/; \
        fi; \
      done; \
      chown -R "$(id -u):$(id -g)" /opt/wolf_ws/.cache/wolf; \
    fi; \
    /opt/wolf-setup/support/build_image_workspace.sh "${args[@]}"; \
    mkdir -p /opt/wolf_ws/numerical; \
    python3 /opt/wolf-setup/support/collect_image_metadata.py \
      --workspace /opt/wolf_ws --setup /opt/wolf-setup --output /opt/wolf-image-metadata

# Stable absolute prefixes preserve ament hooks, numerical library paths and
# installed model-code-generation headers. Source/build caches stay in builder.
FROM ${RUNTIME_IMAGE} AS runtime
ARG CONTROLLER_ONLY=false
LABEL org.opencontainers.image.source="https://github.com/graiola/wolf"
COPY --from=builder /opt/wolf_ws/install /opt/wolf_ws/install
COPY --from=builder /opt/wolf_ws/numerical /opt/wolf_ws/numerical
COPY --from=builder /opt/wolf-image-metadata /usr/share/wolf
COPY dockerfiles/entrypoint.sh /usr/local/bin/wolf-entrypoint
COPY support/verify_runtime.sh /tmp/verify_runtime.sh
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
RUN args=(--install /opt/wolf_ws/install --numerical-prefix /opt/wolf_ws/numerical); \
    if [[ "$CONTROLLER_ONLY" == true ]]; then args+=(--controller-only); fi; \
    /tmp/verify_runtime.sh "${args[@]}"; \
    rm /tmp/verify_runtime.sh
WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/wolf-entrypoint"]
CMD ["bash"]

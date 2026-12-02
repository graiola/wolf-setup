ARG BASE_IMAGE=wolf-base:jazzy
FROM ${BASE_IMAGE}
ARG WOLF_REF=master
ARG CONTROLLER_ONLY=false
ARG OFFLINE=false
ARG LOCAL_SOURCE=false
ARG LOCAL_DEPENDENCY_CACHE=false
COPY . /opt/wolf-setup
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
RUN --mount=type=bind,from=wolf_source,target=/mnt/wolf-source,ro \
    --mount=type=bind,from=wolf_dependencies,target=/mnt/wolf-dependencies,ro \
    args=(--install app --ros jazzy --branch "$WOLF_REF" --workspace /opt/wolf_ws); \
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
    /opt/wolf-setup/install.sh "${args[@]}"
ENTRYPOINT ["/opt/wolf-setup/dockerfiles/entrypoint.sh"]
CMD ["bash"]

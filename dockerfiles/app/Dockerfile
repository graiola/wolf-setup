ARG BASE_IMAGE=wolf-base:jazzy
FROM ${BASE_IMAGE}
ARG WOLF_REF=master
ARG WITH_PLANNER=false
ARG FETCH_SOLVER_DEPS=false
COPY . /opt/wolf-setup
RUN set -eu; args=""; \
    if [ "$WITH_PLANNER" = true ]; then args="$args --with-planner"; fi; \
    if [ "$FETCH_SOLVER_DEPS" = true ]; then args="$args --fetch-solver-deps"; fi; \
    /opt/wolf-setup/install.sh --install app --ros jazzy --branch "$WOLF_REF" --workspace /opt/wolf_ws $args
ENTRYPOINT ["/opt/wolf-setup/dockerfiles/entrypoint.sh"]
CMD ["bash"]

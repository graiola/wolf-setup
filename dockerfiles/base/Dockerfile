ARG ROS_IMAGE=ros:jazzy-ros-base-noble@sha256:31daab66eef9139933379fb67159449944f4e2dcf2e22c2d12cc715f29873e0f
FROM ${ROS_IMAGE} AS runtime-base
LABEL org.opencontainers.image.authors="Gennaro Raiola <gennaro.raiola@gmail.com>"
ARG DEBIAN_FRONTEND=noninteractive
COPY config /tmp/wolf-setup/config
COPY support/common.sh support/install_image_dependencies.sh /tmp/wolf-setup/support/
RUN /tmp/wolf-setup/support/install_image_dependencies.sh --stage runtime \
    && rm -rf /tmp/wolf-setup /var/lib/apt/lists/*

FROM runtime-base AS build-base
COPY config /tmp/wolf-setup/config
COPY support/common.sh support/install_image_dependencies.sh /tmp/wolf-setup/support/
RUN /tmp/wolf-setup/support/install_image_dependencies.sh --stage build \
    && rm -rf /tmp/wolf-setup /var/lib/apt/lists/*

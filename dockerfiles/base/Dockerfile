FROM ros:jazzy-ros-base
LABEL org.opencontainers.image.authors="Gennaro Raiola <gennaro.raiola@gmail.com>"
ENV DEBIAN_FRONTEND=noninteractive
COPY . /opt/wolf-setup
RUN /opt/wolf-setup/install.sh --install base --ros jazzy \
    && rm -rf /var/lib/apt/lists/*

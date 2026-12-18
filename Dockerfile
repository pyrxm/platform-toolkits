ARG PAUSE_VERSION="3.10.2"
ARG ALPINE_VERSION="3.25"
ARG FEDORA_VERSION="45"
ARG DEFAULT_SHELL="zsh"
ARG USERNAME="engineer"
# Changing the microsocks version needs its tarball SHA256 too
ARG MICROSOCKS_VERSION="v1.0.5"
ARG MICROSOCKS_SHA256="939d1851a18a4c03f3cc5c92ff7a50eaf045da7814764b4cb9e26921db15abc8"
ARG Q_VERSION="0.19.12"
ARG TASK_VERSION="v3.55.0"
ARG DEVBOX_VERSION="0.23.1"
ARG LOCAL_BIN_DIR="/home/${USERNAME}/.local/bin"



## -------
# BASE IMAGE
## -------

# Dependencies
FROM registry.k8s.io/pause:${PAUSE_VERSION} AS dep_base_image_pause

# Base image builder
FROM alpine:${ALPINE_VERSION} AS base_image
ARG DEFAULT_SHELL
ARG USERNAME

COPY --from=dep_base_image_pause /pause /bin/pause

RUN apk add --no-cache \
    busybox-extras \
    ${DEFAULT_SHELL} && \
    # Install git if default shell is zsh for oh-my-zsh
    if [ "${DEFAULT_SHELL}" = "zsh" ] ; then \
    apk add --no-cache git ; \
    fi

RUN adduser -D ${USERNAME}


## -------
# NETWORK TOOLKIT
## -------

# Dependencies
FROM alpine:${ALPINE_VERSION} AS dep_network_toolkit_microsocks
ARG MICROSOCKS_VERSION
ARG MICROSOCKS_SHA256

WORKDIR /tmp
ADD --checksum=sha256:${MICROSOCKS_SHA256} https://github.com/rofl0r/microsocks/archive/${MICROSOCKS_VERSION}.tar.gz /tmp/microsocks.tar.gz

RUN \
    echo "Installing build dependencies..." && \
    apk add --update --no-cache \
    git \
    build-base \
    tar && \
    echo "Building MicroSocks..." && \
    tar -xvf microsocks.tar.gz --strip 1 && \
    make && \
    chmod +x /tmp/microsocks && \
    mkdir -p /tmp/microsocks-bin && \
    cp -v /tmp/microsocks /tmp/microsocks-bin && \
    mv /tmp/microsocks-bin/microsocks /usr/local/bin/microsocks

FROM ghcr.io/natesales/q:${Q_VERSION} AS dep_network_toolkit_q
ARG USERNAME

# Network Toolkit Builder
FROM alpine:${ALPINE_VERSION} AS network_toolkit_build
ARG USERNAME

COPY --from=base_image / /
COPY --from=dep_network_toolkit_microsocks /usr/local/bin/microsocks /bin/microsocks
COPY --from=dep_network_toolkit_q /usr/bin/q /bin/q

RUN apk add --no-cache \
    apache2-utils \
    bash \
    bind-tools \
    busybox-extras \
    curl \
    ethtool \
    gping \
    iperf3 \
    iproute2 \
    iputils \
    lftp \
    mtr \
    net-tools \
    netcat-openbsd \
    nmap \
    nmap-scripts \
    openssh-client \
    openssl \
    perl-net-telnet \
    procps \
    rsync \
    socat \
    sudo \
    tcpdump \
    tcptraceroute \
    tshark \
    wget \
    xh

# Yes, I know... bad practice
RUN echo "${USERNAME} ALL=(ALL:ALL) NOPASSWD: ALL" > /etc/sudoers.d/${USERNAME}-access

# Final image
FROM scratch AS network_toolkit
ARG USERNAME
COPY --from=network_toolkit_build / /

USER ${USERNAME}
WORKDIR /home/${USERNAME}
CMD [ "/bin/pause" ]



## -------
# PROXY TOOLKIT
## -------

# Proxy Toolkit Builder
FROM alpine:${ALPINE_VERSION} AS proxy_toolkit_build

COPY --from=base_image / /
COPY --from=dep_network_toolkit_microsocks /usr/local/bin/microsocks /bin/microsocks

# TODO: investigate how to add mitmproxy
RUN apk add --no-cache \
    python3

# Final image
FROM scratch AS proxy_toolkit
COPY --from=proxy_toolkit_build / /
ARG USERNAME

EXPOSE 1080

USER ${USERNAME}
WORKDIR /home/${USERNAME}
CMD [ "/bin/microsocks" ]



## -------
# PLATFORM TOOLKIT
## -------

# Platform Lite Toolkit (platform without devbox/nix)
FROM fedora:${FEDORA_VERSION} AS platform-lite_toolkit
ARG DEFAULT_SHELL
ARG USERNAME
ARG TASK_VERSION
ARG LOCAL_BIN_DIR

COPY --from=dep_base_image_pause /pause /bin/pause

RUN dnf update -y && \
    dnf install -y \
    git \
    curl \
    ${DEFAULT_SHELL} && \
    dnf clean all && \
    chmod 0640 /etc/shadow # PAM gets cranky otherwise

# Yes, I know... bad practice
RUN useradd -m ${USERNAME} -s "$(command -v ${DEFAULT_SHELL})" && \
    echo "${USERNAME} ALL=(ALL:ALL) NOPASSWD: ALL" > /etc/sudoers.d/${USERNAME}-access

RUN sh -c "$(curl -fsSL https://taskfile.dev/install.sh)" -- -d -b /usr/bin ${TASK_VERSION}

USER ${USERNAME}
WORKDIR /home/${USERNAME}
ENV PATH="${LOCAL_BIN_DIR}:$PATH"

COPY assets/entrypoint/platform.sh /entrypoint.sh
COPY ./assets/tasks/taskfile.platform.yaml /home/${USERNAME}/taskfile.yaml

RUN task build-utils-lite

ENTRYPOINT [ "/entrypoint.sh" ]
CMD [ "/bin/pause" ]

# Platform Toolkit (platform-lite + devbox/nix)
FROM platform-lite_toolkit AS platform_toolkit
ARG DEVBOX_VERSION
# The devbox launcher downloads this devbox version on first use
ENV DEVBOX_USE_VERSION=${DEVBOX_VERSION}

RUN task build-utils



## -------
# DATA TOOLKIT
## -------

# Data Toolkit Builder
FROM alpine:${ALPINE_VERSION} AS data_toolkit_build
COPY --from=base_image / /

RUN apk add --no-cache \
    bind-tools \
    curl \
    mysql-client \
    net-tools \
    netcat-openbsd \
    postgresql-client \
    redis

# Final image
FROM scratch AS data_toolkit
ARG USERNAME
COPY --from=data_toolkit_build / /

USER ${USERNAME}
WORKDIR /home/${USERNAME}
CMD [ "/bin/pause" ]

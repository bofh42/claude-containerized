
FROM debian:12

ARG PUID=1000
ARG PGID=1000

ENV DEBIAN_FRONTEND=noninteractive

# Install Claude Desktop from Anthropic's official APT repository.
# firefox-esr: the sign-in with Google or SSO opens a browser.
RUN apt-get update && apt-get install -y \
    ca-certificates \
    curl \
    dbus \
    dbus-x11 \
    dconf-cli \
    libsecret-tools \
    wayland-utils \
    && curl -fsSLo \
       /usr/share/keyrings/claude-desktop-archive-keyring.asc \
       https://downloads.claude.ai/claude-desktop/key.asc \
    && echo "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/claude-desktop-archive-keyring.asc] https://downloads.claude.ai/claude-desktop/apt/stable stable main" \
       > /etc/apt/sources.list.d/claude-desktop.list \
    && apt-get update \
    && apt-get install -y claude-desktop firefox-esr \
    && rm -rf /var/lib/apt/lists/*

# Create an unprivileged user matching the host UID/GID
RUN groupadd --gid ${PGID} claude \
    && useradd \
       --uid ${PUID} \
       --gid ${PGID} \
       --create-home \
       --shell /bin/bash \
       claude \
    && mkdir -p /workspace /run/user/${PUID} \
    && chown -R ${PUID}:${PGID} \
       /home/claude /workspace /run/user/${PUID} \
    && chmod 700 /run/user/${PUID}

ENV HOME=/home/claude
ENV XDG_RUNTIME_DIR=/run/user/${PUID}
ENV WAYLAND_DISPLAY=wayland-0

# Optional profile: its settings go to /etc and belong to root, so the app can't change them.
ARG CLAUDE_PROFILE=
COPY profiles /usr/local/share/claude-profiles
RUN if [ -n "$CLAUDE_PROFILE" ]; then \
        cp -r --no-preserve=mode "/usr/local/share/claude-profiles/$CLAUDE_PROFILE/etc/." /etc/; \
    fi

# The container blocks user namespaces with chroot, Firefox tabs crash when they try.
ENV MOZ_ASSUME_USER_NS=0

USER ${PUID}:${PGID}

WORKDIR /workspace

COPY --chmod=755 claude-start.sh /usr/local/bin/claude-start
COPY --chmod=755 claude-desktop.sh /usr/local/bin/claude-desktop
COPY --chmod=755 claude-theme.sh /usr/local/bin/claude-theme
CMD ["dbus-run-session", "--", "claude-start"]

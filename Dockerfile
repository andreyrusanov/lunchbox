# Lunchbox: Ubuntu environment with Claude Code and OpenAI Codex preinstalled.
# Built per-host so the container user matches your host UID/GID and bind
# mounts have sane permissions in both directions.

FROM ubuntu:24.04

ARG USER_UID=1000
ARG USER_GID=1000
ARG USERNAME=developer
ARG GO_VERSION=1.26.0
ARG NODE_MAJOR=20
ARG TZ=Europe/Kyiv

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8 \
    TZ=${TZ} \
    SHELL=/usr/bin/zsh

# Base toolchain. Keep it lean - extra packages can be installed at runtime
# (they persist in the container layer until `lunchbox destroy`).
RUN apt-get update && apt-get install -y --no-install-recommends \
        sudo ca-certificates curl wget gnupg locales tzdata \
        git git-lfs openssh-client \
        build-essential pkg-config \
        zsh bash-completion less man-db procps psmisc \
        vim nano tmux htop jq ripgrep fd-find fzf tree \
        unzip zip \
        iputils-ping net-tools dnsutils \
        postgresql-client redis-tools \
        python3 python3-pip python3-venv pipx \
    && locale-gen en_US.UTF-8 \
    && ln -snf "/usr/share/zoneinfo/${TZ}" /etc/localtime \
    && echo "${TZ}" > /etc/timezone \
    && dpkg-reconfigure -f noninteractive tzdata \
    && rm -rf /var/lib/apt/lists/*

# Node.js (pinned major) via NodeSource, then Claude Code and OpenAI Codex
# CLIs globally. Both ship as npm packages and share the same Node runtime.
RUN curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/* \
    && npm install -g @anthropic-ai/claude-code @openai/codex

# Go toolchain from upstream tarball (multi-arch via dpkg).
RUN ARCH="$(dpkg --print-architecture)" \
    && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${ARCH}.tar.gz" -o /tmp/go.tgz \
    && tar -C /usr/local -xzf /tmp/go.tgz \
    && rm /tmp/go.tgz

# Create the developer user with the host's UID/GID so bind-mounted files
# have matching ownership on both sides. Handles the macOS case where the
# primary GID (20) collides with an existing Linux group (dialout).
RUN if ! getent group "${USER_GID}" >/dev/null; then \
        groupadd -g "${USER_GID}" "${USERNAME}"; \
    fi \
    && useradd -m -u "${USER_UID}" -g "${USER_GID}" -s /usr/bin/zsh "${USERNAME}" \
    && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/${USERNAME}" \
    && chmod 0440 "/etc/sudoers.d/${USERNAME}" \
    && mkdir -p /workspace \
    && chown "${USER_UID}:${USER_GID}" /workspace

USER ${USERNAME}
WORKDIR /home/${USERNAME}

# Per-user npm prefix so `npm i -g` from inside the container persists in
# the home volume and doesn't need sudo. Go binaries land in $HOME/go/bin.
ENV NPM_CONFIG_PREFIX=/home/${USERNAME}/.npm-global \
    GOPATH=/home/${USERNAME}/go \
    GOTOOLCHAIN=local \
    PATH=/home/${USERNAME}/.npm-global/bin:/home/${USERNAME}/.local/bin:/home/${USERNAME}/go/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Seed shell rc files so PATH/prefix/prompt are picked up in interactive
# bash and zsh sessions. Lives in $HOME and is copied into the named home
# volume on first start, so user edits afterward persist normally.
RUN mkdir -p \
        /home/${USERNAME}/.npm-global \
        /home/${USERNAME}/.local/bin \
        /home/${USERNAME}/go/bin \
    && printf '%s\n' \
        '# lunchbox defaults (sourced by both bash and zsh)' \
        'export NPM_CONFIG_PREFIX=$HOME/.npm-global' \
        'export GOPATH=$HOME/go' \
        'export GOTOOLCHAIN=local' \
        'export PATH=$HOME/.npm-global/bin:$HOME/.local/bin:$GOPATH/bin:/usr/local/go/bin:$PATH' \
        'export EDITOR=${EDITOR:-vim}' \
        'alias ll="ls -alh"' \
        'alias la="ls -A"' \
        'alias rcli="redis-cli -h ${REDIS_HOST:-redis} -p ${REDIS_PORT:-6379}"' \
        > /home/${USERNAME}/.lunchbox_env \
    && printf '%s\n' \
        '[ -f ~/.lunchbox_env ] && . ~/.lunchbox_env' \
        'PS1="\[\e[1;32m\]lunchbox\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]\$ "' \
        >> /home/${USERNAME}/.bashrc \
    && printf '%s\n' \
        '[ -f ~/.lunchbox_env ] && . ~/.lunchbox_env' \
        'autoload -Uz colors && colors' \
        'PROMPT="%F{green}lunchbox%f:%F{blue}%~%f$ "' \
        'HISTFILE=$HOME/.zsh_history' \
        'HISTSIZE=10000' \
        'SAVEHIST=10000' \
        'setopt SHARE_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE INC_APPEND_HISTORY' \
        'autoload -Uz compinit && compinit -u' \
        'bindkey -e' \
        > /home/${USERNAME}/.zshrc

CMD ["/usr/bin/zsh", "-l"]

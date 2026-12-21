# Godot 4.8（無畫面）＋網頁匯出模板，用來跑測試與匯出網頁版，不需在本機安裝 Godot。
FROM debian:bookworm-slim

ARG GODOT_VERSION=4.8
ARG TARGETARCH

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
 && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    case "$TARGETARCH" in arm64) arch=arm64 ;; *) arch=x86_64 ;; esac; \
    base=https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable; \
    curl -fsSL -o /tmp/godot.zip "$base/Godot_v${GODOT_VERSION}-stable_linux.${arch}.zip"; \
    unzip -q /tmp/godot.zip -d /opt/godot; \
    mv /opt/godot/Godot_v${GODOT_VERSION}-stable_linux.${arch} /usr/local/bin/godot; \
    tpl=/root/.local/share/godot/export_templates/${GODOT_VERSION}.stable; \
    mkdir -p "$tpl"; \
    curl -fsSL -o /tmp/templates.tpz "$base/Godot_v${GODOT_VERSION}-stable_export_templates.tpz"; \
    unzip -q -j /tmp/templates.tpz 'templates/web_*' 'templates/version.txt' -d "$tpl"; \
    rm -rf /tmp/godot.zip /tmp/templates.tpz /opt/godot

WORKDIR /project

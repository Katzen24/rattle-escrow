FROM scratch AS app
COPY --chmod=755 dist/rattle-escrow /rattle-escrow
ENTRYPOINT ["/rattle-escrow"]

FROM rust:1.90-bookworm AS toolchain
ARG RATTLE_COMMIT=3237c1496bb7566637d2bacf51c67d8c984d4e56
ENV CARGO_TERM_COLOR=never
WORKDIR /opt/rattle
RUN git init -q . \
    && git remote add origin https://github.com/anthropics/rattle \
    && git config remote.origin.promisor true \
    && git config remote.origin.partialclonefilter blob:none \
    && git sparse-checkout set --no-cone '/antt/*' '!/antt/mathlib/' '/rattle/*' '/x86-model/*' \
    && git fetch -q --depth 1 --filter=blob:none origin "$RATTLE_COMMIT" \
    && git checkout -q FETCH_HEAD
COPY scripts/build-antt.sh /opt/build-antt.sh
RUN bash /opt/build-antt.sh /opt/rattle

FROM toolchain AS model
ENV RATTLE_SRC=/opt/rattle ANTT=/opt/rattle/rattle/build/cargo/release/antt
WORKDIR /app
COPY . .
CMD ["bash", "scripts/verify.sh"]

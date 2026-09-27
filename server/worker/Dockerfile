# Воркер NysanaLive (§2 доп. подпроекта 3). Контекст сборки — корень
# репозитория (зависимость nysana_core — по пути ../../packages/core):
#   docker build -f server/worker/Dockerfile -t nysana-worker .
FROM dart:3.10 AS build

WORKDIR /src
COPY packages/core/pubspec.yaml packages/core/
COPY server/worker/pubspec.yaml server/worker/
RUN cd server/worker && dart pub get

COPY packages/core/ packages/core/
COPY server/worker/ server/worker/
RUN mkdir -p /out && cd server/worker \
 && dart pub get --offline \
 && dart compile exe bin/worker.dart -o /out/worker

# /runtime из образа dart — минимальный набор библиотек для AOT-бинарника.
FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /out/worker /app/worker

ENV NYSANA_HTTP_PORT=8080
EXPOSE 8080
ENTRYPOINT ["/app/worker"]

ARG JAVA_BASE_IMAGE=eclipse-temurin:21-jre
FROM ${JAVA_BASE_IMAGE}

WORKDIR /data

COPY entrypoint.sh /usr/local/bin/minecraft-entrypoint

RUN chmod +x /usr/local/bin/minecraft-entrypoint

ENTRYPOINT ["/usr/local/bin/minecraft-entrypoint"]

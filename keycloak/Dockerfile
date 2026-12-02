# Keycloak runtime must match the ums-keycloak-posix JAR major.minor.patch.
# Chart appVersion / values image.tag are pinned to KC_VERSION until a newer JAR exists.
ARG KC_VERSION=26.7.3
ARG POSIX_JAR_VERSION=26.7.3.0

FROM quay.io/keycloak/keycloak:${KC_VERSION}

ARG KC_VERSION
ARG POSIX_JAR_VERSION

# POSIX account extension (SKAO). JAR version is {KC_VERSION}.{lib}; keep in sync with KC_VERSION.
# Build requires network access to artefact.skao.int (Maven).
ADD --chown=keycloak:keycloak \
  https://artefact.skao.int/repository/maven-public/int/skao/src/ums-keycloak-posix/${POSIX_JAR_VERSION}/ums-keycloak-posix-${POSIX_JAR_VERSION}.jar \
  /opt/keycloak/providers/ums-keycloak-posix-${POSIX_JAR_VERSION}.jar

RUN /opt/keycloak/bin/kc.sh build

ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]

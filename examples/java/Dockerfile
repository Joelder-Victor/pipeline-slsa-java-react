# syntax=docker/dockerfile:1
# O .jar já foi construído e verificado pelo job build do pipeline SLSA.
# "artifacts" é o contexto nomeado com o conteúdo de dist (--build-context).
# Em produção, fixe a imagem base por digest: eclipse-temurin:21-jre@sha256:...
FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=artifacts --chown=10001:10001 *.jar /app/app.jar
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75", "-Djava.io.tmpdir=/tmp", "-jar", "/app/app.jar"]

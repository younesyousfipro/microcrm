# Image of the MicroCRM back end: the Spring Boot API.
#
# Two stages: the first one builds the jar with the full JDK, the second one
# only keeps the jar and a Java runtime. Build tools never reach the image
# that runs.
#
# Build it from this folder:   docker build -t microcrm-back back/


# ---------------------------------------------------------------------------
# 1. Build the jar
# ---------------------------------------------------------------------------
# Same JDK as the test-back job: the code is built and tested on Java 17
FROM eclipse-temurin:17-jdk AS build
WORKDIR /src

# Gradle files first, then the download of the dependencies. Docker keeps
# this layer in cache as long as these files do not change, so changing a
# line of Java code does not download every library again.
COPY gradlew settings.gradle build.gradle ./
COPY gradle gradle
RUN ./gradlew dependencies --no-daemon

# Then the code. bootJar only builds the jar: the tests already run in the
# test-back job, running them here would run them twice.
COPY src src
RUN ./gradlew bootJar --no-daemon


# ---------------------------------------------------------------------------
# 2. Run the API
# ---------------------------------------------------------------------------
# Official Java 17 runtime from Adoptium, on Ubuntu. The "17" tag follows
# every security fix of Java 17 and of Ubuntu: each build picks them up,
# and Trivy checks the result in the pipeline.
# Not the Alpine variant: Java 17 on Alpine only exists for Intel/AMD
# processors, so it does not build on a Mac with an Apple chip.
FROM eclipse-temurin:17-jre

# Install the Ubuntu security fixes published since the base image was
# built: a fix can wait several days before it reaches the official image,
# and Trivy blocks the pipeline in the meantime. The package list is removed
# afterwards: it is not needed to run the API.
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*

# A user without rights: if someone takes control of the API, they do not
# get root inside the container
RUN groupadd --system app && useradd --system --gid app app
WORKDIR /app

# Copied under a fixed name: the version in build.gradle can change without
# touching this file
COPY --from=build /src/build/libs/*.jar app.jar
USER app

EXPOSE 8080

# Docker marks the container "unhealthy" when the API stops answering.
# wget comes with the base image; "/api" is the index of the API (Spring Data REST).
HEALTHCHECK --interval=30s --timeout=3s --start-period=30s \
    CMD wget -q -O /dev/null http://localhost:8080/api || exit 1

ENTRYPOINT ["java", "-jar", "app.jar"]

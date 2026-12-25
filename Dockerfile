# syntax=docker/dockerfile:1
# check=error=true

# This Dockerfile is designed for production, not development. Coolify builds it; to build'n'run by hand:
# docker build -t hob .
# docker run -d -p 80:80 -e RAILS_MASTER_KEY=<value from config/master.key> --name hob hob

# For a containerized dev environment, see Dev Containers: https://guides.rubyonrails.org/getting_started_with_devcontainer.html

# Make sure RUBY_VERSION matches the Ruby version in .ruby-version
ARG RUBY_VERSION=4.0.10
FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base

# Rails app lives here
WORKDIR /rails

# Install base packages (ffmpeg mixes a cast's episodes: CASTS.md)
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y curl ffmpeg libheif-plugin-dav1d libheif-plugin-libde265 libjemalloc2 libvips-tools postgresql-client && \
    ln -s /usr/lib/$(uname -m)-linux-gnu/libjemalloc.so.2 /usr/local/lib/libjemalloc.so && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Set production environment variables and enable jemalloc for reduced memory usage and latency.
ENV RAILS_ENV="production" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    BUNDLE_WITHOUT="development" \
    LD_PRELOAD="/usr/local/lib/libjemalloc.so"

# Throw-away build stage to reduce size of final image
FROM base AS build

# Install packages needed to build gems
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential git libpq-dev libyaml-dev pkg-config && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

# Install application gems
COPY vendor/* ./vendor/
COPY Gemfile Gemfile.lock ./

RUN bundle install && \
    rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git && \
    # -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
    bundle exec bootsnap precompile -j 1 --gemfile

# Copy application code
COPY . .

# Precompile bootsnap code for faster boot times.
# -j 1 disable parallel compilation to avoid a QEMU bug: https://github.com/rails/bootsnap/issues/495
RUN bundle exec bootsnap precompile -j 1 app/ lib/




# Final stage for app image
FROM base AS app

# Run and own only the runtime files as a non-root user for security
RUN groupadd --system --gid 1000 rails && \
    useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash
USER 1000:1000

# Copy built artifacts: gems, application
COPY --chown=rails:rails --from=build "${BUNDLE_PATH}" "${BUNDLE_PATH}"
COPY --chown=rails:rails --from=build /rails /rails

# Entrypoint prepares the database.
ENTRYPOINT ["/rails/bin/docker-entrypoint"]

# Start server via Thruster by default, this can be overwritten at runtime
EXPOSE 80
CMD ["./bin/thrust", "./bin/rails", "server"]

# hob's clock (SCHEDULES.md): Solid Queue's worker, dispatcher, and scheduler,
# in its own container beside the web one. Coolify's hob-jobs app builds this
# stage (Docker Build Stage Target: jobs) with the web app's environment.
FROM app AS jobs
CMD ["./bin/jobs"]

# Healthy while this container's worker, dispatcher, and scheduler beat
# (bin/jobs-healthcheck). Coolify reads the first of these two checks for
# how long a deploy waits on the new container, so they share their timing:
# Coolify sleeps the whole start period before its first look, so the grace
# is short and the patience is in the retries: ten misses ten seconds apart.
HEALTHCHECK --interval=10s --timeout=5s --start-period=20s --retries=10 \
  CMD ["./bin/jobs-healthcheck"]

# The web server, and what a build with no target gets. Healthy once Rails
# answers /up through Thruster, after the entrypoint's db:prepare.
FROM app
HEALTHCHECK --interval=10s --timeout=5s --start-period=20s --retries=10 \
  CMD ["curl", "-fsS", "-o", "/dev/null", "http://localhost/up"]

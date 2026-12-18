# Production

Run these commands from the root of the repository.

The `Dockerfile` builds the production image. The web server and the background worker use the same image.

Production does not load `.env`. Each container needs the values of `SECRET_KEY_BASE`, `MONGODB_URI` and `REDIS_URL`. To create a value for `SECRET_KEY_BASE`, run `bin/rails secret`.

Before you start, set the three variables in your shell, for example `export REDIS_URL=redis://redis.example.com:6379/1`. The option `-e NAME` gives the value of `NAME` from your shell to the container.

1. Build the image: `docker build -t packages .`
2. Create the MongoDB indexes: `docker run --rm -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL packages bin/rails db:mongoid:create_indexes`
3. Add the repositories: `docker run --rm -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL packages bin/rails db:seed`
4. Start the web server: `docker run -d -p 80:80 -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL --name packages packages`
5. Start the background worker: `docker run -d -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL --name packages-worker packages bundle exec sidekiq`

After each change to an index, do step 2 again. After each change to `config/repositories.yml`, do step 3 again.

The web container starts Thruster on port 80. Thruster compresses and caches HTTP responses, and sends the requests to Puma. Production sends all HTTP requests to HTTPS, so put a proxy with a TLS certificate in front of port 80.

## Podman with systemd

The files `packages-web.container` and `packages-worker.container` are Quadlet files. Quadlet is the part of Podman that makes systemd services from these files. The services start the same two containers as steps 4 and 5 above, and systemd starts them again after a crash or a reboot.

The services run the image `ghcr.io/digitaltom/packages:latest`. The `image` job in `.github/workflows/ci.yml` builds this image and pushes it to the GitHub Container Registry after each push to `main`. The job runs only if the specs and the other CI jobs pass. The tag `sha-<commit>` marks the image of each commit.

Do these steps as root on the server.

1. Download the image: `podman pull ghcr.io/digitaltom/packages:latest`
2. Set the three variables in your shell, as for Docker above.
3. Create the MongoDB indexes: `podman run --rm -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL ghcr.io/digitaltom/packages:latest bin/rails db:mongoid:create_indexes`
4. Add the repositories: `podman run --rm -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL ghcr.io/digitaltom/packages:latest bin/rails db:seed`
5. Copy the Quadlet files: `cp deploy/*.container /etc/containers/systemd/`
6. Write the three values into `/etc/containers/systemd/packages.env`, one `NAME=value` line each, without quotes.
7. Make the file readable only for root: `chmod 600 /etc/containers/systemd/packages.env`
8. Make the services: `systemctl daemon-reload`
9. Start the services: `systemctl start packages-web packages-worker`

Do not write the values into a file in the repository. Git would then store the secret key and the database passwords.

The services start at boot because of their `[Install]` section. You do not run `systemctl enable`, because Quadlet services cannot be enabled.

To deploy a new version, wait until the CI workflow finishes. Then run `systemctl restart packages-web packages-worker`. Each start downloads the image again if the registry has a newer one.

To go back to an older version, replace `latest` with `sha-<commit>` in both files in `/etc/containers/systemd/`. Then run `systemctl daemon-reload` and `systemctl restart packages-web packages-worker`.

To change a value, edit `/etc/containers/systemd/packages.env`. Then run `systemctl restart packages-web packages-worker`.

The web container listens on port 8080, because its user is not root. Podman publishes it on port 8080 of `127.0.0.1` only. Your proxy sends the requests from port 443 to this port.

The role `packages-app` in the hetzner-provisioning repository installs these files on flow3. It adds the drop-in file `flow3.conf` to each service. The drop-in connects the containers to Traefik and to a MongoDB container of their own.

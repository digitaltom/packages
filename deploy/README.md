# Production

Run these commands from the root of the repository.

The `Dockerfile` builds the production image. The web server and the background worker use the same image.

Production does not load `.env`. Each container needs the values of `SECRET_KEY_BASE`, `MONGODB_URI` and `REDIS_URL`. To create a value for `SECRET_KEY_BASE`, run `bin/rails secret`.

Before you start, set the three variables in your shell, for example `export REDIS_URL=redis://redis.example.com:6379/1`. The option `-e NAME` gives the value of `NAME` from your shell to the container.

1. Build the image: `docker build -t packages .`
2. Start the web server: `docker run -d -p 80:80 -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL --name packages packages`
3. Start the background worker: `docker run -d -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL --name packages-worker packages bundle exec sidekiq`

Before the web server starts, `bin/docker-entrypoint` runs `bin/rails db:mongoid:create_indexes`, `bin/rails db:mongoid:remove_undefined_indexes` and `bin/rails db:seed`. These create the MongoDB indexes that the models define, drop the indexes that no model defines, and sync the repositories from `config/repositories.yml`. Thus each start of a new image applies the changes to the indexes and to the repositories. An index that you create by hand in the database is also dropped at the next start, so define each index in its model. The seed needs access to downloadcontent.opensuse.org. If the seed fails, the catalog keeps its repositories and the server starts anyway.

The web container starts Thruster on port 80. Thruster compresses and caches HTTP responses, and sends the requests to Puma. Production sends all HTTP requests to HTTPS, so put a proxy with a TLS certificate in front of port 80.

## Podman with systemd

The files `packages-web.container` and `packages-worker.container` are Quadlet files. Quadlet is the part of Podman that makes systemd services from these files. The services start the same two containers as steps 2 and 3 above, and systemd starts them again after a crash or a reboot.

The services run the image `ghcr.io/digitaltom/packages:latest`. The `image` job in `.github/workflows/ci.yml` builds this image and pushes it to the GitHub Container Registry after each push to `main`. If the specs and the other CI jobs pass, the job runs. The tag `sha-<commit>` marks the image of each commit.

Do these steps as root on the server.

1. Copy the Quadlet files: `cp deploy/*.container /etc/containers/systemd/`
2. Write the three values into `/etc/containers/systemd/packages.env`, one `NAME=value` line each, without quotes.
3. Make the file readable only for root: `chmod 600 /etc/containers/systemd/packages.env`
4. Make the services: `systemctl daemon-reload`
5. Start the services: `systemctl start packages-web packages-worker`

Do not write the values into a file in the repository. If you do, Git stores the secret key and the database passwords.

The services start at boot because of their `[Install]` section. You do not run `systemctl enable`, because Quadlet services cannot be enabled.

To deploy a new version, wait until the CI workflow finishes. Then run `systemctl restart packages-web packages-worker`. If the registry has a newer image, each start downloads it.

If you enable `podman-auto-update.timer`, you do not restart the services yourself. The timer looks for a newer image, because the files contain `AutoUpdate=registry`. If it finds one, it restarts the services.

To go back to an older version, replace `latest` with `sha-<commit>` in both files in `/etc/containers/systemd/`. Then run `systemctl daemon-reload` and `systemctl restart packages-web packages-worker`.

To change a value, edit `/etc/containers/systemd/packages.env`. Then run `systemctl restart packages-web packages-worker`.

The web container listens on port 8080, because its user is not root. Podman publishes it on port 8080 of `127.0.0.1` only. Your proxy sends the requests from port 443 to this port.

The role `packages-app` in the hetzner-provisioning repository installs these files on flow3. It adds the drop-in file `flow3.conf` to each service. The drop-in connects the containers to the network of Traefik and of a MongoDB container of their own. flow3 has `podman-auto-update.timer` enabled, so it deploys each new image within 3 minutes. If you change the files in `deploy/`, run the playbook again to install them on flow3.

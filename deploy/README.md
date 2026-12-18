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

Do these steps as root on the server.

1. Build the image: `podman build -t packages .`
2. Set the three variables in your shell, as for Docker above.
3. Create the MongoDB indexes: `podman run --rm -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL packages bin/rails db:mongoid:create_indexes`
4. Add the repositories: `podman run --rm -e SECRET_KEY_BASE -e MONGODB_URI -e REDIS_URL packages bin/rails db:seed`
5. Copy the Quadlet files: `cp deploy/*.container /etc/containers/systemd/`
6. In both copied files, write the values after `Environment=SECRET_KEY_BASE=`, `Environment=MONGODB_URI=` and `Environment=REDIS_URL=`.
7. Make the services: `systemctl daemon-reload`
8. Start the services: `systemctl start packages-web packages-worker`

Do not write the values into the files in the repository. Git would then store the secret key and the database passwords.

The services start at boot because of their `[Install]` section. You do not run `systemctl enable`, because Quadlet services cannot be enabled.

To deploy a new version, do step 1 again. Then run `systemctl restart packages-web packages-worker`.

To change a value, edit both files in `/etc/containers/systemd/`. Then run `systemctl daemon-reload` and `systemctl restart packages-web packages-worker`.

The web container listens on port 8080, because its user is not root. Podman publishes it on port 80 of the server.

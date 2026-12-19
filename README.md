# openSUSE Package Search

This is a minimal version of software.opensuse.org. You can use it to search and browse openSUSE packages and patches.

Features:

- Search the packages of the official openSUSE repositories, the OBS devel projects and third-party repositories.
- Get the zypper command that installs a package on your distribution and architecture.
- See the latest patch advisories and new versions on the front page.

## Feed

Subscribe to the latest updates in a feed reader with the Atom feed. You can limit the feed to one distribution or one package, see [Feed](#feed).

`GET /updates.atom` is an Atom feed of the patch advisories and new versions that the front page lists. Optional: `distro`, such as `leap-16.0`, and `pkg`, such as `vim`. An unknown package returns 404.


# Development

## Requirements

- Ruby 4.0.10
- MongoDB 8.0, as a replica set
- Redis, for Sidekiq and the production cache
- Google Chrome or Chromium, for the system specs

## Start the application

1. Start MongoDB and Redis: `docker compose up -d`
2. Install the gems, create the MongoDB indexes, add the repositories, and start the web server: `bin/setup`
3. In a second terminal, start the background worker: `bundle exec sidekiq`
4. Open http://localhost:3000. The page searches the catalog and shows the status of each repository.

## Fill the catalog

The file `config/repositories.yml` lists the distributions and the repositories of each distribution. To add them to the database, run `bin/rails db:seed`. `bin/setup` does this for you. After you change the file, run `bin/rails db:seed` again.

Sidekiq runs `SyncRepositoriesJob` every 30 minutes, and every 6 hours for the Tumbleweed repositories. The job queues one import for each repository in the database.

To import all repositories at once, without Sidekiq, run `bin/rails catalog:sync`. To force import of repositories that did not change, add `FORCE=1`. To import only some repositories, give their keys, for example `bin/rails "catalog:sync[tumbleweed-oss,leap-16.0-oss]"`.

To see the result of the last import of each repository, run `bin/rails catalog:status`.

## How an import works

1. The import downloads `repodata/repomd.xml`. If its checksum did not change since the last successful import, the import stops.
2. The import keeps every build of each package: each version and each architecture. It skips source packages. Some repositories, such as Leap 16.0 oss, keep their old updates, so a package can have many versions.
3. If the repository publishes them, the import downloads `appdata.xml` (AppStream data of applications) and `appdata-icons.tar.gz`, and adds their data to the packages.
4. The import compares a digest of each package with the digest that the catalog stores for this repository. It writes only the new and changed packages.
5. The import removes the builds of packages that the repository no longer contains, and deletes packages that have no builds left.
6. The import stores the changelog of each source RPM from `other.xml` in the `changelogs` collection. All binary packages of one source RPM share its changelog. If the repository has no new source RPMs, the import does not download `other.xml`.
7. The import replaces the advisories of the repository with those of `updateinfo.xml`, in the `advisories` collection. Only update repositories publish this file.

If steps 6 or 7 fail, the packages are already written. The repository then has the status failed, and the next sync imports it again.

The repository data that the catalog stores:

| Data | Source | Where |
| --- | --- | --- |
| Source RPM, vendor, checksum, package size, installed size | `primary.xml` | Each build |
| Files in `/etc` and in bin directories | `primary.xml` | Each build |
| RPM group | `primary.xml` | Package |
| AppStream name, summary, description, categories, keywords, screenshots, icon | `appdata.xml`, `appdata-icons.tar.gz` | Package |
| Changelog, about the 20 newest entries | `other.xml` | `changelogs` collection |
| Advisories with CVEs, bug references and severity | `updateinfo.xml` | `advisories` collection |
| Signing key, with its fingerprint and expiry on the repository page | `repomd.xml.key` | Repository |

The repository with the highest priority supplies the package data, as it supplies the summary. A repository without AppStream data, such as an update repository, keeps those of the other repositories.

Packages whose names differ only in case, such as `texlive-IEEEtran` and `texlive-ieeetran`, share one catalog entry. Each build keeps its exact RPM name.

## Run the specs

Start MongoDB first. Then run `bundle exec rspec`. To see the browser during the system specs, run `HEADLESS=false bundle exec rspec`.

## Configuration

The app reads its configuration from environment variables. It does not use Rails encrypted credentials.

In development and test, dotenv loads the variables from `.env`. If you need other values than the defaults, copy `.env.example` to `.env` and change them.

| Variable | Purpose | Default |
| --- | --- | --- |
| `MONGODB_URI` | Database in development and production | `mongodb://localhost:27017/packages_<environment>` |
| `REDIS_URL` | Sidekiq and the production cache | `redis://localhost:6379/1` |
| `SECRET_KEY_BASE` | Signs and encrypts cookies, required in production | None |
| `OBS_USERNAME`, `OBS_PASSWORD` | Login for the OBS API, only for `bin/rails obs:devel_projects` | None |
| `OBS_API_URL` | OBS API for `bin/rails obs:devel_projects` | `https://api.opensuse.org` |

`config/repositories.yml` lists the distributions and repositories, in the order of the pages.

The pages show the end of support of each distribution. The sync reads it from `product-endoflife()` in the release package, such as `openSUSE-release`. To set or correct the date, add `end_of_life: "2027-11-30"` to the distribution in `config/repositories.yml` and run `bin/rails db:seed`.

## Production

To build the Docker image and run it in production, read [deploy/README.md](deploy/README.md).

# License

Copyright (C) 2026 Thomas Schmidt

This program is free software under the GNU Affero General Public License, version 3. The full text is in [LICENSE](LICENSE). If you run a changed version of this program as a public website, you must offer its source code to the users of that website.

The license does not cover the openSUSE Geeko logo in `public/icon.png` and `public/icon.svg`. The logo comes from static.opensuse.org and is a trademark of the openSUSE Project. The [openSUSE trademark guidelines](https://en.opensuse.org/openSUSE:Trademark_guidelines) control its use.
